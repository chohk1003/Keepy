import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keepy/pages/ocr_pages.dart';
import 'package:keepy/state/app_state.dart';
import 'package:keepy/util/dates.dart';

/// 검토 화면 → 할 일 저장 (`addEach`). 후보마다 기한이 다를 수 있다.
void main() {
  late AppState s;

  setUp(() => s = AppState(seed: false));
  tearDown(() => s.dispose());

  testWidgets('Android 사진 선택 거부 시 안내를 표시하고 가져오기 화면에 머문다', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: ImportPage()));
    await tester.pump();

    final photoButton = find.byKey(const Key('ocr-gallery'));
    await tester.tap(photoButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('허용 안 함'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(
      find.text('사진 접근을 허용하지 않았어요.\n사진 선택을 다시 눌러 시도할 수 있어요.'),
      findsOneWidget,
    );
    expect(find.byType(ReviewPage), findsNothing);
    await tester.tap(find.text('확인'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(photoButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('사진 선택 열기'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(ReviewPage), findsOneWidget);
  }, variant: const TargetPlatformVariant({TargetPlatform.android}));

  testWidgets('OCR 검토 달력에서 후보 한 개의 기한을 고른다', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: ReviewPage(lines: ['자료 읽기', '발표 연습'])),
    );

    final firstDue = find.byKey(const Key('ocr-due-0'));
    final secondDue = find.byKey(const Key('ocr-due-1'));
    await tester.tap(firstDue);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(CalendarDatePicker), findsOneWidget);
    await tester.tap(find.text('15'));
    await tester.pumpAndSettle();

    final today = DateTime.now();
    final date = DateTime(today.year, today.month, 15);
    expect(find.byType(CalendarDatePicker), findsNothing);
    expect(
      find.descendant(of: firstDue, matching: find.text(dueLabel(date))),
      findsOneWidget,
    );
    expect(
      find.descendant(of: secondDue, matching: find.text('기한')),
      findsOneWidget,
    );
  });

  test('후보마다 다른 기한으로 들어간다', () {
    final today = dayOf(DateTime.now());
    final n = s.addEach([
      (title: '과제', due: today),
      (title: '회의', due: addDays(today, 2)),
      (title: '청소', due: null),
    ]);

    expect(n, 3);
    final byTitle = {for (final t in s.tasks) t.title: t};
    expect(sameDay(byTitle['과제']!.due, today), isTrue);
    expect(sameDay(byTitle['회의']!.due, addDays(today, 2)), isTrue);
    expect(byTitle['청소']!.due, isNull);
  });

  test('넘긴 순서대로 목록 위에서부터 쌓인다', () {
    s.addEach([
      (title: '첫째', due: null),
      (title: '둘째', due: null),
      (title: '셋째', due: null),
    ]);
    expect(s.tasks.map((t) => t.title).toList(), ['첫째', '둘째', '셋째']);
  });

  test('100자를 넘으면 자른다 (CST-03)', () {
    s.addEach([(title: '가' * 150, due: null)]);
    expect(s.tasks.single.title.length, AppState.maxTitle);
  });

  test('빈 제목은 건너뛰고 추가한 개수만 돌려준다', () {
    final n = s.addEach([
      (title: '  ', due: null),
      (title: '과제', due: null),
      (title: '', due: null),
    ]);
    expect(n, 1);
    expect(s.tasks.single.title, '과제');
  });

  test('하나도 못 넣으면 0을 돌려주고 목록이 그대로다', () {
    final n = s.addEach([(title: '   ', due: null)]);
    expect(n, 0);
    expect(s.tasks, isEmpty);
  });

  test('기한이 있으면 시·분을 버리고 날짜만 남긴다', () {
    final noon = DateTime(2026, 11, 30, 12, 34);
    s.addEach([(title: '과제', due: noon)]);
    final due = s.tasks.single.due!;
    expect(due, DateTime(2026, 11, 30));
  });

  group('addAll — 기존 호출부가 그대로 동작한다', () {
    test('공통 기한이 모두에게 적용된다', () {
      final day = DateTime(2026, 12, 1);
      final n = s.addAll(['과제', '회의'], due: day);
      expect(n, 2);
      for (final t in s.tasks) {
        expect(sameDay(t.due, day), isTrue);
      }
    });

    test('빈 줄은 빼고 순서를 지킨다', () {
      final n = s.addAll(['첫째', '  ', '둘째']);
      expect(n, 2);
      expect(s.tasks.map((t) => t.title).toList(), ['첫째', '둘째']);
    });

    test('100자로 자르는 규칙이 addEach 와 같다', () {
      s.addAll(['나' * 150]);
      expect(s.tasks.single.title.length, AppState.maxTitle);
    });
  });
}
