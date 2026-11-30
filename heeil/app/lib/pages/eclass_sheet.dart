import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/eclass/eclass_import.dart';
import '../services/eclass/ical.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../util/dates.dart';
import '../widgets/fx.dart';
import '../widgets/square_check.dart';
import '../widgets/task_actions.dart';

/// 한성 e-class 과제·퀴즈 마감을 할 일로 가져오기 (서윤님 v0.8.0 이식)
///
/// 학번·비밀번호를 쓰지 않는다. e-class 캘린더의 **'캘린더 내보내기'** 주소(.ics)를
/// 읽을 뿐이다. 그 주소에는 개인 토큰이 들어 있으므로 이 기기 설정에만 저장하고
/// 서버로 올리지 않는다 (`AppState.eclassUrl`).
Future<void> openEclassSheet(BuildContext context) => showCupertinoModalPopup<void>(
  context: context,
  builder: (_) => const Material(
    type: MaterialType.transparency,
    child: _EclassSheet(),
  ),
);

class _EclassSheet extends StatefulWidget {
  const _EclassSheet();

  @override
  State<_EclassSheet> createState() => _EclassSheetState();
}

class _EclassSheetState extends State<_EclassSheet> {
  late final TextEditingController _url = TextEditingController(
    text: AppScope.read(context).eclassUrl,
  );
  final _paste = TextEditingController();

  bool _busy = false;
  String? _error;
  List<EclassItem>? _items;
  late List<bool> _checked = const [];

  /// 붙여넣기 칸을 열었는지 (웹에서 학교 서버가 막을 때 쓰는 길)
  bool _pasteOpen = false;

  @override
  void dispose() {
    _url.dispose();
    _paste.dispose();
    super.dispose();
  }

  Future<void> _load({required bool fromPaste}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final s = AppScope.read(context);
    try {
      final text = fromPaste
          ? _paste.text
          : await fetchCalendarText(_url.text);
      if (!text.contains('BEGIN:VCALENDAR')) {
        throw const EclassImportException('캘린더 내용이 아니에요. .ics 전체를 붙여넣어 주세요.');
      }
      // 이미 들어와 있는 일정은 후보에서 뺀다 (지운 것도 되살리지 않는다)
      final have = {for (final t in s.rawTaskIds) t};
      final items = eclassCandidates(
        parseIcs(text),
        today: dayOf(s.now),
      ).where((e) => !have.contains(e.taskId)).toList();

      if (!mounted) return;
      if (!fromPaste) s.setEclassUrl(_url.text);
      setState(() {
        _items = items;
        _checked = List.filled(items.length, true);
        _busy = false;
      });
    } on EclassImportException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _busy = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = '가져오지 못했어요. 주소를 다시 확인해 주세요.';
        _busy = false;
      });
    }
  }

  void _add() {
    final s = AppScope.read(context);
    final items = _items ?? const <EclassItem>[];
    final n = s.addImported([
      for (var i = 0; i < items.length; i++)
        if (_checked[i])
          (id: items[i].taskId, title: items[i].title, due: items[i].due),
    ]);
    HapticFeedback.mediumImpact();
    final nav = Navigator.of(context);
    final host = nav.context;
    nav.pop();
    showToast(host, '$n개 가져옴', icon: CupertinoIcons.book_fill);
  }

  int get _count {
    var n = 0;
    for (final c in _checked) {
      if (c) n++;
    }
    return n;
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: Container(
        decoration: BoxDecoration(
          color: K.bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        height: MediaQuery.sizeOf(context).height * 0.78,
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              const SizedBox(height: 14),
              Text('e-class 마감 가져오기', style: T.headline),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(
                  'e-class 캘린더 → 캘린더 내보내기 에서 받은 주소를 붙여넣으세요.\n'
                  '학번·비밀번호는 쓰지 않고, 주소는 이 기기에만 저장해요.',
                  textAlign: TextAlign.center,
                  style: T.caption,
                ),
              ),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _Field(
                  controller: _url,
                  hint: 'https://eclass.hansung.ac.kr/calendar/export…',
                  onSubmit: () => _load(fromPaste: false),
                ),
              ),
              if (_pasteOpen) ...[
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: _Field(
                    controller: _paste,
                    hint: '.ics 내용 전체를 붙여넣기',
                    lines: 3,
                    onSubmit: () => _load(fromPaste: true),
                  ),
                ),
              ],
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Pressable(
                        onTap: _busy
                            ? null
                            : () => _load(fromPaste: _pasteOpen),
                        child: Container(
                          height: 46,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            gradient: _busy ? null : K.brand,
                            color: _busy ? K.fill2 : null,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            _busy ? '가져오는 중' : '가져오기',
                            style: T.subhead.copyWith(
                              color: _busy ? K.label2 : K.onBrand,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Pressable(
                      onTap: () => setState(() => _pasteOpen = !_pasteOpen),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 12,
                        ),
                        child: Text(
                          _pasteOpen ? '주소로' : '붙여넣기',
                          style: T.caption.copyWith(
                            color: K.blue,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                  child: Text(
                    _error!,
                    style: T.caption.copyWith(color: K.red),
                  ),
                ),
              Expanded(
                child: items == null
                    ? const SizedBox.shrink()
                    : items.isEmpty
                    ? Center(
                        child: Text('가져올 마감이 없어요', style: T.subhead),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: items.length,
                        itemBuilder: (context, i) => _Row(
                          item: items[i],
                          checked: _checked[i],
                          onTap: () =>
                              setState(() => _checked[i] = !_checked[i]),
                        ),
                      ),
              ),
              if (items != null && items.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                  child: Pressable(
                    onTap: _count > 0 ? _add : null,
                    child: Container(
                      height: 52,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        gradient: _count > 0 ? K.brand : null,
                        color: _count > 0 ? null : K.gray5,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(
                        '$_count개 가져오기',
                        style: T.headline.copyWith(color: _count > 0 ? K.onBrand : K.label2),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.hint,
    required this.onSubmit,
    this.lines = 1,
  });

  final TextEditingController controller;
  final String hint;
  final VoidCallback onSubmit;
  final int lines;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: K.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: K.hairline, width: 0.8),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: TextField(
        controller: controller,
        maxLines: lines,
        minLines: lines,
        style: T.footnote,
        autocorrect: false,
        onSubmitted: (_) => onSubmit(),
        decoration: InputDecoration(
          border: InputBorder.none,
          hintText: hint,
          hintStyle: T.footnote.copyWith(color: K.label3),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.item,
    required this.checked,
    required this.onTap,
  });

  final EclassItem item;
  final bool checked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        color: K.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: K.hairline, width: 0.8),
      ),
      padding: const EdgeInsets.only(right: 12),
      child: Row(
        children: [
          SquareCheck(value: checked, onTap: onTap),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                item.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: T.subhead.copyWith(
                  color: checked ? K.label : K.label3,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(mdw(item.due), style: T.caption),
        ],
      ),
    );
  }
}
