import 'ocr_result.dart';

/// 웹 폴백 — ML Kit도 `dart:io`도 없는 환경 (MP4)
///
/// `recognize.dart`의 조건부 export가 `dart:io`가 없을 때 이 파일을 고른다.
/// 덕분에 **웹 번들에 ML Kit 코드가 들어가지 않는다.**
/// [source]는 받기만 하고 쓰지 않는다 — 모바일 쪽과 시그니처를 맞추려는 것.
Future<OcrResult> recognizeLinesImpl({
  OcrSource source = OcrSource.camera,
}) async => source == OcrSource.restore
    ? const OcrResult(cancelled: true)
    : sampleFallback();
