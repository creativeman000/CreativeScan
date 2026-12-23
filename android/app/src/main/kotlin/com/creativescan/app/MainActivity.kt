package com.creativescan.app

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var pdfRendererChannel: PdfRendererChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        pdfRendererChannel = PdfRendererChannel(flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        pdfRendererChannel?.dispose()
        pdfRendererChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
