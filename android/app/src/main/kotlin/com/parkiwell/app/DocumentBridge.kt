package com.parkiwell.app

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Bundle
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.print.PageRange
import android.print.PrintAttributes
import android.print.PrintDocumentAdapter
import android.print.PrintDocumentInfo
import android.print.PrintManager
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException
import java.io.InputStream
import kotlin.concurrent.thread

/**
 * Saves and prints a file that the app has written. `exported_file.dart` sends
 * the calls with the path of the file, because an intent cannot carry a large one.
 *
 * All functions run on the main thread.
 */
internal class DocumentBridge(
    messenger: BinaryMessenger,
    private val activity: Activity,
) : MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, CHANNEL_NAME)
    private val mainThread = Handler(Looper.getMainLooper())

    /**
     * The file that waits for a place, while the save dialog is open. It outlives
     * the activity, which the system can end behind the dialog.
     */
    private var pendingPath: String? = null

    /** Null when the activity was created again. Nobody waits for the answer then. */
    private var pendingResult: MethodChannel.Result? = null

    init {
        channel.setMethodCallHandler(this)
    }

    fun close() {
        channel.setMethodCallHandler(null)
        pendingResult = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "save" -> save(call, result)
            "print" -> print(call, result)
            "canPrint" -> result.success(
                activity.packageManager.hasSystemFeature(PackageManager.FEATURE_PRINTING),
            )
            else -> result.notImplemented()
        }
    }

    // Save

    private fun save(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path")
        val name = call.argument<String>("name")
        val mimeType = call.argument<String>("mimeType")
        if (path == null || name == null || mimeType == null || pendingPath != null) {
            result.error(FAILED, "The save dialog cannot open", null)
            return
        }
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = mimeType
            putExtra(Intent.EXTRA_TITLE, name)
        }
        pendingPath = path
        pendingResult = result
        try {
            activity.startActivityForResult(intent, SAVE_REQUEST)
        } catch (error: ActivityNotFoundException) {
            finishSave { it.error(FAILED, error.message, null) }
        }
    }

    fun saveState(state: Bundle) {
        pendingPath?.let { state.putString(PENDING_PATH, it) }
    }

    fun restoreState(state: Bundle?) {
        pendingPath = state?.getString(PENDING_PATH)
    }

    /** Whether the result belongs to the save dialog. */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != SAVE_REQUEST) return false
        val target = data?.data
        if (resultCode != Activity.RESULT_OK || target == null) {
            finishSave { it.success(false) }
            return true
        }
        // The file is opened before anything else runs, because a new start of the
        // app removes old exports.
        val source = try {
            pendingPath?.let { FileInputStream(it) }
        } catch (_: IOException) {
            null
        }
        val resolver = activity.applicationContext.contentResolver
        thread(name = "save-document") {
            val isNew = isEmpty(target)
            val error = copy(source, target)
            if (error != null && isNew) {
                // An empty document with this name would look like a saved one.
                runCatching { DocumentsContract.deleteDocument(resolver, target) }
            }
            mainThread.post {
                finishSave {
                    if (error == null) it.success(true) else it.error(FAILED, error, null)
                }
            }
        }
        return true
    }

    /**
     * Whether [target] is known to be empty, as a document is that the dialog has
     * just created. The person can also choose one that exists, and it stays theirs
     * when the save fails.
     */
    private fun isEmpty(target: Uri): Boolean = runCatching {
        activity.applicationContext.contentResolver
            .query(target, arrayOf(OpenableColumns.SIZE), null, null, null)
            ?.use { it.moveToFirst() && !it.isNull(0) && it.getLong(0) == 0L }
    }.getOrNull() ?: false

    /** Copies [source] to [target] and closes both. Returns what went wrong, or null. */
    private fun copy(source: InputStream?, target: Uri): String? {
        if (source == null) return "The file is gone"
        return try {
            source.use { input ->
                // "wt" replaces a longer document that the person chose to overwrite.
                val output = activity.applicationContext.contentResolver
                    .openOutputStream(target, "wt")
                    ?: return "The place cannot be opened"
                output.use { input.copyTo(it) }
            }
            null
        } catch (error: Exception) {
            // A provider of documents is another app and can throw anything.
            error.message ?: error.javaClass.simpleName
        }
    }

    private fun finishSave(answer: (MethodChannel.Result) -> Unit) {
        val result = pendingResult
        pendingPath = null
        pendingResult = null
        result?.let(answer)
    }

    // Print

    private fun print(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path")
        val name = call.argument<String>("name")
        val pages = call.argument<Int>("pages")
        if (path == null || name == null || pages == null) {
            result.error(FAILED, "The file cannot be printed", null)
            return
        }
        val adapter = FileAdapter(File(path), name, pages) { failure ->
            if (failure == null) result.success(null) else result.error(FAILED, failure, null)
        }
        try {
            val manager = activity.getSystemService(Context.PRINT_SERVICE) as PrintManager
            manager.print(name.removeSuffix(".pdf"), adapter, null)
        } catch (error: RuntimeException) {
            // Without a print service there is no dialog, and `onFinish` never runs.
            result.error(FAILED, error.message, null)
        }
    }

    /** Hands a finished PDF to the print system, which scales it to the paper. */
    private class FileAdapter(
        private val file: File,
        private val name: String,
        private val pages: Int,
        private val onClosed: (failure: String?) -> Unit,
    ) : PrintDocumentAdapter() {
        @Volatile
        private var failure: String? = null

        override fun onLayout(
            oldAttributes: PrintAttributes?,
            newAttributes: PrintAttributes?,
            cancellationSignal: CancellationSignal?,
            callback: LayoutResultCallback,
            extras: Bundle?,
        ) {
            if (cancellationSignal?.isCanceled == true) {
                callback.onLayoutCancelled()
                return
            }
            val info = PrintDocumentInfo.Builder(name)
                .setContentType(PrintDocumentInfo.CONTENT_TYPE_DOCUMENT)
                .setPageCount(pages)
                .build()
            callback.onLayoutFinished(info, newAttributes != oldAttributes)
        }

        override fun onWrite(
            pageRanges: Array<out PageRange>?,
            destination: ParcelFileDescriptor,
            cancellationSignal: CancellationSignal?,
            callback: WriteResultCallback,
        ) {
            thread(name = "print-document") {
                try {
                    file.inputStream().use { input ->
                        FileOutputStream(destination.fileDescriptor).use { input.copyTo(it) }
                    }
                    failure = null
                    callback.onWriteFinished(arrayOf(PageRange.ALL_PAGES))
                } catch (error: IOException) {
                    // The print system closes the destination when it cancels.
                    if (cancellationSignal?.isCanceled == true) {
                        callback.onWriteCancelled()
                    } else {
                        failure = error.message ?: "The file cannot be read"
                        callback.onWriteFailed(null)
                    }
                }
            }
        }

        /** The dialog is closed, and the print system no longer needs the file. */
        override fun onFinish() = onClosed(failure)
    }

    private companion object {
        const val CHANNEL_NAME = "parkiwell/documents"
        const val FAILED = "document_failed"
        const val PENDING_PATH = "parkiwell.pending_document"
        const val SAVE_REQUEST = 7301
    }
}
