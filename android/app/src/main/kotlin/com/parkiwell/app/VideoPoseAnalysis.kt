package com.parkiwell.app

import android.content.Context
import android.graphics.Bitmap
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.tasks.core.Delegate
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarker
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

/**
 * Serves the video analysis channel methods.
 *
 * Dart pulls one chunk at a time, so results never accumulate on the native
 * side and an abandoned analysis stops by itself. Only one job exists at a
 * time, and starting a new one cancels the previous one.
 */
internal class VideoPoseAnalysis(private val context: Context) {
    private val worker: ExecutorService = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    /** Used only on the main thread, which is where Flutter delivers calls. */
    private var current: VideoPoseJob? = null

    @Volatile private var closed = false

    fun start(call: MethodCall, result: MethodChannel.Result) {
        val id = call.argument<String>("analysisId")
        val path = call.argument<String>("path")
        val modelPath = call.argument<String>("modelPath")
        val targetFps = call.argument<Int>("targetFps") ?: 0
        val maxDurationMs = call.argument<Int>("maxDurationMs") ?: 0
        val people = call.argument<Int>("people") ?: 0
        if (
            id == null || path.isNullOrBlank() || modelPath.isNullOrBlank() ||
            targetFps <= 0 || maxDurationMs <= 0 || people <= 0
        ) {
            result.error("INVALID_ARGUMENTS", "Incomplete video analysis request.", null)
            return
        }
        cancelCurrent()
        val job = VideoPoseJob(context, id, path, modelPath, targetFps, maxDurationMs, people)
        current = job
        run(job, result, job::open)
    }

    fun nextChunk(call: MethodCall, result: MethodChannel.Result) {
        val job = current
        if (job == null || job.id != call.argument<String>("analysisId")) {
            result.error("CANCELLED", "The analysis was cancelled.", null)
            return
        }
        run(job, result, job::nextChunk)
    }

    fun cancel(call: MethodCall, result: MethodChannel.Result) {
        if (current?.id == call.argument<String>("analysisId")) cancelCurrent()
        result.success(null)
    }

    fun close() {
        if (closed) return
        closed = true
        cancelCurrent()
        worker.shutdown()
    }

    private fun cancelCurrent() {
        val job = current ?: return
        current = null
        job.cancelled = true
        worker.execute(job::close)
    }

    private fun run(
        job: VideoPoseJob,
        result: MethodChannel.Result,
        body: () -> Map<String, Any?>,
    ) {
        worker.execute {
            try {
                job.checkActive()
                val value = body()
                mainHandler.post { if (!closed) result.success(value) }
            } catch (error: Throwable) {
                job.close()
                val code = (error as? VideoPoseException)?.code ?: "MODEL_FAILED"
                val message = error.message ?: "The video analysis failed."
                mainHandler.post { if (!closed) result.error(code, message, null) }
            }
        }
    }
}

/**
 * Decodes one video file and detects poses in it. Every method runs on the
 * analysis thread, and [cancelled] can be set from any thread.
 *
 * Tracking a single person is faster and steadier than tracking several, but
 * it can follow a bystander. When one person is tracked, a second detector
 * therefore looks for two people once per second, and Dart compares them.
 */
