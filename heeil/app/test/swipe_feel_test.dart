import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:keepy/util/dates.dart';
import 'package:keepy/util/swipe_feel.dart';
import 'package:keepy/widgets/task_tile.dart';

import 'companion_widget_test.dart' show launch, advance;

/// 옵시디언 '모바일 좌우 스와이프 느낌' 템플릿을 옮긴 값이 원본과 같은지.
/// 숫자는 템플릿 문서에 적힌 공식·측정값을 그대로 쓴다.
void main() {
  test('투사: 놓은 속도로 미끄러질 거리', () {
    // v × d / (1 − d). 0.13px/ms 를 감속률 0.999 로 던지면 약 130px
    expect(SwipeFeel.mine.project(0.13), closeTo(129.87, 0.01));
    expect(SwipeFeel.ios.project(0.3), closeTo(149.7, 0.1));
    // px/s 로 받는 쪽도 같은 값
    expect(
      SwipeFeel.mine.projectFromSeconds(130),
      closeTo(SwipeFeel.mine.project(0.13), 0.001),
    );
    expect(SwipeFeel.mine.project(0), 0);
  });

  test('고무줄: 끝을 넘으면 조금만 따라온다', () {
    // 문서의 측정: 390px 화면에서 200px 당기면 iOS 계수(0.55)로 약 86px
    expect(SwipeFeel.ios.rubberband(200, 390), closeTo(85.8, 0.1));
    // 확정 프리셋(0.2)은 끝에서 거의 따라오지 않는다
    expect(SwipeFeel.mine.rubberband(200, 390), lessThan(40));
    // 반대 방향도 대칭
    expect(
      SwipeFeel.mine.rubberband(-200, 390),
      -SwipeFeel.mine.rubberband(200, 390),
    );
    // 역함수 왕복 (움직이는 중 다시 잡을 때 쓰는 길)
    final shown = SwipeFeel.mine.rubberband(137, 390);
    expect(SwipeFeel.mine.unrubberband(shown, 390), closeTo(137, 0.01));
  });

  test('스프링: 템플릿의 k·c 와 같은 계수', () {
    final s = SwipeFeel.mine.spring;
    final k = math.pow(2 * math.pi / 0.21, 2).toDouble();
    expect(s.stiffness, closeTo(k, 0.01));
    // c = 4π·ζ/response (= ζ × 임계감쇠 2√k)
    expect(s.damping, closeTo(4 * math.pi * 0.65 / 0.21, 0.01));
  });

  test('칸 고르기: 투사 → 가장 가까운 칸, 플릭 보정, 한 번에 한 칸', () {
    final snaps = [0.0, -390.0, -780.0];
    int pick(double position, double velocity, int from) =>
        SwipeFeel.mine.targetIndex(
          snaps: snaps,
          position: position,
          velocity: velocity,
          startIndex: from,
        );

    // 천천히 조금 끌다 멈춰서 놓으면 제자리
    expect(pick(-40, 0, 0), 0);
    // 같은 거리라도 빠르게 튕기면 다음 칸 (플릭 임계 0.13px/ms = 130px/s)
    expect(pick(-40, -300, 0), 1);
    // 많이 끌면 속도가 없어도 다음 칸
    expect(pick(-250, 0, 0), 1);
    // 아무리 빨라도 한 번에 한 칸까지만
    expect(pick(-40, -4000, 0), 1);
    // 반대 방향
    expect(pick(-350, 300, 1), 0);
    // 칸 밖으로는 나가지 않는다
    expect(pick(0, 900, 0), 0);
  });

  testWidgets('천천히 조금 끌고 놓으면 제자리', (tester) async {
    final state = await launch(tester);
    final task = state.tasks.firstWhere((t) => t.title == '장보기');
    final tile = find.byWidgetPredicate(
      (w) => w is TaskTile && w.task.id == task.id,
    );
    // 첫 단계 경계(24px)에 못 미치는 거리
    await tester.drag(tile, const Offset(-30, 0));
    await advance(tester);
    expect(task.due, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('제자리에서 톡 튕기면 짧게 끌어도 하루 넘어간다', (tester) async {
    final state = await launch(tester);
    final task = state.tasks.firstWhere((t) => t.title == '장보기');
    expect(task.due, isNull);
    final tile = find.byWidgetPredicate(
      (w) => w is TaskTile && w.task.id == task.id,
    );
    // 같은 거리라도 빠르게 튕기면 플릭 보정으로 한 칸.
    // tester.fling 은 잘게 쪼갠 이동 50개를 보내는데 속도 표본은 마지막 20개만
    // 남아 '튕김'으로 인정되지 않는다 — 그래서 시각을 직접 찍어 튕긴다.
    final gesture = await tester.startGesture(tester.getCenter(tile));
    for (var i = 1; i <= 4; i++) {
      await gesture.moveBy(
        const Offset(-8, 0),
        timeStamp: Duration(milliseconds: 10 * i),
      );
    }
    await gesture.up(timeStamp: const Duration(milliseconds: 40));
    await advance(tester);
    expect(task.due, isNotNull, reason: '플릭 보정이 한 칸 올려야 한다');
    expect(dayDiff(DateTime.now(), task.due!), 1);
    expect(tester.takeException(), isNull);
  });
}
