/// 플랫폼 공통 OCR 타입·상수 (MP4)
///
/// 여기에는 `dart:io`·ML Kit 의존이 없어야 한다. 웹 빌드도 이 파일을 컴파일하고,
/// 단위 테스트도 이 파일만 읽는다.
library;

/// 사진을 어디서 받을지.
///
/// `image_picker`의 `ImageSource`를 그대로 쓰지 않는 이유: 웹 폴백(`recognize_stub`)이
/// 같은 시그니처를 가져야 하는데, 그쪽에 사진 패키지를 끌어들이고 싶지 않다.
enum OcrSource {
  camera,
  gallery,

  /// 안드로이드가 카메라를 띄운 사이에 앱을 정리했을 때 결과를 되찾는다.
  restore,
}

/// 인식 제한 시간 (NFR-02: 촬영 → 검토 화면 3초 이내)
const Duration ocrTimeout = Duration(seconds: 3);

/// 폴백에서 흉내 내는 인식 시간
const Duration _sampleDelay = Duration(milliseconds: 900);

/// 웹·데스크톱 폴백용 샘플 5줄. ML Kit은 모바일 전용이라 여기서는 실제 인식을 못 한다.
const List<String> sampleLines = [
  '운영체제 과제 제출',
  '장보기 우유 계란',
  '팀플 회의록 정리',
  '도서관 책 반납',
  '컴그 4장 복습',
];

/// 타임아웃 안내 (NFR-02)
const String timeoutMessage = '인식 3초 초과\n글자가 크게 보이도록 다시 촬영';

/// 권한 거부 안내 (NFR-07)
const String cameraDeniedMessage = '카메라 권한 없음\n설정 > Keepy > 카메라 허용';

/// 설정에서 아예 막아 둔 경우 — 앱이 다시 물어볼 수 없다 (NFR-07)
const String cameraBlockedMessage = '카메라를 쓸 수 없음\n설정에서 허용하거나 사진을 선택';

/// 기기에 쓸 수 있는 카메라가 없음
const String noCameraMessage = '카메라를 열 수 없음\n기존 사진을 선택';

/// 사진 접근 거부 안내 (NFR-07)
const String photoDeniedMessage = '사진 권한 없음\n설정 > Keepy > 사진 허용';

/// 고른 사진을 못 읽음
const String invalidImageMessage = '사진을 읽을 수 없음\n다른 사진으로 다시 시도';

/// 그 밖의 실패
const String genericFailMessage = '인식 실패\n다시 촬영';

/// `image_picker`가 주는 오류 코드를 사용자 문구로 바꾼다 (NFR-07).
///
/// 코드는 기기·OS 버전마다 다르게 온다. 실기기에서 기본 분기([genericFailMessage])로
/// 떨어지면 그때 본 코드를 여기에 더하면 된다.
String messageForCode(String code) => switch (code) {
  'camera_access_denied' => cameraDeniedMessage,
  'camera_access_restricted' ||
  'camera_access_denied_without_prompt' => cameraBlockedMessage,
  'no_available_camera' => noCameraMessage,
  'photo_access_denied' || 'photo_access_restricted' => photoDeniedMessage,
  'invalid_image' => invalidImageMessage,
  _ => genericFailMessage,
};

/// 인식된 줄을 '할 일 후보'로 다듬는다 (도현님 `OcrViewModel.extractTaskCandidates`).
///
/// 종이 메모는 보통 글머리표나 번호를 달고 있는데, 그대로 할 일 제목이 되면
/// `• 장보기` 처럼 남는다. 앞쪽 기호만 떼고 빈 줄은 버린다.
/// 길이 제한(1~100자)은 저장할 때 `AppState`가 적용한다 (CST-03).
List<String> toCandidates(Iterable<String> lines) {
  final out = <String>[];
  for (final raw in lines) {
    for (final part in raw.split(RegExp(r'\r\n?|\n'))) {
      final s = part
          .trim()
          .replaceFirst(_leadingMark, '')
          .trim();
      if (s.isNotEmpty) out.add(s);
    }
  }
  return out;
}

/// 줄 앞의 글머리표(`• ● ▪ ◦ - – — *`)와 번호(`1.` `1)` `(2)`)
final RegExp _leadingMark = RegExp(
  r'^(?:[•●▪◦]\s*|[\-–—*](?:\s+|$)|\(?\d+[.)]\s+)',
);

/// 인식 결과 한 묶음.
///
/// 실패·거부·타임아웃도 예외를 던지지 않고 이 타입으로 돌려준다.
/// 가져오기 화면이 분기 하나로 처리할 수 있게 하려는 것.
class OcrResult {
  const OcrResult({
    this.lines = const [],
    this.elapsed = Duration.zero,
    this.sample = false,
    this.message,
    this.cancelled = false,
  });

  /// 인식된 줄 (빈 줄 제거·글머리표 제거됨)
  final List<String> lines;

  /// 실측 소요 시간. 제출 시 README에 적을 값 (NFR-02)
  final Duration elapsed;

  /// 웹·데스크톱 폴백인지 — 검토 화면의 '샘플' 배지 조건
  final bool sample;

  /// 사용자에게 보일 안내 문구. 정상이면 null (NFR-02, NFR-07)
  final String? message;

  /// 사용자가 촬영·선택을 취소함 — 안내 없이 가져오기 화면에 머문다
  final bool cancelled;

  bool get hasLines => lines.isNotEmpty;

  /// README에 적을 ms 값
  int get elapsedMs => elapsed.inMilliseconds;
}

/// ML Kit을 못 쓰는 플랫폼(웹·데스크톱)에서 쓰는 샘플 폴백.
Future<OcrResult> sampleFallback() async {
  final sw = Stopwatch()..start();
  await Future<void>.delayed(_sampleDelay);
  sw.stop();
  return OcrResult(lines: sampleLines, elapsed: sw.elapsed, sample: true);
}
