import 'dart:io';

import 'package:flutter/services.dart';

/// 앱 전용 캐시 폴더를 네이티브에서 받아 온다 (NFR-05).
///
/// `image_picker`는 고른 사진을 **앱 캐시에 복사**해 둔다. 복사본까지 지우려면
/// 그 폴더가 어디인지 알아야 하는데, Flutter 쪽에는 그 경로가 없다.
/// `MainActivity.kt`가 `cacheDir`를 돌려주는 채널 하나를 연다.
///
/// **절대 예외를 던지지 않는다.** 핸들러가 없는 iOS, 채널이 등록되지 않은
/// 위젯 테스트에서 OCR 흐름 전체가 죽으면 안 된다. 못 얻으면 null을 주고,
/// 부르는 쪽은 "고른 파일 한 장만 지우기"로 물러선다.
Future<Directory?> ocrCacheDir() async {
  if (!Platform.isAndroid) return null;
  try {
    final path = await const MethodChannel(
      'keepy/ocr_cache',
    ).invokeMethod<String>('cachePath');
    if (path == null || path.isEmpty) return null;
    final dir = Directory(path);
    return dir.existsSync() ? dir : null;
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  }
}
