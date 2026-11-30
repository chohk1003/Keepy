/// iCalendar(.ics) 에서 일정만 뽑는 작은 해석기 (서비스 연동 · e-class).
///
/// 한성 e-class(Moodle) '캘린더 내보내기' 가 주는 형식에 필요한 만큼만 다룬다:
/// VEVENT 의 UID · SUMMARY · DTSTART · CATEGORIES.
/// 패키지를 늘리지 않으려고 직접 구현했다 — 줄 접기, 글자 이스케이프, UTC/지역 시각/날짜만 처리.
class CalendarEvent {
  const CalendarEvent({
    required this.uid,
    required this.summary,
    required this.start,
    this.allDay = false,
    this.course = '',
  });

  final String uid;
  final String summary;

  /// 기기 시간대 기준 시작 시각 (마감 일정이면 마감 시각).
  final DateTime start;

  /// 날짜만 있는 일정 (DTSTART;VALUE=DATE).
  final bool allDay;

  /// 강좌 이름 (CATEGORIES). 없으면 빈 문자열.
  final String course;

  @override
  String toString() => 'CalendarEvent($uid, $summary, $start, $course)';
}

/// .ics 글 전체 → 일정 목록. 형식이 어긋난 일정은 건너뛴다.
List<CalendarEvent> parseIcs(String text) {
  // 1) 줄 접기 풀기: 공백·탭으로 시작하는 줄은 앞 줄에 이어 붙인다 (RFC 5545 3.1)
  final lines = <String>[];
  for (final raw in text.split(RegExp(r'\r?\n'))) {
    if (raw.isEmpty) continue;
    if ((raw.startsWith(' ') || raw.startsWith('\t')) && lines.isNotEmpty) {
      lines[lines.length - 1] = lines.last + raw.substring(1);
    } else {
      lines.add(raw);
    }
  }

  // 2) BEGIN:VEVENT ~ END:VEVENT 사이의 속성을 모은다
  final events = <CalendarEvent>[];
  Map<String, _Prop>? current;
  for (final line in lines) {
    final marker = line.trim().toUpperCase();
    if (marker == 'BEGIN:VEVENT') {
      current = <String, _Prop>{};
      continue;
    }
    if (marker == 'END:VEVENT') {
      final event = current == null ? null : _toEvent(current);
      if (event != null) events.add(event);
      current = null;
      continue;
    }
    if (current == null) continue;
    final prop = _Prop.parse(line);
    if (prop != null) current.putIfAbsent(prop.name, () => prop);
  }
  return events;
}

CalendarEvent? _toEvent(Map<String, _Prop> props) {
  final summary = unescapeIcsText(props['SUMMARY']?.value ?? '').trim();
  final dtStart = props['DTSTART'];
  if (summary.isEmpty || dtStart == null) return null;
  final parsed = _parseDateTime(dtStart);
  if (parsed == null) return null;
  final uid = props['UID']?.value.trim() ?? '';
  return CalendarEvent(
    uid: uid.isNotEmpty ? uid : '$summary@${parsed.$1.toIso8601String()}',
    summary: summary,
    start: parsed.$1,
    allDay: parsed.$2,
    course: unescapeIcsText(props['CATEGORIES']?.value ?? '').trim(),
  );
}

final _dateOnly = RegExp(r'^(\d{4})(\d{2})(\d{2})$');
final _dateTime = RegExp(r'^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})(Z?)$');

/// (기기 시각, 날짜만인지). 'Z' 로 끝나면 UTC → 기기 시간대로 바꾸고, TZID 가 붙은 시각은 기기 시간대로 본다.
(DateTime, bool)? _parseDateTime(_Prop prop) {
  final v = prop.value.trim();
  final d = _dateOnly.firstMatch(v);
  if (d != null) {
    return (DateTime(int.parse(d[1]!), int.parse(d[2]!), int.parse(d[3]!)), true);
  }
  final m = _dateTime.firstMatch(v);
  if (m == null) return null;
  final parts = <int>[for (var i = 1; i <= 6; i++) int.parse(m[i]!)];
  final at = m[7] == 'Z'
      ? DateTime.utc(parts[0], parts[1], parts[2], parts[3], parts[4], parts[5]).toLocal()
      : DateTime(parts[0], parts[1], parts[2], parts[3], parts[4], parts[5]);
  return (at, false);
}

/// iCalendar 글자 이스케이프 풀기: \n → 줄바꿈, \, \; \\ → 그 글자.
String unescapeIcsText(String raw) => raw.replaceAllMapped(
      RegExp(r'\\([\\;,nN])'),
      (m) => (m[1] == 'n' || m[1] == 'N') ? '\n' : m[1]!,
    );

class _Prop {
  const _Prop(this.name, this.value);

  final String name;
  final String value;

  /// 'NAME;PARAM=..:VALUE' — 따옴표 안의 ':' 는 구분자로 보지 않는다.
  static _Prop? parse(String line) {
    var quoted = false;
    for (var i = 0; i < line.length; i++) {
      final ch = line[i];
      if (ch == '"') quoted = !quoted;
      if (ch == ':' && !quoted) {
        final head = line.substring(0, i);
        final name = head.split(';').first.trim().toUpperCase();
        if (name.isEmpty) return null;
        return _Prop(name, line.substring(i + 1));
      }
    }
    return null;
  }
}
