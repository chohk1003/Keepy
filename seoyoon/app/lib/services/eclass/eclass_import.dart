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
  const EclassItem({required this.uid, required this.title, required this.due, this.course = ''});

  final String uid;
  final String title;

  /// 할 일 기한 (날짜만).
  final DateTime due;
  final String course;

  /// 어느 기기에서 가져와도 같은 일정은 같은 id → 두 기기에서 가져와도 동기화(MP3) 때 하나로 합쳐진다.
  String get taskId => eclassTaskId(uid);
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

/// 할 일 제목: '[강좌] 일정 이름' (강좌 이름이 이미 들어 있으면 그대로), 100자 이내.
String eclassTitle(CalendarEvent e) {
  var t = TitleRule.normalize(e.summary);
  final course = TitleRule.normalize(e.course);
  if (course.isNotEmpty && !t.contains(course)) t = '[$course] $t';
  return t.length > TitleRule.maxLength ? t.substring(0, TitleRule.maxLength) : t;
}

/// 가져올 후보: 오늘 ~ [days]일 뒤 기한, 이미 가져온 일정([skipUids])·중복 제외, 기한 순.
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
    final due = dueDayOf(e);
    if (due.isBefore(from) || due.isAfter(to)) continue;
    if (skipUids.contains(e.uid) || !seen.add(e.uid)) continue;
    final title = eclassTitle(e);
    if (!TitleRule.isValid(title)) continue;
    items.add(EclassItem(uid: e.uid, title: title, due: due, course: e.course));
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
