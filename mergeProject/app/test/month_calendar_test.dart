import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keepy/util/dates.dart';

import 'companion_widget_test.dart' show launch, advance;

/// 날짜 화면 제목을 누르면 한 달 전체가 펼쳐진다 (서윤님 구현 이식).
void main() {
  Future<void> openDateTab(WidgetTester tester) async {
    await tester.tap(find.byTooltip('날짜'));
    await advance(tester, 700);
  }

  Size calendarSize(WidgetTester tester) =>
      tester.getSize(find.byKey(const Key('calendar-area')));

  testWidgets('제목을 누르면 달력이 한 달 전체로 커진다', (tester) async {
    final state = await launch(tester);
    await openDateTab(tester);

    final before = calendarSize(tester);
    expect(state.monthView, isFalse);

    await tester.tap(find.byKey(const Key('month-title')));
    await advance(tester, 700);

    expect(state.monthView, isTrue);
    expect(calendarSize(tester).height, greaterThan(before.height));
    expect(tester.takeException(), isNull);
  });

  testWidgets('펼친 달의 1일부터 말일까지 모두 보인다', (tester) async {
    final state = await launch(tester);
    await openDateTab(tester);
    await tester.tap(find.byKey(const Key('month-title')));
    await advance(tester, 700);

    final month = state.monthAnchor;
    final last = DateTime(month.year, month.month + 1, 0).day;
    for (final day in [1, 15, last]) {
      expect(
        find.text('$day'),
        findsWidgets,
        reason: '$month월 $day일 칸이 보여야 한다',
      );
    }
  });

  testWidgets('월 보기에서 화살표는 달 단위로 움직인다', (tester) async {
    final state = await launch(tester);
    await openDateTab(tester);
    await tester.tap(find.byKey(const Key('month-title')));
    await advance(tester, 700);

    final start = state.monthAnchor;
    await tester.tap(find.byIcon(CupertinoIcons.chevron_right).first);
    await advance(tester, 700);

    expect(state.monthAnchor.month, DateTime(start.year, start.month + 1).month);
    expect(state.weekOffset, 0, reason: '주 오프셋은 건드리지 않는다');
  });

  testWidgets('월 보기에서는 행 수 고르기를 숨긴다', (tester) async {
    await launch(tester);
    await openDateTab(tester);
    expect(find.byKey(const Key('calendar-rows')), findsOneWidget);

    await tester.tap(find.byKey(const Key('month-title')));
    await advance(tester, 700);

    expect(find.byKey(const Key('calendar-rows')), findsNothing);
  });

  testWidgets('접으면 고른 날이 보이도록 주를 맞춘다', (tester) async {
    final state = await launch(tester);
    await openDateTab(tester);
    await tester.tap(find.byKey(const Key('month-title')));
    await advance(tester, 700);

    // 다음 달로 넘어가 그 달 15일을 고른다
    await tester.tap(find.byIcon(CupertinoIcons.chevron_right).first);
    await advance(tester, 700);
    final target = DateTime(
      state.monthAnchor.year,
      state.monthAnchor.month,
      15,
    );
    state.selectDay(target, syncWeek: false);
    await advance(tester);

    await tester.tap(find.byKey(const Key('month-title')));
    await advance(tester, 700);

    expect(state.monthView, isFalse);
    final today = dayOf(DateTime.now());
    final shown = addDays(weekStart(today), state.weekOffset * 7);
    expect(
      dayDiff(shown, target),
      inInclusiveRange(0, 6),
      reason: '고른 날이 보이는 주 안에 있어야 한다',
    );
    expect(tester.takeException(), isNull);
  });

  group('monthRows', () {
    test('일요일 시작 격자에 담을 줄 수', () {
      // 2026-11-01 은 일요일 → 30일이 딱 다섯 줄
      expect(monthRows(DateTime(2026, 11)), 5);
      // 2026-02 는 28일이고 1일이 일요일 → 네 줄
      expect(monthRows(DateTime(2026, 2)), 4);
      // 2026-08-01 은 토요일 → 여섯 줄로 넘어간다
      expect(monthRows(DateTime(2026, 8)), 6);
    });
  });
}
