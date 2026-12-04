import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keepy/models/task.dart';
import 'package:keepy/util/dates.dart';

import 'companion_widget_test.dart' show launch, advance;

/// 날짜 화면의 위·아래 전환도 좌우와 같은 규칙을 쓴다 —
/// 끌린 거리가 아니라 **투사한 거리**로 넘길지 정한다.
void main() {
  /// 목록 끝에서 [dy] 만큼, [ms] 동안 나눠 끈 뒤 놓는다.
  /// 시간을 직접 찍어야 속도가 잡힌다 (tester.fling 은 표본이 잘려 '튕김'이 안 된다).
  Future<void> pull(WidgetTester tester, double dy, int ms) async {
    final list = find.byType(CustomScrollView).first;
    final gesture = await tester.startGesture(tester.getCenter(list));
    const steps = 5;
    for (var i = 1; i <= steps; i++) {
      await gesture.moveBy(
        Offset(0, dy / steps),
        timeStamp: Duration(milliseconds: ms ~/ steps * i),
      );
    }
    await gesture.up(timeStamp: Duration(milliseconds: ms));
    await tester.pump();
  }

  testWidgets('톡 튕기면 72px 을 못 넘겨도 다음 날로 넘어간다', (tester) async {
    final state = await launch(tester);
    final today = dayOf(state.now);
    for (final t in state.tasks.toList()) {
      state.remove(t);
    }
    state.add('오늘 일', due: today, tags: {TaskTag.assignment});
    state.add('모레 일', due: addDays(today, 2), tags: {TaskTag.lecture});
    await advance(tester);
    await tester.tap(find.byTooltip('날짜'));
    await advance(tester, 700);
    expect(sameDay(state.selectedDay, today), isTrue);

    // 위로 40px, 100ms (약 400px/s) — 거리로는 임계값(72px) 아래지만 투사하면 넘는다
    await pull(tester, -40, 100);
    expect(
      sameDay(state.selectedDay, addDays(today, 2)),
      isTrue,
      reason: '할 일이 있는 다음 날로 이동',
    );
    await advance(tester, 700);
    expect(tester.takeException(), isNull);
  });

  testWidgets('천천히 조금 끌고 놓으면 그 날에 머문다', (tester) async {
    final state = await launch(tester);
    final today = dayOf(state.now);
    for (final t in state.tasks.toList()) {
      state.remove(t);
    }
    state.add('오늘 일', due: today, tags: {TaskTag.assignment});
    state.add('모레 일', due: addDays(today, 2), tags: {TaskTag.lecture});
    await advance(tester);
    await tester.tap(find.byTooltip('날짜'));
    await advance(tester, 700);

    // 같은 40px 를 1.2초에 걸쳐 (약 33px/s) — 투사해도 임계값에 못 미친다
    await pull(tester, -40, 1200);
    expect(sameDay(state.selectedDay, today), isTrue);
    await advance(tester, 700);
    expect(tester.takeException(), isNull);
  });
}
