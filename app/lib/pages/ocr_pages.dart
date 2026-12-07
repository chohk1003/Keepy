import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../state/app_state.dart';
import '../theme.dart';
import '../util/dates.dart';
import '../widgets/fx.dart';
import '../widgets/square_check.dart';
import '../widgets/task_actions.dart';
import 'ocr/ocr_result.dart';
import 'ocr/recognize.dart';

/// 가져오기 → 인식 → 검토 흐름 (UI설계서 08·09)
///
/// 실제 구현은 플랫폼별로 갈린다 (`ocr/recognize.dart`의 조건부 export).
/// - 모바일: `image_picker` + ML Kit 한국어 인식, 끝나면 사진 찌꺼기 삭제 (NFR-05)
/// - 웹·데스크톱: ML Kit이 없으므로 샘플 5줄 폴백 ([OcrResult.sample])
Future<OcrResult> recognizeLines({OcrSource source = OcrSource.camera}) =>
    recognizeLinesImpl(source: source);

void openCapture(BuildContext context) {
  FocusScope.of(context).unfocus();
  Navigator.of(context).push(
    PageRouteBuilder<void>(
      transitionDuration: Motion.expansion,
      reverseTransitionDuration: Motion.navigation,
      pageBuilder: (_, _, _) => const ImportPage(),
      transitionsBuilder: (_, a, _, child) => FadeTransition(
        opacity: a,
        child: ScaleTransition(
          scale: Tween<double>(
            begin: 1.06,
            end: 1,
          ).animate(CurvedAnimation(parent: a, curve: Motion.out)),
          child: child,
        ),
      ),
    ),
  );
}

/// 종이 메모 가져오기 (MP4)
///
/// 촬영은 **시스템 카메라 앱**이 뜬다. 그래서 이 화면은 뷰파인더가 아니라
/// 무엇을 할지 고르는 자리다 — 가이드 프레임을 전체화면으로 그리면
/// 실제로 걸리는 화면과 달라 오해를 준다.
class ImportPage extends StatefulWidget {
  const ImportPage({super.key});

  @override
  State<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends State<ImportPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _scan = AnimationController(
    vsync: this,
    duration: Motion.ambient,
  )..repeat(reverse: true);

