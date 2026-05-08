package com.rmidali.cie_reader

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cie/jpeg2000")
            .setMethodCallHandler { call, result ->
                if (call.method != "decodeToPng") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }

                val jpeg2000Bytes = call.arguments as? ByteArray
                if (jpeg2000Bytes == null) {
                    result.error("invalid_arguments", "Attesi bytes JPEG2000", null)
                    return@setMethodCallHandler
                }

                try {
                    result.success(Jpeg2000Decoder.decodeToPng(jpeg2000Bytes))
                } catch (error: Exception) {
                    result.error("decode_failed", error.localizedMessage, null)
                }
            }
    }
}
