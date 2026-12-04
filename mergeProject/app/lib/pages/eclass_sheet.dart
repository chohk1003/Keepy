import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/task.dart';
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

  /// 이번에 읽은 일정 전체. 이미 가져온 할 일의 제목을 다시 맞출 때 쓴다.
  List<CalendarEvent> _events = const [];

  /// 이름 없이 코드로만 온 강좌의 이름 입력 칸 (코드 → 칸).
  final Map<String, TextEditingController> _names =
      <String, TextEditingController>{};

  /// 저장하면 제목이 정리될 '이미 가져온 할 일' 개수 (안내 문구용).
  int _renameCount = 0;

  @override
  void dispose() {
    _url.dispose();
    _paste.dispose();
    for (final c in _names.values) {
      c.dispose();
    }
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
      final events = parseIcs(text);
      // 이미 들어와 있는 일정은 후보에서 뺀다 (지운 것도 되살리지 않는다)
      final have = {for (final t in s.rawTaskIds) t};
      final all = eclassCandidates(events, today: dayOf(s.now));
      final items = all.where((e) => !have.contains(e.taskId)).toList();

      // 코드로만 온 강좌는 새 후보·이미 가져온 할 일 양쪽에서 모은다.
      final codes = <String>{
        for (final i in all)
          if (isCourseCode(i.course)) i.course,
      }.toList()..sort();

      if (!mounted) return;
      if (!fromPaste) s.setEclassUrl(_url.text);
      for (final c in _names.values) {
        c.dispose();
      }
      _names
        ..clear()
        ..addAll({
          for (final code in codes)
            code: TextEditingController(text: s.eclassCourseNames[code] ?? ''),
        });
      _events = events;
      setState(() {
        _items = items;
        _checked = List.filled(items.length, true);
        _renameCount = _renames(s, s.eclassCourseNames).length;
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

  /// 저장된 이름 + 입력 칸의 이름 (빈 칸은 이름 없음).
  Map<String, String> _currentNames() {
    final names = <String, String>{...AppScope.read(context).eclassCourseNames};
    _names.forEach((code, c) {
      final v = c.text.trim();
      if (v.isEmpty) {
        names.remove(code);
      } else {
        names[code] = v;
      }
    });
    return names;
  }

  /// 이미 가져온 할 일 중 **사용자가 고치지 않은 것** → 새 제목.
  ///
  /// 고쳤는지는 지금 저장된 이름(`s.eclassCourseNames`)이나 이름 없이 만든
  /// 제목과 같은지로 본다. heeil 쪽은 e-class 를 가공까지 들어간 상태로
  /// 처음 넣었으므로 가공 없는 옛 제목(`legacyEclassTitle`)은 볼 필요가 없다.
  List<(Task, String)> _renames(AppState s, Map<String, String> newNames) {
    final byId = {for (final t in s.tasks) t.id: t};
    final result = <(Task, String)>[];
    for (final e in _events) {
      if (isOpeningEvent(e)) continue;
      final task = byId[eclassTaskId(e.uid)];
      if (task == null) continue;
      final target = eclassTitle(e, newNames);
      final untouched =
          task.title == eclassTitle(e) ||
          task.title == eclassTitle(e, s.eclassCourseNames);
      if (untouched && task.title != target && target.isNotEmpty) {
        result.add((task, target));
      }
    }
    return result;
  }

  void _add() {
    final s = AppScope.read(context);
    final items = _items ?? const <EclassItem>[];
    final names = _currentNames();
    // 이름을 적어 두면 전에 가져온 할 일의 제목도 같이 정리한다 (고친 건 그대로).
    for (final (task, title) in _renames(s, names)) {
      s.update(task, title: title);
    }
    s.setEclassCourseNames(names);
    final n = s.addImported([
      for (var i = 0; i < items.length; i++)
        if (_checked[i])
          (
            id: items[i].taskId,
            title: items[i].titleWith(names),
            due: items[i].due,
          ),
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

  /// 코드로만 온 강좌의 이름을 적는 칸. 한 번 적으면 설정에 남는다.
  Widget _courseNamesCard() {
    final codes = _names.keys.toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 2, 4, 6),
          child: Text(
            '과목 이름이 코드로만 와요. 한 번 적어 두면 제목에 이름이 들어가요 '
            '(비워 두면 코드 그대로).',
            style: T.caption,
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: K.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: K.hairline, width: 0.8),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Column(
            children: [
              for (final code in codes) ...[
                if (code != codes.first)
                  Divider(height: 0.8, thickness: 0.8, color: K.hairline),
                Row(
                  children: [
                    SizedBox(
                      width: 84,
                      child: Text(
                        code,
                        style: T.caption.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    Expanded(
                      child: TextField(
                        key: Key('eclass-course-$code'),
                        controller: _names[code],
                        maxLength: 20,
                        style: T.footnote,
                        autocorrect: false,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          isDense: true,
                          counterText: '',
                          hintText: '과목 이름',
                          hintStyle: T.footnote.copyWith(color: K.label3),
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 12,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final names = _names.isEmpty
        ? const <String, String>{}
        : _currentNames();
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
                    : ListView(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        children: [
                          if (_names.isNotEmpty) _courseNamesCard(),
                          if (_renameCount > 0)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                              child: Text(
                                '전에 가져온 할 일 $_renameCount개는 저장하면 제목이 정리돼요.',
                                style: T.caption.copyWith(color: K.blue),
                              ),
                            ),
                          if (items.isEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 24),
                              child: Center(
                                child: Text(
                                  '가져올 마감이 없어요',
                                  style: T.subhead,
                                ),
                              ),
                            )
                          else
                            for (var i = 0; i < items.length; i++)
                              _Row(
                                item: items[i],
                                title: items[i].titleWith(names),
                                checked: _checked[i],
                                onTap: () =>
                                    setState(() => _checked[i] = !_checked[i]),
                              ),
                        ],
                      ),
              ),
              if (items != null && (items.isNotEmpty || _renameCount > 0))
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                  child: Builder(
                    builder: (context) {
                      final on = _count > 0 || _renameCount > 0;
                      return Pressable(
                        onTap: on ? _add : null,
                        child: Container(
                          height: 52,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            gradient: on ? K.brand : null,
                            color: on ? null : K.gray5,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Text(
                            _count > 0 ? '$_count개 가져오기' : '제목 정리하기',
                            style: T.headline.copyWith(
                              color: on ? K.onBrand : K.label2,
                            ),
                          ),
                        ),
                      );
                    },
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
    required this.title,
    required this.checked,
    required this.onTap,
  });

  final EclassItem item;

  /// 적어 둔 강좌 이름까지 반영한 제목.
  final String title;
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
                title,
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
