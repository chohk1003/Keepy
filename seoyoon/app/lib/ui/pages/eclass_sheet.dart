import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/dates.dart';
import '../../core/theme.dart';
import '../../models/app_settings.dart';
import '../../models/task.dart' show TitleRule;
import '../../services/eclass/eclass_import.dart';
import '../../services/eclass/ical.dart';
import '../../state/keepy_scope.dart';
import '../widgets/basics.dart';

/// 서비스 연동 — e-class 과제·퀴즈 마감 가져오기 (설정 > 서비스 연동 > eclass).
///
/// 1) e-class 캘린더 내보내기 주소를 붙여넣고 '가져오기' (휴대폰 앱)
///    또는 .ics 내용을 붙여넣기 (PC 웹 — 학교 서버가 브라우저의 직접 요청을 막음)
/// 2) 오늘부터 60일 안의 마감을 체크 목록으로 확인 → '선택한 N개 추가'
/// 3) 할 일로 추가 (기한 = 마감일, 태그 '과제' 가 있으면 붙임). 이미 가져온 일정은 다시 나오지 않는다.
///
/// 돌려주는 값: 추가한 할 일 id 와 제목을 정리한 할 일 수 (취소하면 null).
Future<EclassSheetResult?> showEclassSheet(BuildContext context) {
  return showModalBottomSheet<EclassSheetResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0x52000000),
    builder: (_) => const _EclassSheet(),
  );
}

class EclassSheetResult {
  const EclassSheetResult({this.added = const <String>[], this.renamed = 0});
  final List<String> added;
  final int renamed;
}

class _EclassSheet extends StatefulWidget {
  const _EclassSheet();

  @override
  State<_EclassSheet> createState() => _EclassSheetState();
}

class _EclassSheetState extends State<_EclassSheet> {
  late final TextEditingController _url;
  bool _busy = false;
  String? _notice;
  bool _noticeIsError = false;
  List<EclassItem>? _items;
  List<bool> _checked = <bool>[];

  /// 받은 일정 전체 (이전에 가져온 할 일의 제목 정리에 씀).
  List<CalendarEvent> _events = <CalendarEvent>[];

