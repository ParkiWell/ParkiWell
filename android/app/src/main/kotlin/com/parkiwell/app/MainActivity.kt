package com.parkiwell.app

import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity: FlutterActivity() {
    private var motionPoseBridge: MotionPoseBridge? = null
    private var documentBridge: DocumentBridge? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // It creates the engine, and with it the bridges.
        super.onCreate(savedInstanceState)
        documentBridge?.restoreState(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        motionPoseBridge = MotionPoseBridge(messenger, applicationContext)
        documentBridge = DocumentBridge(messenger, this)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        motionPoseBridge?.close()
        motionPoseBridge = null
        documentBridge?.close()
        documentBridge = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        documentBridge?.saveState(outState)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (documentBridge?.onActivityResult(requestCode, resultCode, data) == true) return
        super.onActivityResult(requestCode, resultCode, data)
    }
}
