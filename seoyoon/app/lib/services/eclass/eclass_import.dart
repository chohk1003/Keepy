import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;

import '../../core/dates.dart';
import '../../models/task.dart' show TitleRule;
import 'ical.dart';

/// 서비스 연동 — 한성 e-class 과제·퀴즈 마감을 할 일로 가져오기.
///
/// e-class(Moodle) 캘린더 > '캘린더 내보내기' 에서 받은 주소(.ics)를 읽는다.
/// 학번·비밀번호는 쓰지 않는다. 주소에는 개인 토큰이 들어 있으므로
/// 이 기기 설정에만 저장하고 서버 동기화·Git 에 올리지 않는다.
class EclassItem {
  const EclassItem({required this.uid, required this.body, required this.due, this.course = ''});

  final String uid;

  /// 다듬은 일정 이름 (강좌 표시 없이).
  final String body;

  /// 할 일 기한 (날짜만).
  final DateTime due;

  /// 줄인 강좌 이름, 또는 이름이 없을 때 교과목 코드 ('V020018').
  final String course;

  /// 어느 기기에서 가져와도 같은 일정은 같은 id → 두 기기에서 가져와도 동기화(MP3) 때 하나로 합쳐진다.
  String get taskId => eclassTaskId(uid);

  /// 할 일 제목. [names] 에 강좌 코드의 이름이 있으면 그 이름을 쓴다.
  String titleWith([Map<String, String> names = const <String, String>{}]) =>
      composeEclassTitle(body, names[course] ?? course);

  String get title => titleWith();
}

class EclassImportException implements Exception {
  const EclassImportException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// 가져올 기간: 오늘부터 이 일수까지 (지난 일정은 가져오지 않는다).
const eclassImportDays = 60;

/// 'webcal://' 로 복사된 주소도 받는다.
String normalizeCalendarUrl(String raw) {
  final u = raw.trim();
  return u.toLowerCase().startsWith('webcal://') ? 'https://${u.substring(9)}' : u;
}

bool isValidCalendarUrl(String raw) {
  final uri = Uri.tryParse(normalizeCalendarUrl(raw));
  return uri != null && (uri.scheme == 'https' || uri.scheme == 'http') && uri.host.isNotEmpty;
}

/// 캘린더 주소에서 .ics 글을 받는다. 실패하면 사용자에게 보여 줄 문구를 담은 [EclassImportException].
Future<String> fetchCalendarText(String url, {http.Client? client}) async {
  if (!isValidCalendarUrl(url)) {
    throw const EclassImportException('주소 형식이 아니에요. e-class 캘린더 내보내기에서 받은 주소를 붙여넣어 주세요.');
  }
  final c = client ?? http.Client();
  try {
    final res = await c.get(Uri.parse(normalizeCalendarUrl(url))).timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw EclassImportException('e-class 가 거절했어요 (${res.statusCode}). 주소를 다시 복사해 붙여넣어 주세요.');
    }
    final body = utf8.decode(res.bodyBytes, allowMalformed: true);
    if (!body.contains('BEGIN:VCALENDAR')) {
      throw const EclassImportException('캘린더 주소가 아니에요. e-class 캘린더 내보내기에서 받은 주소인지 확인해 주세요.');
    }
    return body;
  } on EclassImportException {
    rethrow;
  } on TimeoutException {
    throw const EclassImportException('응답이 너무 늦어요. 인터넷 연결을 확인해 주세요.');
  } catch (_) {
    throw const EclassImportException(
      kIsWeb
          ? 'PC 웹(브라우저)에서는 학교 서버가 바로 가져오기를 막아요. 휴대폰 앱에서 가져오거나, 아래 \'.ics 내용 붙여넣기\' 를 써 주세요.'
          : '연결하지 못했어요. 인터넷 연결을 확인해 주세요.',
    );
  } finally {
    if (client == null) c.close();
  }
}

/// 일정 → 할 일 기한. 자정(00:00) 마감은 그 전날 밤이 실제 마감이므로 하루 앞당긴다.
DateTime dueDayOf(CalendarEvent e) {
  final day = dateOnly(e.start);
  final midnight = !e.allDay && e.start.hour == 0 && e.start.minute == 0 && e.start.second == 0;
  return midnight ? addDays(day, -1) : day;
}

/// HTML 문자 참조 풀기 — e-class 는 강좌·일정 이름의 '&' 를 '&amp;' 로 보낸다.
String decodeHtmlEntities(String raw) {
  var s = raw.replaceAllMapped(RegExp(r'&#(x[0-9a-fA-F]+|\d+);'), (m) {
    final v = m[1]!;
    final code = v.startsWith('x') || v.startsWith('X') ? int.tryParse(v.substring(1), radix: 16) : int.tryParse(v);
    return code == null || code > 0x10FFFF ? m[0]! : String.fromCharCode(code);
  });
  const named = <String, String>{'&lt;': '<', '&gt;': '>', '&quot;': '"', '&apos;': "'", '&nbsp;': ' '};
  named.forEach((k, v) => s = s.replaceAll(k, v));
  return s.replaceAll('&amp;', '&'); // 마지막에: '&amp;lt;' 가 '<' 로 두 번 풀리지 않게
}

