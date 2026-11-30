import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keepy/services/ocr_service.dart';
import 'package:keepy/ui/ocr/ocr_review_sheet.dart';

void main() {
  test('줄 단위로 나누고 글머리표·빈 줄·중복을 정리한다 (FR-13)', () {
    const text = '''
- 자료구조 3주차 과제
• 팀 프로젝트 회의 준비

1. 알고리즘 복습
2) 알고리즘 복습
☐ 도서관 책 반납
''';
    expect(splitCandidates(text), <String>[
      '자료구조 3주차 과제',
      '팀 프로젝트 회의 준비',
      '알고리즘 복습',
      '도서관 책 반납',
    ]);
  });

  test('100자를 넘는 줄은 100자로 자른다 (CST-03)', () {
    final result = splitCandidates('가' * 130);
    expect(result.single.length, 100);
  });

  test('인식 결과 요약에 줄 수와 처리 시간(초, 소수 둘째 자리)을 적는다 (MP4)', () {
    const scan = OcrScan(<String>['가', '나', '다'], elapsed: Duration(milliseconds: 843));
    expect(scan.summary, '3줄 · 0.84초');
    expect(const OcrScan(<String>['가']).summary, '1줄');
  });

  testWidgets('검토 화면 위쪽에 인식 시간이 보인다 (MP4)', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showOcrReview(context, <String>['자료구조 과제', '회의 준비'],
              elapsed: const Duration(milliseconds: 1250)),
          child: const Text('열기'),
        ),
      ),
    ));
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ocr-meta')), findsOneWidget);
    expect(find.text('온디바이스 인식 · 2줄 · 1.25초'), findsOneWidget);
    expect(find.text('선택한 2개 추가'), findsOneWidget);
  });
}
