package kr.ac.hansung.keepy

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    /// 앱 캐시 폴더 경로를 Flutter 쪽에 알려 준다 (MP4 / NFR-05).
    /// image_picker 가 사진을 여기에 복사해 두므로, 인식이 끝난 뒤
    /// 그 복사본까지 지우려면 경로가 필요하다.
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "keepy/ocr_cache")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "cachePath" -> result.success(cacheDir.absolutePath)
                    else -> result.notImplemented()
                }
            }
    }
}
