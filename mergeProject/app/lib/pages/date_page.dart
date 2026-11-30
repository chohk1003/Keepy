import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../models/task.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../util/dates.dart';
import '../util/swipe_feel.dart';
import '../widgets/diff_sliver_list.dart';
import '../widgets/empty_state.dart';
import '../widgets/fx.dart';
import '../widgets/quick_input_bar.dart';
import '../widgets/task_actions.dart';
import '../widgets/week_calendar.dart';

/// 날짜 화면 (UI설계서 03, CST-01: 상단 1/4 캘린더 고정, 하단 3/4 목록)
/// - 캘린더에서 직접 고른 날은 비어 있어도 그 날짜로 바로 추가 가능
/// - 목록 끝에서 더 세게 끌면 날짜 제목이 손가락을 따라 다음·이전 날로 넘어가고,
///   임계값을 넘긴 채 놓으면 '할 일이 있는' 그날로 이동
/// - 오른쪽 아래 [오늘] 버튼으로 바로 복귀
class DatePage extends StatefulWidget {
  const DatePage({super.key});

  @override
  State<DatePage> createState() => _DatePageState();
}

class _DatePageState extends State<DatePage>
    with SingleTickerProviderStateMixin {
  /// 목록 끝을 넘어 끌린 거리가 이 값을 넘어야 이동
  /// (놓을 때는 투사한 거리로 본다 — [_commit])
  static const _threshold = 72.0;

  /// 좌우로 미는 곳들과 같은 느낌을 쓴다 (`util/swipe_feel.dart`)
  static const _feel = SwipeFeel.mine;

  bool _pointerDown = false;

  /// 지금 목록 끝을 넘어선 거리 (+면 아래쪽으로 넘김)
  double _over = 0;

  /// 손을 뗄 때의 세로 속도 (px/s)
  double _endVelocity = 0;

  /// 손가락 속도를 직접 잰다 (스크롤이 알려 주는 시점은 너무 늦다)
  VelocityTracker? _tracker;

  bool _armed = false;

  /// 제목 전환: 지금 보이는 날 → [_peekDay], 진행도 0~1
  DateTime? _titleDay;
  DateTime? _peekDay;
  int _peekDir = 1;
  double _peek = 0;

  /// 목록 전환 방향
  int _dir = 1;

  late final AnimationController _t = AnimationController(
    vsync: this,
    duration: Motion.navigation,
  );

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  /// 스프링으로 [target](0 또는 1)까지. [velocity] 는 초당 진행도
  TickerFuture _springTo(double target, double velocity) {
    _t.value = _peek;
    if (MediaQuery.disableAnimationsOf(context)) {
      _t.value = target;
      return TickerFuture.complete();
    }
    return _t.animateWith(
      SpringSimulation(_feel.spring, _peek, target, velocity),
    );
  }

  /// 제목을 [to]로 마저 넘긴다.
  void _finishTitle(DateTime to, int dir, {double velocity = 0}) {
    _peekDay = to;
    _peekDir = dir;
    _springTo(1, velocity).whenComplete(() {
      if (!mounted) return;
      setState(() {
        _titleDay = to;
        _peekDay = null;
        _peek = 0;
      });
    });
  }

  bool _onScroll(ScrollNotification n, AppState s) {
    if (n.depth != 0 || !_pointerDown || _t.isAnimating) return false;
    final m = n.metrics;
    var over = 0.0;
    if (m.pixels > m.maxScrollExtent) {
      over = m.pixels - m.maxScrollExtent;
    } else if (m.pixels < m.minScrollExtent) {
      over = m.pixels - m.minScrollExtent;
    }
    final dir = over > 0 ? 1 : -1;
    final target = over == 0 ? null : s.neighborTaskDay(s.selectedDay, dir);
    final armed = target != null && over.abs() >= _threshold;
    if (armed != _armed) {
      armed ? HapticFeedback.mediumImpact() : HapticFeedback.selectionClick();
    }
    setState(() {
      _over = over;
      _armed = armed;
      _peekDay = target;
      _peekDir = dir;
      // 손가락을 따라 제목이 넘어감 (놓기 전에는 85%까지만)
      _peek = target == null
          ? 0
          : (over.abs() / _threshold).clamp(0.0, 1.0) * 0.85;
    });
    return false;
  }

  /// 손을 뗄 때. 속도는 [_tracker] 가 직접 잰 값이다 —
  /// 스크롤의 `ScrollEndNotification` 은 되튐이 끝난 뒤에야 와서 쓸 수 없다.
  void _onRelease(AppState s, double velocity) {
    if (!_pointerDown) return;
    _pointerDown = false;
    _endVelocity = velocity;
    _commit(s);
  }

  /// 놓았을 때 — 끌린 거리가 아니라 **투사한 거리**로 넘길지 정한다.
  /// 톡 튕기면 72px 을 못 넘겨도 넘어가고, 끌다 멈춰서 놓으면 제자리다.
  void _commit(AppState s) {
    final target = _peekDay;
    // 넘기려는 방향으로 미는 속도를 양수로 (아래로 넘김 = 손가락은 위로)
    final push = _over > 0 ? -_endVelocity : _endVelocity;
    final projected = _over.abs() + _feel.projectFromSeconds(math.max(0, push));
    final go = target != null && projected >= _threshold;
    if (go) {
      HapticFeedback.lightImpact();
      _dir = _peekDir;
      _finishTitle(target, _peekDir, velocity: push.abs() / _threshold);
      s.selectDay(target);
    } else if (_peek > 0) {
      _springTo(0, 0).whenComplete(() {
        if (!mounted) return;
        setState(() {
          _peekDay = null;
          _peek = 0;
        });
      });
    }
    _armed = false;
    _over = 0;
    _endVelocity = 0;
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final day = s.selectedDay;
    final today = dayOf(DateTime.now());

    // 캘린더 탭·오늘 버튼 등으로 날짜가 바뀐 경우에도 같은 전환 재생
    final shown = _titleDay ??= day;
    if (!sameDay(shown, day) && !_t.isAnimating && _peekDay == null) {
      _dir = day.isAfter(shown) ? 1 : -1;
      final dir = _dir;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _finishTitle(day, dir);
      });
    }

    final list = s.onDay(day);
    final pending = list.where((t) => !t.done).toList();
    final done = list.where((t) => t.done).toList();
    final mq = MediaQuery.of(context);
    final bottom = mq.padding.bottom;
    const zoneTop = EdgeFade.zone - 8.0;

    return Stack(
      children: [
        Column(
          children: [
            // 행 하나당 24px씩 늘리고 키보드가 열려도 선택한 크기를 유지한다.
            AnimatedContainer(
              key: const Key('calendar-area'),
              duration: mq.disableAnimations ? Duration.zero : Motion.expansion,
              curve: Curves.easeOutCubic,
              height:
                  (mq.padding.top +
                          136 +
                          24.0 *
                              (s.monthView
                                  ? monthRows(s.monthAnchor)
                                  : s.calendarRows))
                      .clamp(0.0, mq.size.height * 0.56),
              child: const WeekCalendar(),
            ),
            SizedBox(
              height: 52,
              child: ClipRect(
                child: AnimatedBuilder(
                  animation: _t,
                  builder: (context, _) => _DayTitle(
                    day: shown,
                    peekDay: _peekDay,
                    dir: _peekDir,
                    progress: _t.isAnimating ? _t.value : _peek,
                    armed: _armed,
                  ),
                ),
              ),
            ),
            Expanded(
              // 목록은 입력 바 위에서 끝남 (입력 바 아래로 비치지 않게)
              child: Padding(
                padding: EdgeInsets.only(bottom: bottom + QuickInputBar.height),
                child: Listener(
                  onPointerDown: (e) {
                    _pointerDown = true;
                    _tracker = VelocityTracker.withKind(e.kind);
                  },
                  onPointerMove: (e) =>
                      _tracker?.addPosition(e.timeStamp, e.position),
                  onPointerUp: (_) => _onRelease(
                    s,
                    _tracker?.getVelocity().pixelsPerSecond.dy ?? 0,
                  ),
                  onPointerCancel: (_) => _onRelease(s, 0),
                  onPointerPanZoomStart: (_) => _pointerDown = true,
                  onPointerPanZoomEnd: (_) => _onRelease(s, 0),
                  child: NotificationListener<ScrollNotification>(
                    onNotification: (n) => _onScroll(n, s),
                    child: ClipRect(
                      child: AnimatedSwitcher(
                        duration: Motion.navigation,
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        transitionBuilder: (c, a) {
                          final incoming = c.key == ValueKey(day);
                          return FadeTransition(
                            opacity: a,
                            child: SlideTransition(
                              position: Tween<Offset>(
                                begin: Offset(
                                  0,
                                  (incoming ? 0.3 : -0.3) * _dir,
                                ),
                                end: Offset.zero,
                              ).animate(a),
                              child: c,
                            ),
                          );
                        },
                        child: CustomScrollView(
                          key: ValueKey(day),
                          slivers: [
                            SliverToBoxAdapter(
                              child: SectionHeader('할 일', pending.length),
                            ),
                            DiffSliverList<Task>(
                              items: AppState.sortByDate(pending),
                              idOf: (t) => t.id,
                              itemBuilder: buildTaskTile,
                            ),
                            SliverToBoxAdapter(
                              child: SectionHeader('완료', done.length),
                            ),
                            DiffSliverList<Task>(
                              items: AppState.sortByDate(done),
                              idOf: (t) => t.id,
                              itemBuilder: buildTaskTile,
                            ),
                            if (list.isEmpty)
                              SliverFillRemaining(
                                hasScrollBody: false,
                                child: Padding(
                                  padding: const EdgeInsets.only(
                                    bottom: zoneTop / 2,
                                  ),
                                  child: const Center(
                                    child: EmptyState(
                                      title: '이 날짜에 할 일이 없어요',
                                      message:
                                          '아래 입력창에 쓰면 이 날짜로 등록돼요\n'
                                          '목록을 위·아래로 끌면 일정이 있는 날로 이동해요',
                                    ),
                                  ),
                                ),
                              ),
                            const SliverToBoxAdapter(
                              child: SizedBox(height: EdgeFade.zone + 8),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        // 오늘로 바로 가기 (우측 하단, 입력 바 위)
        Positioned(
          right: 16,
          bottom: bottom + QuickInputBar.height + 12,
          child: AnimatedScale(
            scale: sameDay(day, today) ? 0 : 1,
            duration: Motion.feedback,
            curve: sameDay(day, today) ? Curves.easeIn : Curves.easeOutBack,
            child: Pressable(
              onTap: () => s.selectDay(today),
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 9, 14, 9),
                decoration: BoxDecoration(
                  gradient: K.brand,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: K.glow(K.indigo, a: 0.35, blur: 14),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      CupertinoIcons.arrow_uturn_left,
                      size: 15,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '오늘',
                      style: T.subhead.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: bottom,
          child: QuickInputBar(
            dueLabel: md(day),
            onSubmit: (title, tags) => s.add(title, due: day, tags: tags),
          ),
        ),
      ],
    );
  }
}

/// 날짜 제목 — 제스처 진행도에 맞춰 현재 날짜가 밀려나고 다음 날짜가 들어옴
class _DayTitle extends StatelessWidget {
  const _DayTitle({
    required this.day,
    required this.peekDay,
    required this.dir,
    required this.progress,
    required this.armed,
  });

  final DateTime day;
  final DateTime? peekDay;
  final int dir;
  final double progress;
  final bool armed;

  static const _travel = 34.0;

  @override
  Widget build(BuildContext context) {
    final p = peekDay == null ? 0.0 : progress;
    return Stack(
      children: [
        _line(day, -dir * p * _travel, 1 - p),
        if (peekDay != null)
          _line(peekDay!, dir * (1 - p) * _travel, p, highlight: armed),
      ],
    );
  }

  Widget _line(
    DateTime d,
    double dy,
    double opacity, {
    bool highlight = false,
  }) {
    final isToday = sameDay(d, DateTime.now());
    return Positioned.fill(
      child: Transform.translate(
        offset: Offset(0, dy),
        child: Opacity(
          opacity: opacity.clamp(0.0, 1.0),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: Row(
              children: [
                Flexible(
                  child: highlight
                      ? GradientText(longKo(d), style: T.title2)
                      : Text(
                          longKo(d),
                          style: T.title2,
                          overflow: TextOverflow.ellipsis,
                        ),
                ),
                if (isToday)
                  Container(
                    margin: const EdgeInsets.only(left: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      gradient: K.brand2,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '오늘',
                      style: T.caption.copyWith(color: Colors.white),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