private class VideoPoseJob(
    private val context: Context,
    val id: String,
    private val path: String,
    private val modelPath: String,
    private val targetFps: Int,
    private val maxDurationMs: Int,
    private val people: Int,
) {
    @Volatile var cancelled = false

    private var decoder: VideoFrameDecoder? = null
    private var landmarker: PoseLandmarker? = null
    private var checker: PoseLandmarker? = null
    private var usesGpu = false
    private var analyzedDurationMs = 0L
    private var frameIntervalUs = 0.0
    private var frameToleranceUs = 0.0
    private var lastFrameUs: Long? = null
    private var lastTimestampMs = -1L
    private var lastCheckMs: Long? = null

    fun checkActive() {
        if (cancelled) throw VideoPoseException("CANCELLED", "The analysis was cancelled.")
    }

    fun close() {
        decoder?.close()
        decoder = null
        closeLandmarkers()
    }

    fun open(): Map<String, Any?> {
        val video = VideoFrameDecoder(context, path, MAXIMUM_SIDE)
        decoder = video
        val durationMs = video.durationUs / 1_000
        if (durationMs in 1 until MINIMUM_DURATION_MS) throw tooShort()
        analyzedDurationMs =
            if (durationMs == 0L) maxDurationMs.toLong() else min(durationMs, maxDurationMs.toLong())

        // Keep every Nth source frame so that spacing stays even. The motion
        // engine estimates the sampling rate from the median frame interval.
        val stride = max(1.0, floor(video.frameRate / targetFps + 0.01))
        frameIntervalUs = stride * 1_000_000 / video.frameRate
        frameToleranceUs = 500_000 / video.frameRate

        openLandmarkers(gpu = true)
        return mapOf(
            "width" to video.width.toDouble(),
            "height" to video.height.toDouble(),
            "durationMs" to if (durationMs == 0L) analyzedDurationMs else durationMs,
            "analyzedDurationMs" to analyzedDurationMs,
            "trimmed" to (durationMs > maxDurationMs),
            // Android containers carry a rotation and no mirroring.
            "displayedMirrored" to false,
        )
    }

    fun nextChunk(): Map<String, Any?> {
        val video = decoder
            ?: throw VideoPoseException("CANCELLED", "The analysis was cancelled.")
        val deadline = SystemClock.elapsedRealtime() + CHUNK_MS
        val frames = mutableListOf<Map<String, Any?>>()
        var done = false
        while (
            !done && frames.size < MAXIMUM_CHUNK_FRAMES &&
            SystemClock.elapsedRealtime() < deadline
        ) {
            val frame = video.next(::checkActive, ::isDue)
            if (frame == null || frame.first > analyzedDurationMs * 1_000) {
                done = true
            } else {
                lastFrameUs = frame.first
                frames.add(detect(frame.first, frame.second))
            }
        }
        if (done) {
            // The extractor ends an incomplete download early without an error.
            if (
                lastTimestampMs < 0 ||
                (video.durationUs > 0 && lastTimestampMs < analyzedDurationMs * 0.8)
            ) {
                throw unreadableVideo()
            }
            // Reached only when the container did not state a duration.
            if (lastTimestampMs < MINIMUM_DURATION_MS - DURATION_SLACK_MS) throw tooShort()
            close()
        }
        return mapOf(
            "frames" to frames,
            "progress" to
                if (done) 1.0 else max(0L, lastTimestampMs).toDouble() / analyzedDurationMs,
            "done" to done,
        )
    }

    private fun isDue(timeUs: Long): Boolean {
        val last = lastFrameUs ?: return true
        return timeUs >= last + frameIntervalUs - frameToleranceUs
    }

    private fun detect(timeUs: Long, bitmap: Bitmap): Map<String, Any?> {
        // MediaPipe requires strictly increasing timestamps.
        val timestampMs = max(lastTimestampMs + 1, (timeUs + 500) / 1_000)
        lastTimestampMs = timestampMs
        val lastCheck = lastCheckMs
        val needsCheck =
            people == 1 && (lastCheck == null || timestampMs >= lastCheck + CHECK_INTERVAL_MS)
        if (needsCheck) lastCheckMs = timestampMs
        return try {
            run(bitmap, timestampMs, needsCheck)
        } catch (error: RuntimeException) {
            // Some drivers accept the GPU graph but fail on the first frame.
            if (!usesGpu) throw error
            Log.w(TAG, "GPU video inference failed. Using the CPU delegate.")
            openLandmarkers(gpu = false)
            run(bitmap, timestampMs, needsCheck)
        }
    }

    private fun run(
        bitmap: Bitmap,
        timestampMs: Long,
        needsCheck: Boolean,
    ): Map<String, Any?> {
        val model = checkNotNull(landmarker) { "Pose runtime is not initialized." }
        // The image is not closed, because closing it recycles the bitmap that
        // the decoder reuses.
        val image = BitmapImageBuilder(bitmap).build()
        val started = System.nanoTime()
        val detection = model.detectForVideo(image, timestampMs)
        val inferenceMs = (System.nanoTime() - started) / 1_000_000.0
        val frame = poseDetectionMap(detection, timestampMs, inferenceMs)
        val second = checker
        if (!needsCheck || second == null) return frame
        return frame + ("check" to poseDetectionMap(second.detect(image), timestampMs, 0.0))
    }

    private fun openLandmarkers(gpu: Boolean) {
        closeLandmarkers()
        fun open(delegate: Delegate) {
            landmarker = createPoseLandmarker(
                context, modelPath, delegate, RunningMode.VIDEO, people,
            )
            if (people == 1) {
                checker = createPoseLandmarker(context, modelPath, delegate, RunningMode.IMAGE)
            }
        }
        if (gpu) {
            try {
                open(Delegate.GPU)
                usesGpu = true
                return
            } catch (_: RuntimeException) {
                Log.w(TAG, "GPU video inference is unavailable. Using the CPU delegate.")
                closeLandmarkers()
            }
        }
        usesGpu = false
        open(Delegate.CPU)
    }

    private fun closeLandmarkers() {
        val models = listOfNotNull(landmarker, checker)
        landmarker = null
        checker = null
        for (model in models) {
            try {
                model.close()
            } catch (_: RuntimeException) {
                // MediaPipe can throw the earlier graph failure again on close.
                Log.w(TAG, "Video pose graph closed with an error.")
            }
        }
    }

    private fun tooShort() =
        VideoPoseException("TOO_SHORT", "The video is shorter than three seconds.")

    private companion object {
        const val TAG = "VideoPoseAnalysis"

        /**
         * Longest side of a decoded frame. The model crops people to 256
         * pixels, so larger frames only cost time.
         */
        const val MAXIMUM_SIDE = 720
        const val MINIMUM_DURATION_MS = 3_000L

        /** The last frame starts slightly before the end of the video. */
        const val DURATION_SLACK_MS = 100L
        const val CHUNK_MS = 250L
        const val CHECK_INTERVAL_MS = 1_000L
        const val MAXIMUM_CHUNK_FRAMES = 20
    }
}
