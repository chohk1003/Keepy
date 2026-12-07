import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keepy/services/task_reminders.dart';
import 'package:keepy/state/app_state.dart';

void main() {
  test('당일과 사전 알림을 현지 날짜에 맞춰 묶고 지난 시각은 건너뛴다', () {
    final state = AppState();
    addTearDown(state.dispose);
    state.setNotifyTime(const TimeOfDay(hour: 8, minute: 30));
    state.toggleRemind(1);
    state.toggleRemind(2);
    state.add('첫 할 일', due: DateTime(2027, 1, 2));
    state.add('둘째 할 일', due: DateTime(2027, 1, 2));
    state.add('기한 없음');

    final plan = planTaskReminders(state, DateTime(2026, 12, 31, 9));
    expect(
      plan.keys,
      unorderedEquals([
        DateTime(2027, 1, 1, 8, 30),
        DateTime(2027, 1, 2, 8, 30),
      ]),
    );
    expect(plan.values, everyElement(unorderedEquals(['첫 할 일', '둘째 할 일'])));
  });

  test('완료·일정 변경·알림 끄기를 예약에 반영한다', () {
    final state = AppState();
    addTearDown(state.dispose);
    final now = DateTime(2026, 12, 6);
    final completed = state.add('완료', due: DateTime(2026, 12, 7));
    final task = state.add('할 일', due: DateTime(2026, 12, 7));
    state.setDone(completed, true);
    state.update(task, due: DateTime(2026, 12, 8));
    state.setNotifyTime(const TimeOfDay(hour: 10, minute: 5));
    expect(planTaskReminders(state, now), {
      DateTime(2026, 12, 8, 10, 5): ['할 일'],
    });

    state.setNotify(false);
    expect(planTaskReminders(state, now), isEmpty);
  });
}
