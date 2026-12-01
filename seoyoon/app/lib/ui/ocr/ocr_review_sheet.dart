import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/dates.dart';
import '../../core/theme.dart';
import '../../models/task.dart';
import '../../services/ocr_service.dart';
import '../widgets/basics.dart';
import '../widgets/mini_calendar.dart';

/// 검토 화면에서 고른 후보 하나 — 고친 제목과 기한(없으면 null).
class OcrPick {
  const OcrPick(this.title, this.due);
  final String title;
  final DateTime? due;
}

/// 카메라 인식 결과 검토 (UI 설계서 08 / FR-14).
///
/// 줄마다 하나의 후보. 글자를 직접 고치고, 후보마다 기한을 정할 수 있고(MP4 v0.8.1),
/// 체크한 것만 '선택한 N개 추가'로 한 번에 등록한다.
/// [elapsed] 가 있으면 제목 위에 'N줄 · 0.00초' 로 인식 시간을 보여 준다 (MP4).
/// [initialDue]: 모든 후보의 처음 기한 (날짜 화면에서 열면 그 날짜). [today]: 테스트용 기준일.
Future<List<OcrPick>?> showOcrReview(
  BuildContext context,
  List<String> candidates, {
  Duration? elapsed,
  DateTime? initialDue,
  DateTime? today,
}) {
  return showModalBottomSheet<List<OcrPick>>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0x66000000),
    builder: (_) => _OcrReview(
      candidates: candidates,
      elapsed: elapsed,
      initialDue: initialDue == null ? null : dateOnly(initialDue),
      today: dateOnly(today ?? DateTime.now()),
    ),
  );
}

class _OcrReview extends StatefulWidget {
  const _OcrReview({required this.candidates, required this.today, this.elapsed, this.initialDue});
  final List<String> candidates;
  final Duration? elapsed;
  final DateTime? initialDue;
  final DateTime today;

  @override
  State<_OcrReview> createState() => _OcrReviewState();
}

class _OcrReviewState extends State<_OcrReview> {
  late final List<TextEditingController> _controllers =
      widget.candidates.map((c) => TextEditingController(text: c)).toList();
  late final List<bool> _checked = List<bool>.filled(widget.candidates.length, true);
  late final List<DateTime?> _dues = List<DateTime?>.filled(widget.candidates.length, widget.initialDue);

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  List<OcrPick> get _selected => <OcrPick>[
        for (var i = 0; i < _controllers.length; i++)
          if (_checked[i] && TitleRule.isValid(_controllers[i].text)) OcrPick(_controllers[i].text, _dues[i]),
      ];

  /// 후보 하나의 기한 고르기 — 할 일 수정과 같은 빠른 칩 + 한 달 달력.
  Future<void> _pickDue(int i) async {
    HapticFeedback.selectionClick();
    FocusScope.of(context).unfocus();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0x33000000),
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: KeepyColors.background,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 10),
                child: Text('기한', style: KeepyText.title),
              ),
              QuickDatePicker(
                today: widget.today,
                selected: _dues[i],
                onChanged: (d) {
                  setState(() => _dues[i] = d);
                  Navigator.pop(ctx);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final count = _selected.length;
    final media = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: media.size.height * 0.8),
        child: Container(
          decoration: BoxDecoration(
            color: KeepyColors.background,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 10, 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              widget.elapsed == null
                                  ? '온디바이스 인식'
                                  : '온디바이스 인식 · ${OcrScan(widget.candidates, elapsed: widget.elapsed).summary}',
                              key: const Key('ocr-meta'),
                              style: KeepyText.footnote,
                            ),
                            const SizedBox(height: 2),
                            Text('인식된 태스크', style: KeepyText.title),
                            const SizedBox(height: 4),
                            Text('등록할 항목을 선택하세요 · 글자를 눌러 고치고, 오른쪽에서 기한을 정해요', style: KeepyText.caption.copyWith(fontSize: 11.5)),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: Icon(CupertinoIcons.xmark_circle_fill, color: KeepyColors.tertiaryLabel, size: 26),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                    itemCount: _controllers.length,
                    itemBuilder: (context, i) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: AnimatedContainer(
                        duration: KeepyMotion.fast,
                        decoration: BoxDecoration(
                          color: _checked[i] ? KeepyColors.skyTint : KeepyColors.card,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: _checked[i] ? KeepyColors.blue.withValues(alpha: 0.3) : KeepyColors.separator,
                          ),
                        ),
                        child: Row(
                          children: <Widget>[
                            KeepyCheckbox(
                              checked: _checked[i],
                              size: 22,
                              onTap: () {
                                HapticFeedback.selectionClick();
                                setState(() => _checked[i] = !_checked[i]);
                              },
                            ),
                            Expanded(
                              child: TextField(
                                controller: _controllers[i],
                                onChanged: (_) => setState(() {}),
                                maxLength: TitleRule.maxLength,
                                style: KeepyText.body.copyWith(fontSize: 14),
                                decoration: const InputDecoration(
                                  border: InputBorder.none,
                                  counterText: '',
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            PressScale(
                              key: Key('ocr-due-$i'),
                              onTap: () => _pickDue(i),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                                margin: const EdgeInsets.only(right: 8),
                                decoration: BoxDecoration(
                                  color: _dues[i] == null ? KeepyColors.fill : KeepyColors.blue.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(9),
                                ),
                                child: Text(
                                  _dues[i] == null ? '기한' : relativeDayLabel(_dues[i]!, widget.today),
                                  style: KeepyText.caption.copyWith(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: _dues[i] == null ? KeepyColors.secondaryLabel : KeepyColors.blue,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
                  child: GradientButton(
                    label: count == 0 ? '추가할 항목을 선택하세요' : '선택한 $count개 추가',
                    onPressed: count == 0 ? null : () => Navigator.pop(context, _selected),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 8),
                  child: Text(
                    '원본 사진은 기기에도 서버에도 저장되지 않아요',
                    textAlign: TextAlign.center,
                    style: KeepyText.footnote,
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
