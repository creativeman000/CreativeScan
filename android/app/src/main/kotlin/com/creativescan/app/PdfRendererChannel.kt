package com.creativescan.app

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Native read-only PDF metadata & page-by-page renderer using Android PdfRenderer.
 *
 * Guarantees:
 * - Runs off the Android main thread on a dedicated single-thread executor.
 * - Opens files strictly MODE_READ_ONLY (never modifies original PDF bytes).
 * - Always closes PdfRenderer.Page, PdfRenderer, ParcelFileDescriptor, and Bitmap.
 * - Resolution-aware downscaling prevents OOM on budget Android devices.
 */
class PdfRendererChannel(messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, CHANNEL_NAME)
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getPdfInfo" -> {
                val path = call.argument<String>("filePath")
                if (path.isNullOrBlank()) {
                    result.error("INVALID_ARG", "filePath is required", null)
                    return
                }
                executor.execute { handleGetPdfInfo(path, result) }
            }
            "renderPage" -> {
                val path = call.argument<String>("filePath")
                val pageIndex = call.argument<Int>("pageIndex") ?: 0
                val maxDimension = (call.argument<Int>("maxDimension") ?: 1600).coerceIn(128, 4096)
                if (path.isNullOrBlank()) {
                    result.error("INVALID_ARG", "filePath is required", null)
                    return
                }
                executor.execute { handleRenderPage(path, pageIndex, maxDimension, result) }
            }
            else -> result.notImplemented()
        }
    }

    private fun handleGetPdfInfo(path: String, result: MethodChannel.Result) {
        val file = File(path)
        if (!file.exists() || !file.canRead()) {
            mainHandler.post { result.error("NOT_FOUND", "PDF file unreadable", null) }
            return
        }

        var pfd: ParcelFileDescriptor? = null
        var renderer: PdfRenderer? = null
        try {
            pfd = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
            renderer = PdfRenderer(pfd)
            val count = renderer.pageCount
            val pages = ArrayList<Map<String, Any>>(count)
            for (i in 0 until count) {
                val page = renderer.openPage(i)
                try {
                    pages.add(
                        mapOf(
                            "index" to i,
                            "width" to page.width.toDouble(),
                            "height" to page.height.toDouble(),
                        ),
                    )
                } finally {
                    page.close()
                }
            }
            val payload = mapOf(
                "pageCount" to count,
                "pages" to pages,
            )
            mainHandler.post { result.success(payload) }
        } catch (e: SecurityException) {
            mainHandler.post { result.error("LOCKED_PDF", "Password-protected PDF", null) }
        } catch (e: Exception) {
            mainHandler.post { result.error("PDF_ERROR", e.message ?: "Unable to read PDF", null) }
        } finally {
            try { renderer?.close() } catch (_: Exception) {}
            try { pfd?.close() } catch (_: Exception) {}
        }
    }

    private fun handleRenderPage(
        path: String,
        pageIndex: Int,
        maxDimension: Int,
        result: MethodChannel.Result,
    ) {
        val file = File(path)
        if (!file.exists() || !file.canRead()) {
            mainHandler.post { result.error("NOT_FOUND", "PDF file unreadable", null) }
            return
        }

        var pfd: ParcelFileDescriptor? = null
        var renderer: PdfRenderer? = null
        var page: PdfRenderer.Page? = null
        var bitmap: Bitmap? = null
        try {
            pfd = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
            renderer = PdfRenderer(pfd)
            if (pageIndex < 0 || pageIndex >= renderer.pageCount) {
                mainHandler.post { result.error("OUT_OF_RANGE", "Invalid pageIndex", null) }
                return
            }

            page = renderer.openPage(pageIndex)
            val srcW = max(1, page.width)
            val srcH = max(1, page.height)
            val longEdge = max(srcW, srcH)
            val scale = min(4.0, maxDimension.toDouble() / longEdge.toDouble())
            val outW = max(1, (srcW * scale).roundToInt())
            val outH = max(1, (srcH * scale).roundToInt())

            bitmap = Bitmap.createBitmap(outW, outH, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            canvas.drawColor(Color.WHITE)
            page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)

            val out = ByteArrayOutputStream()
            bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)
            val bytes = out.toByteArray()
            mainHandler.post { result.success(bytes) }
        } catch (e: SecurityException) {
            mainHandler.post { result.error("LOCKED_PDF", "Password-protected PDF", null) }
        } catch (e: Exception) {
            mainHandler.post { result.error("PDF_RENDER_ERROR", e.message ?: "Render failed", null) }
        } finally {
            try { page?.close() } catch (_: Exception) {}
            try { renderer?.close() } catch (_: Exception) {}
            try { pfd?.close() } catch (_: Exception) {}
            try { bitmap?.recycle() } catch (_: Exception) {}
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        executor.shutdown()
    }

    companion object {
        const val CHANNEL_NAME = "com.creativescan.app/pdf_renderer"
    }
}
