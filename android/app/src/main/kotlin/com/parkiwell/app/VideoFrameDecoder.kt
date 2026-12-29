package com.parkiwell.app

import android.content.ContentResolver
import android.content.Context
import android.graphics.Bitmap
import android.graphics.SurfaceTexture
import android.media.MediaCodec
import android.media.MediaCodecList
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLSurface
import android.opengl.GLES11Ext
import android.opengl.GLES20
import android.opengl.Matrix
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.view.Surface
import java.io.File
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.Semaphore
import java.util.concurrent.TimeUnit
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** A failure with the error code that the Dart analyzer maps to a message. */
internal class VideoPoseException(
    val code: String,
    message: String,
    cause: Throwable? = null,
) : Exception(message, cause)

internal fun unreadableVideo(cause: Throwable? = null) = VideoPoseException(
    "UNREADABLE_FILE",
    cause?.message ?: "The video file could not be read.",
    cause,
)

/**
 * Decodes the video track of a file into upright bitmaps.
 *
 * Frames pass through a GPU texture because vendor decoders disagree on YUV
 * layouts and 10-bit output, while every one of them can fill a texture. All
 * methods must be called on one thread, which owns the OpenGL context.
 */
internal class VideoFrameDecoder(
    private val context: Context,
    private val path: String,
    maximumSide: Int,
) {
    private val extractor = MediaExtractor()
    private val bufferInfo = MediaCodec.BufferInfo()
    private lateinit var format: MediaFormat
    private var renderer: FrameRenderer? = null
    private var decoderNames: List<String> = emptyList()
    private var codec: MediaCodec? = null
    private var inputEnded = false
    private var outputEnded = false
    private var lastSampleUs = -1L

    /** Size of the video as displayed. */
    val width: Int
    val height: Int

    /** Duration from the container, or zero when it does not state one. */
    val durationUs: Long
    val frameRate: Double

    init {
        try {
            openSource()
            val track = (0 until extractor.trackCount).firstOrNull { index ->
                extractor.getTrackFormat(index)
                    .getString(MediaFormat.KEY_MIME)
                    ?.startsWith("video/") == true
            } ?: throw VideoPoseException("NO_VIDEO_TRACK", "The file has no video track.")
            extractor.selectTrack(track)
            format = extractor.getTrackFormat(track)

            val codedWidth = format.getInteger(MediaFormat.KEY_WIDTH)
            val codedHeight = format.getInteger(MediaFormat.KEY_HEIGHT)
            val rotation = ((format.intOr(MediaFormat.KEY_ROTATION, 0) % 360) + 360) % 360
            val sideways = rotation % 180 == 90
            width = if (sideways) codedHeight else codedWidth
            height = if (sideways) codedWidth else codedHeight
            durationUs = if (format.containsKey(MediaFormat.KEY_DURATION)) {
                format.getLong(MediaFormat.KEY_DURATION)
            } else {
                0L
            }
            frameRate = measureFrameRate()

            // The renderer applies the rotation, so the codec must not.
            format.setInteger(MediaFormat.KEY_ROTATION, 0)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                format.setInteger(
                    MediaFormat.KEY_COLOR_TRANSFER_REQUEST,
                    MediaFormat.COLOR_TRANSFER_SDR_VIDEO,
                )
            }
            val scale = min(1f, maximumSide.toFloat() / max(width, height))
            renderer = FrameRenderer(
                max(2, (width * scale).roundToInt()),
                max(2, (height * scale).roundToInt()),
                rotation,
            )
            decoderNames = findDecoders()
            startCodec()
        } catch (error: VideoPoseException) {
            close()
            throw error
        } catch (error: Exception) {
            close()
            throw unreadableVideo(error)
        }
    }

    /**
     * Return the presentation time in microseconds and the bitmap of the next
     * frame that [select] accepts, or null at the end of the video.
     *
     * The bitmap is reused by the next call. [checkActive] runs between codec
     * operations and can throw to stop decoding.
     */
    fun next(checkActive: () -> Unit, select: (Long) -> Boolean): Pair<Long, Bitmap>? {
        var reopened = false
        while (true) {
            try {
                return decodeNext(checkActive, select)
            } catch (error: IllegalStateException) {
                // CodecException is a subclass. A decoder that failed between
                // two calls reports only an illegal state.
                if (lastSampleUs < 0) {
                    // Some decoders accept a format and then fail on its first
                    // frame, for example with 10-bit video. Try the next one.
                    decoderNames = decoderNames.drop(1)
                    if (decoderNames.isEmpty()) throw unreadableVideo(error)
                } else {
                    // The system can take the decoder away from an app in the
                    // background. Start again from the last delivered frame.
                    if (reopened) throw unreadableVideo(error)
                    reopened = true
                }
                try {
                    releaseCodec()
                    extractor.seekTo(
                        max(0L, lastSampleUs),
                        MediaExtractor.SEEK_TO_PREVIOUS_SYNC,
                    )
                    startCodec()
                } catch (restart: Exception) {
                    throw unreadableVideo(restart)
                }
            } catch (error: IOException) {
                throw unreadableVideo(error)
            }
        }
    }

    fun close() {
        releaseCodec()
        renderer?.close()
        renderer = null
        extractor.release()
    }

    private fun openSource() {
        val uri = Uri.parse(path)
        when (uri.scheme) {
            ContentResolver.SCHEME_CONTENT -> extractor.setDataSource(context, uri, null)
            ContentResolver.SCHEME_FILE -> openFile(uri.path ?: throw unreadableVideo())
            else -> openFile(path)
        }
    }

    private fun openFile(filePath: String) {
        val file = File(filePath)
        if (!file.isFile) throw unreadableVideo()
        // A descriptor also covers app-private files, which the media service
        // cannot open by path on some devices.
        file.inputStream().use { extractor.setDataSource(it.fd) }
    }

    /**
     * Estimate the frame rate from the first timestamps in the track. The
     * container value is optional and often wrong for slow-motion recordings.
     */
    private fun measureFrameRate(): Double {
        val times = mutableListOf<Long>()
        while (times.size < 60 && extractor.sampleTime >= 0) {
            times.add(extractor.sampleTime)
            if (!extractor.advance()) break
        }
        extractor.seekTo(0, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
        times.sort()
        val span = if (times.size > 1) times.last() - times.first() else 0L
        return if (span > 0) (times.size - 1) * 1_000_000.0 / span else 30.0
    }

    /** Name the decoders for this video, those that claim full support first. */
    private fun findDecoders(): List<String> {
        val mime = checkNotNull(format.getString(MediaFormat.KEY_MIME))
        return MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos
            .filter { info ->
                !info.isEncoder && info.supportedTypes.any { it.equals(mime, ignoreCase = true) }
            }
            .sortedByDescending { it.getCapabilitiesForType(mime).isFormatSupported(format) }
            .map { it.name }
            .ifEmpty { throw unreadableVideo() }
    }

    private fun startCodec() {
        while (true) {
            val decoder = MediaCodec.createByCodecName(decoderNames.first())
            codec = decoder
            inputEnded = false
            outputEnded = false
            try {
                decoder.configure(format, checkNotNull(renderer).surface, null, 0)
                decoder.start()
                return
            } catch (error: IllegalStateException) {
                releaseCodec()
                decoderNames = decoderNames.drop(1)
                if (decoderNames.isEmpty()) throw error
            } catch (error: IllegalArgumentException) {
                releaseCodec()
                decoderNames = decoderNames.drop(1)
                if (decoderNames.isEmpty()) throw error
            }
        }
    }

    private fun releaseCodec() {
        val decoder = codec ?: return
        codec = null
        try {
            decoder.stop()
        } catch (_: IllegalStateException) {
            // A codec that failed cannot be stopped, only released.
        }
        decoder.release()
    }

    private fun decodeNext(
        checkActive: () -> Unit,
        select: (Long) -> Boolean,
    ): Pair<Long, Bitmap>? {
        val decoder = checkNotNull(codec)
        var idlePolls = 0
        while (!outputEnded) {
            checkActive()
            if (!inputEnded) feed(decoder)
            val index = decoder.dequeueOutputBuffer(bufferInfo, POLL_TIMEOUT_US)
            if (index < 0) {
                idlePolls += 1
                if (idlePolls > MAX_IDLE_POLLS) throw unreadableVideo()
                continue
            }
            idlePolls = 0
            val timeUs = bufferInfo.presentationTimeUs
            // The last frame can carry the end flag itself.
            outputEnded = bufferInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0
            val wanted = bufferInfo.size > 0 && timeUs > lastSampleUs && select(timeUs)
            decoder.releaseOutputBuffer(index, wanted)
            if (wanted) {
                lastSampleUs = timeUs
                return timeUs to checkNotNull(renderer).capture()
            }
        }
        return null
    }

    private fun feed(decoder: MediaCodec) {
        val index = decoder.dequeueInputBuffer(0)
        if (index < 0) return
        val buffer = checkNotNull(decoder.getInputBuffer(index))
        val size = extractor.readSampleData(buffer, 0)
        if (size < 0) {
            decoder.queueInputBuffer(index, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
            inputEnded = true
        } else {
            decoder.queueInputBuffer(index, 0, size, extractor.sampleTime, 0)
            extractor.advance()
        }
    }

    private fun MediaFormat.intOr(key: String, fallback: Int): Int =
        if (containsKey(key)) getInteger(key) else fallback

    private companion object {
        const val POLL_TIMEOUT_US = 10_000L
        const val MAX_IDLE_POLLS = 500
    }
}

/**
 * Draws decoder output into an offscreen buffer, scaled and turned upright,
 * and reads it back as a bitmap.
 */
private class FrameRenderer(
    private val width: Int,
    private val height: Int,
    rotationDegrees: Int,
) {
    private val callbackThread = HandlerThread("motion-video-frames").apply { start() }
    private val frameAvailable = Semaphore(0)
    private val textureMatrix = FloatArray(16)
    private val vertexMatrix = FloatArray(16)
    private val pixels =
        ByteBuffer.allocateDirect(width * height * 4).order(ByteOrder.nativeOrder())
    private val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
    private var display: EGLDisplay = EGL14.EGL_NO_DISPLAY
    private var eglContext: EGLContext = EGL14.EGL_NO_CONTEXT
    private var eglSurface: EGLSurface = EGL14.EGL_NO_SURFACE
    private var program = 0
    private var texture: SurfaceTexture? = null
    lateinit var surface: Surface
        private set

    init {
        // glReadPixels returns the bottom row first and bitmaps store the top
        // row first, so the picture is drawn upside down. The flip is applied
        // after the clockwise display rotation.
        Matrix.setIdentityM(vertexMatrix, 0)
        Matrix.scaleM(vertexMatrix, 0, 1f, -1f, 1f)
        Matrix.rotateM(vertexMatrix, 0, -rotationDegrees.toFloat(), 0f, 0f, 1f)
        try {
            createContext()
            createProgram()
            createTexture()
        } catch (error: RuntimeException) {
            close()
            throw error
        }
    }

    fun capture(): Bitmap {
        if (!frameAvailable.tryAcquire(FRAME_TIMEOUT_MS, TimeUnit.MILLISECONDS)) {
            throw unreadableVideo()
        }
        val source = checkNotNull(texture)
        source.updateTexImage()
        source.getTransformMatrix(textureMatrix)

        GLES20.glViewport(0, 0, width, height)
        GLES20.glUseProgram(program)
        GLES20.glUniformMatrix4fv(
            GLES20.glGetUniformLocation(program, "uVertex"), 1, false, vertexMatrix, 0,
        )
        GLES20.glUniformMatrix4fv(
            GLES20.glGetUniformLocation(program, "uTexture"), 1, false, textureMatrix, 0,
        )
        val position = GLES20.glGetAttribLocation(program, "aPosition")
        GLES20.glEnableVertexAttribArray(position)
        GLES20.glVertexAttribPointer(position, 2, GLES20.GL_FLOAT, false, 0, CORNERS)
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)

        pixels.rewind()
        GLES20.glReadPixels(
            0, 0, width, height, GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, pixels,
        )
        checkGl("read a video frame")
        pixels.rewind()
        bitmap.copyPixelsFromBuffer(pixels)
        return bitmap
    }

    fun close() {
        if (::surface.isInitialized) surface.release()
        texture?.release()
        texture = null
        if (display != EGL14.EGL_NO_DISPLAY) {
            EGL14.eglMakeCurrent(
                display, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT,
            )
            if (eglSurface != EGL14.EGL_NO_SURFACE) EGL14.eglDestroySurface(display, eglSurface)
            if (eglContext != EGL14.EGL_NO_CONTEXT) EGL14.eglDestroyContext(display, eglContext)
            EGL14.eglReleaseThread()
            // The display is shared with MediaPipe and Flutter, so it is not
            // terminated here.
            display = EGL14.EGL_NO_DISPLAY
        }
        callbackThread.quitSafely()
    }

    private fun createContext() {
        display = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
        val version = IntArray(2)
        check(EGL14.eglInitialize(display, version, 0, version, 1)) { "EGL is unavailable." }
        val configs = arrayOfNulls<EGLConfig>(1)
        val count = IntArray(1)
        EGL14.eglChooseConfig(
            display,
            intArrayOf(
                EGL14.EGL_RED_SIZE, 8,
                EGL14.EGL_GREEN_SIZE, 8,
                EGL14.EGL_BLUE_SIZE, 8,
                EGL14.EGL_ALPHA_SIZE, 8,
                EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
                EGL14.EGL_SURFACE_TYPE, EGL14.EGL_PBUFFER_BIT,
                EGL14.EGL_NONE,
            ),
            0, configs, 0, 1, count, 0,
        )
        check(count[0] > 0) { "No EGL configuration is available." }
        eglContext = EGL14.eglCreateContext(
            display,
            configs[0],
            EGL14.EGL_NO_CONTEXT,
            intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, EGL14.EGL_NONE),
            0,
        )
        eglSurface = EGL14.eglCreatePbufferSurface(
            display,
            configs[0],
            intArrayOf(EGL14.EGL_WIDTH, width, EGL14.EGL_HEIGHT, height, EGL14.EGL_NONE),
            0,
        )
        check(EGL14.eglMakeCurrent(display, eglSurface, eglSurface, eglContext)) {
            "The video drawing context could not be created."
        }
    }

    private fun createProgram() {
        fun compile(type: Int, source: String): Int {
            val shader = GLES20.glCreateShader(type)
            GLES20.glShaderSource(shader, source)
            GLES20.glCompileShader(shader)
            val status = IntArray(1)
            GLES20.glGetShaderiv(shader, GLES20.GL_COMPILE_STATUS, status, 0)
            check(status[0] != 0) { GLES20.glGetShaderInfoLog(shader) }
            return shader
        }
        program = GLES20.glCreateProgram()
        GLES20.glAttachShader(program, compile(GLES20.GL_VERTEX_SHADER, VERTEX_SHADER))
        GLES20.glAttachShader(program, compile(GLES20.GL_FRAGMENT_SHADER, FRAGMENT_SHADER))
        GLES20.glLinkProgram(program)
        checkGl("prepare video drawing")
    }

    private fun createTexture() {
        val ids = IntArray(1)
        GLES20.glGenTextures(1, ids, 0)
        GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, ids[0])
        for (filter in intArrayOf(GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_TEXTURE_MAG_FILTER)) {
            GLES20.glTexParameteri(
                GLES11Ext.GL_TEXTURE_EXTERNAL_OES, filter, GLES20.GL_LINEAR,
            )
        }
        val source = SurfaceTexture(ids[0])
        source.setOnFrameAvailableListener(
            { frameAvailable.release() },
            Handler(callbackThread.looper),
        )
        texture = source
        surface = Surface(source)
        checkGl("prepare the video texture")
    }

    private fun checkGl(step: String) {
        val error = GLES20.glGetError()
        check(error == GLES20.GL_NO_ERROR) { "Could not $step (OpenGL error $error)." }
    }

    private companion object {
        const val FRAME_TIMEOUT_MS = 5_000L

        val CORNERS = ByteBuffer.allocateDirect(8 * 4)
            .order(ByteOrder.nativeOrder())
            .asFloatBuffer()
            .apply {
                put(floatArrayOf(-1f, -1f, 1f, -1f, -1f, 1f, 1f, 1f))
                rewind()
            }

        const val VERTEX_SHADER = """
            uniform mat4 uVertex;
            uniform mat4 uTexture;
            attribute vec2 aPosition;
            varying vec2 vTexture;
            void main() {
                gl_Position = uVertex * vec4(aPosition, 0.0, 1.0);
                vTexture = (uTexture * vec4(aPosition * 0.5 + 0.5, 0.0, 1.0)).xy;
            }
        """

        const val FRAGMENT_SHADER = """
            #extension GL_OES_EGL_image_external : require
            precision mediump float;
            uniform samplerExternalOES uFrame;
            varying vec2 vTexture;
            void main() {
                gl_FragColor = texture2D(uFrame, vTexture);
            }
        """
    }
}