  /// 이름 없이 코드로만 온 강좌 → 이름 입력 칸.
  final Map<String, TextEditingController> _names = <String, TextEditingController>{};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_urlReady) {
      _url = TextEditingController(text: KeepyScope.of(context).settings.settings.eclassCalendarUrl);
      _urlReady = true;
    }
  }

  bool _urlReady = false;

  @override
  void dispose() {
    if (_urlReady) _url.dispose();
    for (final c in _names.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _say(String text, {bool error = false}) => setState(() {
        _notice = text;
        _noticeIsError = error;
      });

  Future<void> _fetch() async {
    final url = _url.text.trim();
    if (url.isEmpty) {
      HapticFeedback.mediumImpact();
      _say('e-class 캘린더 내보내기 주소를 붙여넣어 주세요.', error: true);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      final text = await fetchCalendarText(url);
      if (!mounted) return;
      _review(text, url: url);
    } on EclassImportException catch (e) {
      if (mounted) _say(e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pasteIcs() async {
    final controller = TextEditingController();
    final text = await showCupertinoDialog<String>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('.ics 내용 붙여넣기'),
        content: Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Text('캘린더 주소를 브라우저에서 열어 받은 .ics 파일의 내용을 통째로 붙여넣어 주세요.'),
              const SizedBox(height: 10),
              CupertinoTextField(
                key: const Key('eclass-ics-text'),
                controller: controller,
                minLines: 4,
                maxLines: 6,
                placeholder: 'BEGIN:VCALENDAR …',
              ),
            ],
          ),
        ),
        actions: <Widget>[
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx), child: const Text('취소')),
          CupertinoDialogAction(
            key: const Key('eclass-ics-ok'),
            isDefaultAction: true,
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('읽기'),
          ),
        ],
      ),
    );
    // 대화상자가 닫히는 애니메이션 동안 controller 를 쓰므로 여기서 dispose 하지 않는다.
    if (!mounted || text == null || text.trim().isEmpty) return;
    _review(text);
  }

  /// .ics 글 → 후보 목록. 주소로 가져왔으면 주소를 이 기기 설정에 저장한다.
  void _review(String text, {String? url}) {
    final scope = KeepyScope.of(context);
    final settings = scope.settings;
    final tasks = scope.tasks;
    final events = parseIcs(text);
    if (url != null) {
      settings.update((s) => s.copyWith(eclassCalendarUrl: url, eclassConnected: true, eclassLastImport: tasks.now()));
    }
    if (events.isEmpty) {
      _say('일정을 찾지 못했어요. e-class 캘린더 내보내기 주소(또는 .ics 내용)인지 확인해 주세요.', error: true);
      return;
    }
    final cur = settings.settings;
    final items = eclassCandidates(events, today: tasks.today, skipUids: cur.eclassImportedUids.toSet())
        .where((i) => tasks.byId(i.taskId) == null) // 다른 기기에서 가져와 동기화된 일정도 제외
        .toList();

    // 코드로만 온 강좌: 새 후보와 이미 가져온 할 일 모두에서 모은다
    final codes = <String>{
      for (final i in eclassCandidates(events, today: tasks.today))
        if (isCourseCode(i.course)) i.course,
    }.toList()
      ..sort();
    for (final c in _names.values) {
      c.dispose();
    }
    _names
      ..clear()
      ..addAll(<String, TextEditingController>{
        for (final code in codes) code: TextEditingController(text: cur.eclassCourseNames[code] ?? ''),
      });
    _events = events;
    final renames = _renames(cur.eclassCourseNames, cur.eclassCourseNames).length;

    setState(() {
      _items = items;
      _checked = List<bool>.filled(items.length, true);
      final parts = <String>[
        items.isEmpty
            ? '새로 가져올 마감이 없어요 (오늘부터 $eclassImportDays일, 이미 가져온 일정 제외)'
            : '오늘부터 $eclassImportDays일 안의 새 마감 ${items.length}개',
        if (renames > 0) '이전에 가져온 할 일 $renames개는 저장하면 제목이 정리돼요',
      ];
      _notice = parts.join(' · ');
      _noticeIsError = false;
    });
  }

  /// 저장된 강좌 이름 + 입력 칸의 이름 (빈 칸은 이름 없음).
  Map<String, String> _currentNames() {
    final names = <String, String>{...KeepyScope.of(context).settings.settings.eclassCourseNames};
    _names.forEach((code, c) {
      final v = TitleRule.normalize(c.text);
      if (v.isEmpty) {
        names.remove(code);
      } else {
        names[code] = v;
      }
    });
    return names;
  }

  /// 이미 가져온 할 일 중 사용자가 고치지 않은 것 → 새 제목. (예전 가공 없는 제목, 예전 강좌 이름의 제목)
  List<(String, String)> _renames(Map<String, String> oldNames, Map<String, String> newNames) {
    final tasks = KeepyScope.of(context).tasks;
    final result = <(String, String)>[];
    for (final e in _events) {
      if (isOpeningEvent(e)) continue;
      final task = tasks.byId(eclassTaskId(e.uid));
      if (task == null) continue;
      final target = eclassTitle(e, newNames);
      final untouched = task.title == legacyEclassTitle(e) ||
          task.title == eclassTitle(e) ||
          task.title == eclassTitle(e, oldNames);
      if (untouched && task.title != target && TitleRule.isValid(target)) result.add((task.id, target));
    }
    return result;
  }

  void _apply() {
    final items = _items;
    if (items == null) return;
    final scope = KeepyScope.of(context);
    final s = scope.settings.settings;
    final oldNames = s.eclassCourseNames;
    final names = _currentNames();
    final tag = s.tags.contains('과제') ? const <String>['과제'] : const <String>[];

    final renames = _renames(oldNames, names);
    for (final (id, title) in renames) {
      scope.tasks.update(id, title: title);
    }
    final selected = <EclassItem>[
      for (var i = 0; i < items.length; i++)
        if (_checked[i]) items[i],
    ];
    final added = scope.tasks.addExternal(<({String id, String title, DateTime due, List<String> tags})>[
      for (final it in selected) (id: it.taskId, title: it.titleWith(names), due: it.due, tags: tag),
    ]);
    // 가져온 일정은 기억해 둔다 — 다음에 또 나오지 않고, 지운 할 일이 되살아나지 않게.
    final uids = <String>[...s.eclassImportedUids, for (final it in selected) it.uid];
    final kept = uids.length > AppSettings.maxEclassUids
        ? uids.sublist(uids.length - AppSettings.maxEclassUids)
        : uids;
    scope.settings.update((c) => c.copyWith(eclassImportedUids: kept, eclassCourseNames: names));
    HapticFeedback.lightImpact();
    Navigator.pop(
      context,
      EclassSheetResult(added: <String>[for (final t in added) t.id], renamed: renames.length),
    );
  }

  void _disconnect() {
    HapticFeedback.selectionClick();
    KeepyScope.of(context).settings.update((c) => c.copyWith(eclassCalendarUrl: '', eclassConnected: false));
    _url.clear();
    setState(() {
      _items = null;
      _notice = '연결을 해제했어요. 이미 가져온 할 일은 그대로 남아요.';
      _noticeIsError = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = KeepyScope.of(context).settings;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final s = settings.settings;
        final connected = s.eclassCalendarUrl.isNotEmpty;
        final last = s.eclassLastImport;
        return Container(
          decoration: BoxDecoration(
            color: KeepyColors.background,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 14 + keyboard),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Center(
                    child: Container(
                      width: 36,
                      height: 5,
                      decoration: BoxDecoration(color: KeepyColors.tertiaryLabel, borderRadius: BorderRadius.circular(3)),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: <Widget>[
                      const Icon(CupertinoIcons.book, size: 20, color: KeepyColors.blue),
                      const SizedBox(width: 8),
                      Expanded(child: Text('e-class 마감 가져오기', style: KeepyText.title)),
                      if (connected)
                        Text(
                          '연결됨',
                          key: const Key('eclass-connected'),
                          style: KeepyText.caption.copyWith(color: KeepyColors.blue, fontWeight: FontWeight.w700),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '과제·퀴즈 마감을 기한 있는 할 일로 가져와요. 학번·비밀번호는 쓰지 않아요.',
                    style: KeepyText.caption,
                  ),
                  const SizedBox(height: 14),
                  if (_items == null) ..._form(connected, last) else ..._reviewList(),
                  if (_notice != null) ...<Widget>[
                    const SizedBox(height: 10),
                    Text(
                      _notice!,
                      key: const Key('eclass-notice'),
                      style: KeepyText.caption.copyWith(
                        color: _noticeIsError ? KeepyColors.red : KeepyColors.blue,
                        height: 1.4,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  List<Widget> _form(bool connected, DateTime? last) => <Widget>[
        KeepyCard(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Text(
            '주소 받는 법\n'
            '① e-class(learn.hansung.ac.kr) 로그인 → 캘린더(일정)\n'
            '② 아래쪽 \'캘린더 내보내기\' → 일정: 모든 강좌 · 기간: 최근 및 다음 60일\n'
            '③ \'캘린더 URL 가져오기\' → 나온 주소를 복사해 아래에 붙여넣기\n'
            '메뉴 이름은 화면마다 조금 다를 수 있어요.',
            style: KeepyText.footnote.copyWith(height: 1.6),
          ),
        ),
        const SizedBox(height: 12),
        KeepyCard(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: <Widget>[
                Icon(CupertinoIcons.link, size: 18, color: KeepyColors.secondaryLabel),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    key: const Key('eclass-url'),
                    controller: _url,
                    autocorrect: false,
                    enableSuggestions: false,
                    keyboardType: TextInputType.url,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) {
                      if (!_busy) _fetch();
                    },
                    style: KeepyText.body.copyWith(fontSize: 13.5),
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(vertical: 14),
                      hintText: 'https://learn.hansung.ac.kr/calendar/export_execute.php?…',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '주소에는 개인 열쇠(토큰)가 들어 있어 비밀번호처럼 다뤄요 — 이 기기에만 저장되고 서버 동기화·GitHub 에는 올라가지 않아요.',
          style: KeepyText.footnote.copyWith(height: 1.45),
        ),
        const SizedBox(height: 14),
        GradientButton(
          key: const Key('eclass-fetch'),
          label: _busy ? '가져오는 중…' : '마감 가져오기',
          onPressed: _busy ? null : _fetch,
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            CupertinoButton(
              key: const Key('eclass-paste'),
              onPressed: _busy ? null : _pasteIcs,
              child: const Text('.ics 내용 붙여넣기', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            ),
            if (connected)
              CupertinoButton(
                key: const Key('eclass-disconnect'),
                onPressed: _busy ? null : _disconnect,
                child: const Text(
                  '연결 해제',
                  style: TextStyle(color: KeepyColors.red, fontSize: 14, fontWeight: FontWeight.w700),
                ),
              ),
          ],
        ),
        if (last != null)
          Text(
            '마지막으로 가져온 때: ${formatMonthDay(last)} '
            '${last.hour.toString().padLeft(2, '0')}:${last.minute.toString().padLeft(2, '0')}',
            textAlign: TextAlign.center,
            style: KeepyText.footnote,
          ),
      ];

  List<Widget> _reviewList() {
    final items = _items!;
    final count = _checked.where((c) => c).length;
    final names = _currentNames();
    return <Widget>[
      if (_names.isNotEmpty) ...<Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
          child: Text(
            '과목 이름이 코드로만 와요. 한 번 적어 두면 제목에 이름이 들어가요 (비워 두면 코드 그대로).',
            style: KeepyText.footnote.copyWith(height: 1.45),
          ),
        ),
        KeepyCard(
          child: Column(
            children: <Widget>[
              for (final entry in _names.entries) ...<Widget>[
                if (entry.key != _names.keys.first)
                  Padding(
                    padding: const EdgeInsets.only(left: 14),
                    child: Divider(height: 0.6, thickness: 0.6, color: KeepyColors.separator),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    children: <Widget>[
                      SizedBox(
                        width: 78,
                        child: Text(
                          entry.key,
                          style: KeepyText.caption.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      Expanded(
                        child: TextField(
                          key: Key('eclass-course-${entry.key}'),
                          controller: entry.value,
                          onChanged: (_) => setState(() {}),
                          maxLength: 20,
                          style: KeepyText.body.copyWith(fontSize: 14),
                          decoration: const InputDecoration(
                            border: InputBorder.none,
                            isDense: true,
                            counterText: '',
                            contentPadding: EdgeInsets.symmetric(vertical: 13),
                            hintText: '과목 이름 (예: 운영체제)',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
      if (items.isNotEmpty)
        KeepyCard(
          child: Column(
            children: <Widget>[
              for (var i = 0; i < items.length; i++) ...<Widget>[
                if (i > 0)
                  Padding(
                    padding: const EdgeInsets.only(left: 48),
                    child: Divider(height: 0.6, thickness: 0.6, color: KeepyColors.separator),
                  ),
                InkWell(
                  key: Key('eclass-item-$i'),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _checked[i] = !_checked[i]);
                  },
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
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
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            items[i].titleWith(names),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: KeepyText.body.copyWith(fontSize: 14),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          '${formatMonthDay(items[i].due)} (${weekdayKo(items[i].due)})',
                          style: KeepyText.caption.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      const SizedBox(height: 14),
      GradientButton(
        key: const Key('eclass-add'),
        label: items.isEmpty ? '저장하고 닫기' : (count == 0 ? '추가 없이 저장' : '선택한 $count개 추가'),
        onPressed: _apply,
      ),
      const SizedBox(height: 4),
      Center(
        child: CupertinoButton(
          onPressed: () => setState(() {
            _items = null;
            _notice = null;
          }),
          child: const Text('뒤로', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
        ),
      ),
    ];
  }
}
