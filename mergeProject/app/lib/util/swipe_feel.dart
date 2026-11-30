import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// 좌우 스와이프 '속도 느낌' — 옵시디언 `참고 자료/코드 템플릿/스와이프 느낌`
/// (`swipe-feel.js`) 을 그대로 옮긴 것. 템플릿 설명대로 세 함수
/// [project] · [rubberband] · [spring] 만 옮기면 같은 느낌이 난다.
///
/// 느낌을 만드는 것은 다섯 가지다.
/// 1. 속도 추적 — Flutter 의 드래그 인식기가 이미 해 준다 (`primaryVelocity`)
/// 2. 투사 — 놓은 속도로 계속 미끄러졌다면 멈출 위치를 구해 가장 가까운 칸으로
/// 3. 플릭 보정 — 빠르게 튕기면 거리가 짧아도 한 칸
/// 4. 고무줄 — 끝을 넘으면 조금만 따라옴
/// 5. 스프링 — 놓는 순간의 속도를 이어받아 목표로
///
/// 속도 단위에 주의: 템플릿은 px/ms, Flutter 는 px/s 다. 경계에서만 1000 을 곱한다.
@immutable
class SwipeFeel {
  const SwipeFeel({
    required this.decelerationRate,
    required this.response,
    required this.dampingRatio,
    required this.flickVelocity,
    required this.rubberBand,
    this.maxSkip = 1,
  });

  /// 1ms 마다 남는 속도 비율 (0.998 = iOS 기본, 0.99 = iOS fast)
  final double decelerationRate;

  /// 스프링이 한 번 흔들리는 주기(초)
  final double response;

  /// 1 이면 튀지 않고, 작을수록 살짝 지나쳤다 돌아온다
  final double dampingRatio;

  /// 이보다 빠르면 거리가 짧아도 한 칸 (px/ms)
  final double flickVelocity;

  /// 끝을 넘어 당겼을 때 따라오는 정도 (iOS 0.55)
  final double rubberBand;

  /// 한 번에 넘어갈 수 있는 칸 수
  final int maxSkip;

  /// 사용자가 데모에서 직접 맞춘 기본값 (2026-11-26 확정).
  /// 조금만 던져도 멀리 간 것으로 보고, 가볍게 튕겨도 넘어가며, 빨리 도착해서
  /// 살짝 지나쳤다 돌아오고, 끝에서는 거의 따라오지 않는다.
  static const mine = SwipeFeel(
    decelerationRate: 0.999,
    response: 0.21,
    dampingRatio: 0.65,
    flickVelocity: 0.13,
    rubberBand: 0.2,
  );

  static const ios = SwipeFeel(
    decelerationRate: 0.998,
    response: 0.45,
    dampingRatio: 1,
    flickVelocity: 0.3,
    rubberBand: 0.55,
  );

  /// 놓은 속도(px/ms)로 미끄러질 거리(px). WWDC18 'Designing Fluid Interfaces'
  double project(double velocityPxPerMs) =>
      velocityPxPerMs * decelerationRate / (1 - decelerationRate);

  /// Flutter 쪽 속도(px/s)를 그대로 받는 편의 함수
  double projectFromSeconds(double velocityPxPerSec) =>
      project(velocityPxPerSec / 1000);

  /// 끝을 넘은 거리 [overshoot] 를 저항이 걸린 거리로. [dim] 은 화면(트랙) 폭
  double rubberband(double overshoot, double dim) {
    final s = overshoot.sign;
    final o = overshoot.abs();
    return s * (o * dim * rubberBand) / (dim + rubberBand * o);
  }

  /// [rubberband] 의 역함수 — 움직이는 중에 다시 잡을 때 손 위치를 되찾는 데 쓴다
  double unrubberband(double shown, double dim) {
    final s = shown.sign;
    final v = shown.abs().clamp(0.0, dim - 0.001);
    return s * (v * dim) / (rubberBand * (dim - v));
  }

  /// 질량 1 스프링. 템플릿의 `stepSpring` 과 같은 계수다
  /// (k = (2π/response)², c = 4π·ζ/response → ζ = c / 2√k).
  SpringDescription get spring => SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: math.pow(2 * math.pi / response, 2).toDouble(),
    ratio: dampingRatio,
  );

  /// 놓았을 때 갈 칸. [snaps] 는 이동 가능한 위치, [position] 은 지금 위치,
  /// [velocity] 는 px/s (오른쪽이 양수), [startIndex] 는 잡기 시작한 칸.
  int targetIndex({
    required List<double> snaps,
    required double position,
    required double velocity,
    required int startIndex,
  }) {
    if (snaps.isEmpty) return 0;
    final projected = position + projectFromSeconds(velocity);
    var to = 0;
    for (var i = 1; i < snaps.length; i++) {
      if ((snaps[i] - projected).abs() < (snaps[to] - projected).abs()) to = i;
    }
    to = to.clamp(startIndex - maxSkip, startIndex + maxSkip);
    // 플릭 보정: 빠르게 튕겼는데 제자리면 튕긴 방향으로 한 칸
    if (velocity.abs() > flickVelocity * 1000 && to == startIndex) {
      final order = (snaps.last - snaps.first).sign;
      to = startIndex + (velocity.sign == order ? 1 : -1);
    }
    return to.clamp(0, snaps.length - 1);
  }
}

/// [PageView] 에 같은 느낌을 주는 물리. 탭 전환·주 달력이 쓴다.
///
/// `PageScrollPhysics` 는 반 칸을 넘었는지로 다음 장을 정하는데, 그 자리를
/// **투사한 위치**로 바꾼다. 화면 폭만큼 세는 것이라 viewportFraction 1 기준이다.
class SwipeFeelPageScrollPhysics extends PageScrollPhysics {
  const SwipeFeelPageScrollPhysics({super.parent, this.feel = SwipeFeel.mine});

  final SwipeFeel feel;

  @override
  SwipeFeelPageScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      SwipeFeelPageScrollPhysics(parent: buildParent(ancestor), feel: feel);

  @override
  SpringDescription get spring => feel.spring;

  @override
  double get minFlingVelocity => feel.flickVelocity * 1000;

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    final page = position.viewportDimension > 0
        ? position.pixels / position.viewportDimension
        : 0.0;
    // 끝을 벗어나 있으면 부모(고무줄 복귀)에게 맡긴다
    if ((velocity <= 0 && position.pixels <= position.minScrollExtent) ||
        (velocity >= 0 && position.pixels >= position.maxScrollExtent)) {
      return super.createBallisticSimulation(position, velocity);
    }
    final from = page.round();
    final projected = position.pixels + feel.projectFromSeconds(velocity);
    var to = (projected / position.viewportDimension).round();
    to = to.clamp(from - feel.maxSkip, from + feel.maxSkip);
    if (velocity.abs() > minFlingVelocity && to == from) {
      to = from + (velocity > 0 ? 1 : -1);
    }
    final target = (to * position.viewportDimension).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if ((target - position.pixels).abs() < toleranceFor(position).distance) {
      return null;
    }
    return ScrollSpringSimulation(
      spring,
      position.pixels,
      target,
      velocity,
      tolerance: toleranceFor(position),
    );
  }
}