  /// 연타로 picker가 두 번 열리는 것을 막는다
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // 안드로이드가 카메라를 띄운 사이 앱을 정리했을 수 있다. 돌아오면 되찾는다.
    WidgetsBinding.instance.addPostFrameCallback((_) => _run(OcrSource.restore));
  }

  @override
  void dispose() {
    _scan.dispose();
    super.dispose();
  }

  Future<void> _selectPhoto() async {
    if (_busy) return;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final allowed = await showCupertinoDialog<bool>(
        context: context,
        builder: (ctx) => CupertinoAlertDialog(
          title: const Text('사진 선택을 열까요?'),
          content: const Text('직접 고른 사진 한 장을 가져와 글자를 인식해요.'),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('허용 안 함'),
            ),
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('사진 선택 열기'),
            ),
          ],
        ),
      );
      if (!mounted || allowed == null) return;
      if (!allowed) {
        await _notice('사진 접근을 허용하지 않았어요.\n사진 선택을 다시 눌러 시도할 수 있어요.');
        return;
      }
    }
    await _run(OcrSource.gallery);
  }

  Future<void> _run(OcrSource source) async {
    if (_busy) return;
    if (source != OcrSource.restore) HapticFeedback.heavyImpact();
    setState(() => _busy = true);
    final r = await recognizeLines(source: source);
    if (!mounted) return;
    setState(() => _busy = false);

    // 취소·되찾을 것 없음 — 안내 없이 이 화면에 머문다
    if (r.cancelled) return;

    // 권한 거부·타임아웃·인식 0줄 안내 (NFR-07, NFR-02)
    if (r.message != null || !r.hasLines) {
      await _notice(r.message ?? '인식된 글자 없음\n글자가 프레임에 차도록 다시 촬영');
      return;
    }

    HapticFeedback.mediumImpact();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      CupertinoPageRoute<void>(
        builder: (_) =>
            ReviewPage(lines: r.lines, elapsed: r.elapsed, sample: r.sample),
      ),
    );
  }

  /// 인식 실패 안내. 화면 구조는 그대로 두고 팝업만 띄운다.
  Future<void> _notice(String text) async {
    HapticFeedback.heavyImpact();
    await showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        content: Text(text, style: T.subhead),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('확인'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Center(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(44, 90, 44, 190),
              child: AspectRatio(
                aspectRatio: 3 / 4,
                child: LayoutBuilder(
                  builder: (context, box) => AnimatedBuilder(
                    animation: _scan,
                    builder: (context, _) => CustomPaint(
                      painter: _FramePainter(
                        Curves.easeInOut.transform(_scan.value),
                        _busy,
                      ),
                      child: SizedBox(
                        width: box.maxWidth,
                        height: box.maxHeight,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: pad.top + 8,
            left: 8,
            child: CupertinoButton(
              onPressed: () => Navigator.pop(context),
              child: const Icon(CupertinoIcons.xmark, color: Colors.white),
            ),
          ),
          Positioned(
            top: pad.top + 20,
            left: 0,
            right: 0,
            child: Center(
              child: AnimatedSwitcher(
                duration: Motion.feedback,
                child: Container(
                  key: ValueKey(_busy),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    _busy ? '인식 중' : '종이 메모를 가져와요',
                    style: T.subhead.copyWith(color: Colors.white),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 20,
            right: 20,
            bottom: pad.bottom + 36,
            child: Row(
              children: [
                Expanded(
                  child: _Action(
                    key: const Key('ocr-camera'),
                    icon: CupertinoIcons.camera_fill,
                    label: '촬영',
                    primary: true,
                    busy: _busy,
                    onTap: () => _run(OcrSource.camera),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _Action(
                    key: const Key('ocr-gallery'),
                    icon: CupertinoIcons.photo_fill,
                    label: '사진 선택',
                    primary: false,
                    busy: _busy,
                    onTap: _selectPhoto,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({
    super.key,
    required this.icon,
    required this.label,
    required this.primary,
    required this.busy,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool primary;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: busy ? null : onTap,
      child: AnimatedContainer(
        duration: Motion.feedback,
        height: 56,
        decoration: BoxDecoration(
          gradient: primary && !busy ? K.brand : null,
          color: primary && !busy
              ? null
              : Colors.white.withValues(alpha: busy ? 0.08 : 0.16),
          borderRadius: BorderRadius.circular(18),
        ),
        alignment: Alignment.center,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: primary && !busy ? K.onBrand : Colors.white),
            const SizedBox(width: 8),
            Text(label, style: T.headline.copyWith(color: primary && !busy ? K.onBrand : Colors.white)),
          ],
        ),
      ),
    );
  }
}

class _FramePainter extends CustomPainter {
  _FramePainter(this.t, this.busy);

  final double t;
  final bool busy;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    const len = 34.0;
    final corner = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..shader = K.brand.createShader(r);
    void l(Offset a, Offset b) => canvas.drawLine(a, b, corner);
    // 네 모서리 브래킷
    l(r.topLeft, r.topLeft + const Offset(len, 0));
    l(r.topLeft, r.topLeft + const Offset(0, len));
    l(r.topRight, r.topRight + const Offset(-len, 0));
    l(r.topRight, r.topRight + const Offset(0, len));
    l(r.bottomLeft, r.bottomLeft + const Offset(len, 0));
    l(r.bottomLeft, r.bottomLeft + const Offset(0, -len));
    l(r.bottomRight, r.bottomRight + const Offset(-len, 0));
    l(r.bottomRight, r.bottomRight + const Offset(0, -len));

    // 스캔 라인
    final y = r.top + 12 + (r.height - 24) * t;
    final glow = Rect.fromLTWH(r.left + 10, y - 26, r.width - 20, 52);
    canvas.drawRect(
      glow,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            K.indigo.withValues(alpha: 0),
            K.indigo.withValues(alpha: busy ? 0.5 : 0.28),
            K.indigo.withValues(alpha: 0),
          ],
        ).createShader(glow),
    );
    canvas.drawLine(
      Offset(r.left + 10, y),
      Offset(r.right - 10, y),
      Paint()
        ..strokeWidth = 2
        ..shader = K.brand.createShader(
          Rect.fromLTWH(r.left, y - 1, r.width, 2),
        ),
    );
  }

  @override
  bool shouldRepaint(_FramePainter old) => old.t != t || old.busy != busy;
}

/// 인식 결과 검토 (FR-14): 줄 단위 후보 수정·선택·기한 지정 → 일괄 추가
class ReviewPage extends StatefulWidget {
  const ReviewPage({
    super.key,
    required this.lines,
    this.elapsed = Duration.zero,
    this.sample = false,
  });

  final List<String> lines;

  /// 실측 인식 시간 (NFR-02) — 제출 시 README에 적을 값
  final Duration elapsed;

  /// 웹·데스크톱 샘플 폴백인지. true일 때만 '샘플' 배지를 붙인다.
  final bool sample;

  @override
  State<ReviewPage> createState() => _ReviewPageState();
}

class _ReviewPageState extends State<ReviewPage> {
  late final List<TextEditingController> _ctrls = [
    for (final l in widget.lines) TextEditingController(text: l),
  ];
  late final List<bool> _checked = List.filled(widget.lines.length, true);

  /// 후보마다 따로 고르는 기한 (null = 기한 없음)
  late final List<DateTime?> _dues = List.filled(widget.lines.length, null);

  @override
  void dispose() {
    for (final c in _ctrls) {
      c.dispose();
    }
    super.dispose();
  }

  /// 소요 시간 표시용 — '0.84초'
  String get _elapsedText =>
      '${(widget.elapsed.inMilliseconds / 1000).toStringAsFixed(2)}초';

  /// 체크했고 제목이 남아 있는 후보
  int get _count {
    var n = 0;
    for (var i = 0; i < _ctrls.length; i++) {
      if (_checked[i] && _ctrls[i].text.trim().isNotEmpty) n++;
    }
    return n;
  }

  /// 체크했지만 제목을 다 지운 후보 — 저장하면 조용히 빠지므로 알려 준다
  int get _blank {
    var n = 0;
    for (var i = 0; i < _ctrls.length; i++) {
      if (_checked[i] && _ctrls[i].text.trim().isEmpty) n++;
    }
    return n;
  }

  Future<void> _pickDue(int i) async {
    final picked = await showDueSheet(context, _dues[i]);
    if (!mounted || picked == null) return;
    setState(() => _dues[i] = picked.value);
  }

  void _add() {
    final s = AppScope.read(context);
    final skipped = _blank;
    final n = s.addEach([
      for (var i = 0; i < _ctrls.length; i++)
        if (_checked[i]) (title: _ctrls[i].text, due: _dues[i]),
    ]);
    HapticFeedback.mediumImpact();
    final nav = Navigator.of(context);
    final host = nav.context;
    nav.pop();
    showToast(
      host,
      skipped > 0 ? '$n개 추가 · $skipped개는 제목이 없어 건너뜀' : '$n개 추가',
      icon: CupertinoIcons.doc_text_viewfinder,
    );
  }

  @override
  Widget build(BuildContext context) {
    final all = _checked.every((c) => c);
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      body: Stack(
        children: [
          CustomScrollView(
            slivers: [
              CupertinoSliverNavigationBar(
                largeTitle: GradientText('인식 결과', style: T.largeTitle),
                backgroundColor: K.bg.withValues(alpha: 0.82),
                border: null,
                transitionBetweenRoutes: false,
                trailing: CupertinoButton(
                  padding: EdgeInsets.zero,
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    setState(
                      () => _checked.fillRange(0, _checked.length, !all),
                    );
                  },
                  child: Text(
                    all ? '전체 해제' : '전체 선택',
                    style: T.body.copyWith(color: K.blue),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Row(
                    children: [
                      // 실제 인식 결과에는 배지를 붙이지 않는다 (웹·데스크톱 폴백만)
                      if (widget.sample) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: K.orange.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '샘플',
                            style: T.caption.copyWith(color: K.orange),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Text('${widget.lines.length}줄', style: T.footnote),
                      // 실측 소요 시간 (NFR-02)
                      if (widget.elapsed > Duration.zero)
                        Text(' · $_elapsedText', style: T.footnote),
                    ],
                  ),
                ),
              ),
              SliverList.builder(
                itemCount: _ctrls.length,
                itemBuilder: (context, i) => TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0, end: 1),
                  duration: Duration(
                    milliseconds: Motion.expansion.inMilliseconds + i * 50,
                  ),
                  curve: Motion.spring,
                  builder: (context, v, child) => Opacity(
                    opacity: v.clamp(0.0, 1.0),
                    child: Transform.translate(
                      offset: Offset(0, 24 * (1 - v)),
                      child: child,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 5,
                    ),
                    child: AnimatedContainer(
                      duration: Motion.feedback,
                      decoration: BoxDecoration(
                        color: K.card,
                        borderRadius: BorderRadius.circular(18),
                        boxShadow: _checked[i] ? K.cardShadow(0.4) : const [],
                      ),
                      padding: const EdgeInsets.only(right: 8),
                      child: Row(
                        children: [
                          SquareCheck(
                            value: _checked[i],
                            onTap: () =>
                                setState(() => _checked[i] = !_checked[i]),
                          ),
                          Expanded(
                            child: TextField(
                              controller: _ctrls[i],
                              onChanged: (_) => setState(() {}),
                              style: T.headline.copyWith(
                                color: _checked[i] ? K.label : K.label3,
                              ),
                              inputFormatters: [
                                LengthLimitingTextInputFormatter(100),
                              ],
                              decoration: const InputDecoration(
                                border: InputBorder.none,
                              ),
                            ),
                          ),
                          _DueChip(
                            key: Key('ocr-due-$i'),
                            due: _dues[i],
                            onTap: () => _pickDue(i),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              SliverToBoxAdapter(child: SizedBox(height: bottom + 100)),
            ],
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: bottom + 16,
            child: Pressable(
              onTap: _count > 0 ? _add : null,
              child: AnimatedContainer(
                duration: Motion.feedback,
                height: 56,
                decoration: BoxDecoration(
                  gradient: _count > 0 ? K.brand : null,
                  color: _count > 0 ? null : K.gray5,
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: _count > 0
                      ? K.glow(K.indigo, a: 0.4, blur: 20)
                      : const [],
                ),
                alignment: Alignment.center,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    RollingText(
                      '$_count',
                      style: T.headline.copyWith(
                        color: _count > 0 ? K.onBrand : K.label2,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '개 추가',
                      style: T.headline.copyWith(color: _count > 0 ? K.onBrand : K.label2),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 후보 한 줄의 기한 버튼
class _DueChip extends StatelessWidget {
  const _DueChip({super.key, required this.due, required this.onTap});

  final DateTime? due;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final set = due != null;
    return Pressable(
      onTap: onTap,
      scale: 0.9,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: set ? K.blue.withValues(alpha: 0.14) : K.fill2,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          set ? dueLabel(due!) : '기한',
          style: T.caption.copyWith(
            color: set ? K.blue : K.label3,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

/// 기한 고르기 시트 — 빠른 칩 + 한 달 달력 (편집 시트와 같은 규칙)
///
/// 고르지 않고 닫으면 null, 고르면 `(value: 날짜 또는 null)`.
Future<({DateTime? value})?> showDueSheet(
  BuildContext context,
  DateTime? current,
) {
  final today = dayOf(DateTime.now());
  return showCupertinoModalPopup<({DateTime? value})>(
    context: context,
    builder: (ctx) => Container(
      decoration: BoxDecoration(
        color: K.bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(ctx).bottom + 8),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            Text('기한', style: T.headline),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  for (final e in <(String, DateTime?)>[
                    ('오늘', today),
                    ('내일', addDays(today, 1)),
                    ('모레', addDays(today, 2)),
                    ('없음', null),
                  ])
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: Pressable(
                          onTap: () => Navigator.pop(ctx, (value: e.$2)),
                          child: Container(
                            height: 42,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: K.card,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: K.hairline,
                                width: 0.8,
                              ),
                            ),
                            child: Text(e.$1, style: T.subhead),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(
              height: 340,
              child: Material(
                type: MaterialType.transparency,
                child: CalendarDatePicker(
                  initialDate: current ?? today,
                  firstDate: DateTime(today.year - 1),
                  lastDate: DateTime(today.year + 10),
                  onDateChanged: (d) => Navigator.pop(ctx, (value: dayOf(d))),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
