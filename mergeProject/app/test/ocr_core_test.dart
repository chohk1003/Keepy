import 'package:flutter_test/flutter_test.dart';
import 'package:keepy/pages/ocr/ocr_result.dart';

/// OCR 공통 코어 — `dart:io`·ML Kit 없이 도는 부분만 검사한다.
/// 인식 자체는 기기에서만 되므로 여기서 다루지 않는다.
void main() {
  group('toCandidates — 줄을 할 일 후보로', () {
    test('글머리표를 뗀다', () {
      expect(
        toCandidates(['• 장보기', '● 과제', '▪ 회의', '◦ 청소']),
        ['장보기', '과제', '회의', '청소'],
      );
    });

    test('하이픈·별표도 뗀다 (뒤에 공백이 있을 때만)', () {
      expect(toCandidates(['- 우유', '* 계란', '— 빵']), ['우유', '계란', '빵']);
    });

    test('붙여 쓴 하이픈은 제목의 일부로 본다', () {
      expect(toCandidates(['A-1 과제']), ['A-1 과제']);
    });

    test('번호를 뗀다', () {
      expect(
        toCandidates(['1. 운영체제', '2) 컴그', '(3) 팀플']),
        ['운영체제', '컴그', '팀플'],
      );
    });

    test('기호만 있는 줄과 빈 줄은 버린다', () {
      expect(toCandidates(['•', '   ', '', '-', '과제']), ['과제']);
    });

    test('한 덩어리로 들어온 여러 줄도 나눈다', () {
      expect(toCandidates(['과제\n회의\r\n청소']), ['과제', '회의', '청소']);
    });

    test('앞뒤 공백만 떼고 가운데는 건드리지 않는다', () {
      expect(toCandidates(['  팀플 회의록  정리  ']), ['팀플 회의록  정리']);
    });

    test('한글·영문이 섞인 줄을 그대로 둔다', () {
      expect(toCandidates(['- OS 과제 3장']), ['OS 과제 3장']);
    });
  });

  group('messageForCode — 권한 거부 안내 (NFR-07)', () {
    test('카메라 거부', () {
      expect(messageForCode('camera_access_denied'), cameraDeniedMessage);
    });

    test('설정에서 막아 둔 경우는 다른 문구', () {
      expect(messageForCode('camera_access_restricted'), cameraBlockedMessage);
      expect(
        messageForCode('camera_access_denied_without_prompt'),
        cameraBlockedMessage,
      );
      expect(cameraBlockedMessage, isNot(cameraDeniedMessage));
    });

    test('카메라가 없으면 사진 선택을 안내', () {
      expect(messageForCode('no_available_camera'), noCameraMessage);
    });

    test('사진 접근 거부', () {
      expect(messageForCode('photo_access_denied'), photoDeniedMessage);
      expect(messageForCode('photo_access_restricted'), photoDeniedMessage);
    });

    test('모르는 코드는 기본 문구로 떨어진다', () {
      expect(messageForCode('something_new'), genericFailMessage);
      expect(messageForCode(''), genericFailMessage);
    });

    test('모든 문구가 두 줄이다 (팝업 레이아웃 전제)', () {
      for (final m in [
        cameraDeniedMessage,
        cameraBlockedMessage,
        noCameraMessage,
        photoDeniedMessage,
        invalidImageMessage,
        genericFailMessage,
        timeoutMessage,
      ]) {
        expect(m.split('\n').length, 2, reason: m);
      }
    });
  });

  group('OcrResult', () {
    test('기본값은 빈 결과', () {
      const r = OcrResult();
      expect(r.hasLines, isFalse);
      expect(r.elapsedMs, 0);
      expect(r.message, isNull);
      expect(r.cancelled, isFalse);
    });

    test('elapsedMs — README에 적을 값', () {
      const r = OcrResult(elapsed: Duration(milliseconds: 842));
      expect(r.elapsedMs, 842);
    });

    test('샘플 폴백은 배지용 표시를 켜고 줄을 돌려준다', () async {
      final r = await sampleFallback();
      expect(r.sample, isTrue);
      expect(r.lines, sampleLines);
      expect(r.elapsed, greaterThan(Duration.zero));
    });
  });
}
