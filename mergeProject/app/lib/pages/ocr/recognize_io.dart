import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';

import 'ocr_cache_channel.dart';
import 'ocr_result.dart';
import 'picker_cache.dart';

/// 모바일 실제 구현 — 촬영·선택 → ML Kit 한국어 텍스트 인식 (FR-13)
///
/// 흐름: `image_picker` → `InputImage` → `TextRecognizer(korean)` →
/// blocks·lines 평탄화 → 글머리표 정리 → **사진 찌꺼기 삭제**.
///
/// 지키는 제약:
/// - CST-02 온디바이스만 — 네트워크 호출 없음
/// - NFR-02 3초 타임아웃 ([ocrTimeout])
/// - NFR-05 인식이 끝나면 캐시에 남은 사진까지 삭제 ([PickerCache])
/// - NFR-07 권한 거부 시 안내 문구 반환 ([messageForCode])
Future<OcrResult> recognizeLinesImpl({
  OcrSource source = OcrSource.camera,
}) async {
  // 결과 되찾기는 안드로이드에만 있는 사정이다. 다른 곳에서는 조용히 빈손으로
  // 돌아온다 — 데스크톱·테스트에서 샘플이 저절로 뜨면 안 된다.
  if (source == OcrSource.restore && !Platform.isAndroid) {
    return const OcrResult(cancelled: true);
  }
  // 데스크톱(windows·macos·linux)은 `dart:io`는 있지만 ML Kit 플러그인이 없다.
  // 호출하면 MissingPluginException이 나므로 여기서 샘플 폴백으로 빠진다.
  if (!Platform.isAndroid && !Platform.isIOS) return sampleFallback();

  final dir = await ocrCacheDir();
  final cache = dir == null ? null : PickerCache(dir);
  final before = cache == null ? const <String>{} : await cache.snapshot();
  final picked = <XFile>[];

  try {
    final picker = ImagePicker();
    if (source == OcrSource.restore) {
      final lost = await picker.retrieveLostData();
      final files = lost.files;
      if (files != null) picked.addAll(files);
      final error = lost.exception;
      if (error != null) return OcrResult(message: messageForCode(error.code));
    } else {
      // 원본 해상도를 유지한다. 축소 복사본이 캐시에 하나 더 생기는 것도 막는다.
      final shot = await picker.pickImage(
        source: source == OcrSource.gallery
            ? ImageSource.gallery
            : ImageSource.camera,
        requestFullMetadata: false,
      );
      if (shot != null) picked.add(shot);
    }

    // 사용자가 취소함 — 안내 없이 가져오기 화면에 머문다
    if (picked.isEmpty) return const OcrResult(cancelled: true);

    return await _recognize(picked.first.path);
  } on PlatformException catch (e) {
    return OcrResult(message: messageForCode(e.code));
  } finally {
    await _wipe(cache, before, picked);
  }
}

/// 인식 구간만 잰다 — 카메라 앱에 머문 시간은 사용자 쪽이라 빼놓는다 (NFR-02).
Future<OcrResult> _recognize(String path) async {
  final sw = Stopwatch()..start();
  final recognizer = TextRecognizer(script: TextRecognitionScript.korean);
  try {
    // 한국어 인식기는 라틴 문자도 같이 읽는다. 인식기를 두 번 돌려 합치면
    // 같은 줄이 두 번 잡히므로 한 번만 돌린다.
    final text = await recognizer
        .processImage(InputImage.fromFilePath(path))
        .timeout(ocrTimeout);
    sw.stop();
    return OcrResult(lines: toCandidates(_toLines(text)), elapsed: sw.elapsed);
  } on TimeoutException {
    return const OcrResult(elapsed: ocrTimeout, message: timeoutMessage);
  } on PlatformException catch (e) {
    return OcrResult(message: messageForCode(e.code));
  } finally {
    await _close(recognizer);
  }
}

/// blocks → lines 평탄화
List<String> _toLines(RecognizedText text) => [
  for (final block in text.blocks)
    for (final line in block.lines) line.text,
];

/// 사진을 기기에 남기지 않는다 (NFR-05).
///
/// 캐시 폴더를 알면 찌꺼기까지 훑어 지우고, 모르면(iOS·테스트) 받은 파일만 지운다.
Future<void> _wipe(
  PickerCache? cache,
  Set<String> before,
  List<XFile> picked,
) async {
  if (cache != null) {
    await cache.clean(before, picked.map((f) => f.path));
    return;
  }
  for (final f in picked) {
    try {
      final file = File(f.path);
      if (file.existsSync()) await file.delete();
    } on FileSystemException {
      // 지우지 못해도 인식 흐름은 계속한다
    }
  }
}

/// 인식기 자원 해제. 실패해도 결과에 영향을 주지 않는다.
Future<void> _close(TextRecognizer recognizer) async {
  try {
    await recognizer.close();
  } on PlatformException {
    // 이미 닫혔거나 플러그인이 없는 경우
  }
}