/// 강좌 이름 줄이기.
/// - '웹프레임워크1(2026년도, 2학기, V024005, D)' → '웹프레임워크1' (년도·학기 괄호 제거)
/// - '2026_20_V020018-V020018_A,B,7,N_ZZ001_U' 처럼 이름 없이 코드만 오면 → 'V020018' (교과목 코드)
String courseLabel(String raw) {
  var c = TitleRule.normalize(decodeHtmlEntities(raw));
  c = c.replaceFirst(RegExp(r'\s*\([^()]*(?:년도|학기)[^()]*\)\s*$'), '').trim();
  final code = RegExp(r'[A-Z]\d{5,}').firstMatch(c);
  if (code != null && !RegExp(r'[가-힣]').hasMatch(c)) return code[0]!;
  return c;
}

final _tailParen = RegExp(r'\s*\([^()]*(?:마감|종료|시작|일시|까지|due|close)[^()]*\)\s*$', caseSensitive: false);
final _tailUntil = RegExp(r'\s*[-–~:]?\s*\d{1,2}\s*(?:월|[./])\s*\d{1,2}\s*일?\s*(?:\([^)]*\))?\s*까지\s*$');
final _tailWord = RegExp(r'\s+(?:마감|종료|is due|due|closes)\s*$', caseSensitive: false);

/// 일정 이름 다듬기 — 기한은 할 일에 따로 있으므로 이름 끝의 마감 안내를 뗀다.
/// '과제26: …(제출마감: 12.03목 17:45 )' → '과제26: …', '4차 수시험 (종료 일시)' → '4차 수시험',
/// '부품반납-12월8일까지' → '부품반납', '3주차 과제 마감' → '3주차 과제'.
String cleanSummary(String raw) {
  var t = TitleRule.normalize(decodeHtmlEntities(raw));
  for (var i = 0; i < 3; i++) {
    final before = t;
    t = t.replaceFirst(_tailParen, '').replaceFirst(_tailUntil, '').replaceFirst(_tailWord, '').trim();
    if (t == before) break;
  }
  return t.isEmpty ? TitleRule.normalize(decodeHtmlEntities(raw)) : t;
}

/// 할 일이 아닌 '시작' 일정 (퀴즈 열림 등). 같은 퀴즈의 '종료' 일정만 할 일로 가져온다.
bool isOpeningEvent(CalendarEvent e) {
  final t = decodeHtmlEntities(e.summary);
  return RegExp(r'\([^()]*시작[^()]*\)\s*$|\s열림\s*$|\bopens\s*$', caseSensitive: false).hasMatch(t);
}

/// '[강좌] 일정 이름', 100자 이내. 강좌 이름이 이미 들어 있으면 붙이지 않는다.
String composeEclassTitle(String body, String course) {
  final c = TitleRule.normalize(course);
  var t = TitleRule.normalize(body);
  if (c.isNotEmpty && !t.contains(c)) t = '[$c] $t';
  return t.length > TitleRule.maxLength ? t.substring(0, TitleRule.maxLength) : t;
}

/// 할 일 제목 (가공 후). [names]: 강좌 코드 → 사용자가 적은 이름.
String eclassTitle(CalendarEvent e, [Map<String, String> names = const <String, String>{}]) {
  final course = courseLabel(e.course);
  return composeEclassTitle(cleanSummary(e.summary), names[course] ?? course);
}

/// 이름 없이 코드로만 온 강좌인지 ('V020018').
bool isCourseCode(String label) => RegExp(r'^[A-Z]\d{5,}$').hasMatch(label);

/// v0.8.0 첫 버전의 제목(가공 없음). 그때 가져와서 사용자가 고치지 않은 할 일만 새 제목으로 바꿔 줄 때 비교용.
String legacyEclassTitle(CalendarEvent e) {
  var t = TitleRule.normalize(e.summary);
  final course = TitleRule.normalize(e.course);
  if (course.isNotEmpty && !t.contains(course)) t = '[$course] $t';
  return t.length > TitleRule.maxLength ? t.substring(0, TitleRule.maxLength) : t;
}

/// 가져올 후보: 오늘 ~ [days]일 뒤 기한, '시작' 일정·이미 가져온 일정([skipUids])·중복 제외, 기한 순.
List<EclassItem> eclassCandidates(
  List<CalendarEvent> events, {
  required DateTime today,
  Set<String> skipUids = const <String>{},
  int days = eclassImportDays,
}) {
  final from = dateOnly(today);
  final to = addDays(from, days);
  final seen = <String>{};
  final items = <EclassItem>[];
  for (final e in events) {
    if (isOpeningEvent(e)) continue;
    final due = dueDayOf(e);
    if (due.isBefore(from) || due.isAfter(to)) continue;
    if (skipUids.contains(e.uid) || !seen.add(e.uid)) continue;
    final body = cleanSummary(e.summary);
    if (!TitleRule.isValid(body)) continue;
    items.add(EclassItem(uid: e.uid, body: body, due: due, course: courseLabel(e.course)));
  }
  items.sort((a, b) => a.due.compareTo(b.due));
  return items;
}

/// 일정 UID → 할 일 id. 32비트 FNV-1a 두 개 (웹·휴대폰에서 같은 값이 나오도록 32비트 안에서 계산).
String eclassTaskId(String uid) {
  int fnv(int seed) {
    var h = seed;
    for (final c in uid.codeUnits) {
      h = (h ^ c) & 0xffffffff;
      // h * 16777619 (mod 2^32) 를 시프트 덧셈으로
      h = (h + (h << 1) + (h << 4) + (h << 7) + (h << 8) + (h << 24)) & 0xffffffff;
    }
    return h;
  }

  final a = fnv(0x811c9dc5).toRadixString(36).padLeft(7, '0');
  final b = fnv(0x01000193).toRadixString(36).padLeft(7, '0');
  return 'eclass-$a$b';
}
