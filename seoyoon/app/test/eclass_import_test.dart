import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:keepy/data/repositories.dart';
import 'package:keepy/services/eclass/eclass_import.dart';
import 'package:keepy/services/eclass/ical.dart';
import 'package:keepy/state/task_store.dart';

/// e-class(Moodle) 캘린더 내보내기와 같은 모양의 예시 (개인정보 없는 가짜 강좌·일정).
const _sample = 'BEGIN:VCALENDAR\r\n'
    'VERSION:2.0\r\n'
    'PRODID:-//Moodle Pty Ltd//NONSGML Moodle Version 2024//EN\r\n'
    'BEGIN:VEVENT\r\n'
    'UID:101@learn.example\r\n'
    'SUMMARY:3주차 과제 제출 마감\r\n'
    'DESCRIPTION:보고서를 PDF로\\, 한 파일로 올리세요\\n늦은 제출 없음\r\n'
    'CATEGORIES:자료구조\r\n'
    'DTSTART;TZID=Asia/Seoul:20261205T235900\r\n'
    'DTEND;TZID=Asia/Seoul:20261205T235900\r\n'
    'END:VEVENT\r\n'
    'BEGIN:VEVENT\r\n'
    'UID:102@learn.example\r\n'
    'SUMMARY:중간 퀴즈 \r\n'
    ' 종료\r\n'
    'CATEGORIES:운영체제\r\n'
    'DTSTART:20261210T000000\r\n'
    'END:VEVENT\r\n'
    'BEGIN:VEVENT\r\n'
    'UID:103@learn.example\r\n'
    'SUMMARY:지난 과제\r\n'
    'DTSTART;VALUE=DATE:20261101\r\n'
    'END:VEVENT\r\n'
    'BEGIN:VEVENT\r\n'
    'UID:104@learn.example\r\n'
    'SUMMARY:학기말 프로젝트\r\n'
    'DTSTART;VALUE=DATE:20261220\r\n'
    'END:VEVENT\r\n'
    'END:VCALENDAR\r\n';

void main() {
  final today = DateTime(2026, 11, 30);

  test('.ics 를 일정으로 읽는다 — 줄 접기·이스케이프·지역 시각·날짜만', () {
    final events = parseIcs(_sample);
    expect(events.map((e) => e.uid), <String>['101@learn.example', '102@learn.example', '103@learn.example', '104@learn.example']);
    expect(events[0].summary, '3주차 과제 제출 마감');
    expect(events[0].course, '자료구조');
    expect(events[0].start, DateTime(2026, 12, 5, 23, 59));
    expect(events[1].summary, '중간 퀴즈 종료'); // 접힌 줄이 이어 붙음
    expect(events[3].allDay, isTrue);
    expect(unescapeIcsText(r'a\, b\; c\\d\ne'), 'a, b; c\\d\ne');
  });

  test('UTC 시각(Z)은 기기 시간대로 바꾼다', () {
    final e = parseIcs('BEGIN:VEVENT\nUID:x\nSUMMARY:s\nDTSTART:20261205T145900Z\nEND:VEVENT\n').single;
    expect(e.start, DateTime.utc(2026, 12, 5, 14, 59).toLocal());
  });

  test('후보: 오늘~60일, 지난 일정·이미 가져온 일정 제외, 자정 마감은 전날, 제목에 강좌', () {
    final items = eclassCandidates(parseIcs(_sample), today: today, skipUids: <String>{'104@learn.example'});
    expect(items.map((i) => i.title), <String>['[자료구조] 3주차 과제 제출', '[운영체제] 중간 퀴즈']);
    expect(items[0].due, DateTime(2026, 12, 5));
    expect(items[1].due, DateTime(2026, 12, 9)); // 12/10 00:00 마감 → 12/9 밤까지
  });

  test('같은 일정은 늘 같은 할 일 id (두 기기 동기화 때 하나로 합쳐짐)', () {
    expect(eclassTaskId('101@learn.example'), eclassTaskId('101@learn.example'));
    expect(eclassTaskId('101@learn.example'), isNot(eclassTaskId('102@learn.example')));
    expect(eclassTaskId('101@learn.example'), startsWith('eclass-'));
  });

  test('가져오기는 이미 있는 id 를 건너뛴다 (사용자가 고친 내용 유지)', () async {
    final store = TaskStore(repository: InMemoryTaskRepository(), clock: () => today);
    await store.load();
    final items = eclassCandidates(parseIcs(_sample), today: today);
    final records = <({String id, String title, DateTime due, List<String> tags})>[
      for (final it in items) (id: it.taskId, title: it.title, due: it.due, tags: const <String>['과제']),
    ];
    expect(store.addExternal(records), hasLength(3));
    expect(store.byId(items.first.taskId)!.tags, <String>['과제']);
    expect(store.byId(items.first.taskId)!.due, DateTime(2026, 12, 5));
    expect(store.addExternal(records), isEmpty);
    expect(store.totalCount, 3);
  });

  test('캘린더 주소에서 받아 오기 · 오류 문구', () async {
    final ok = MockClient((req) async {
      expect(req.url.scheme, 'https'); // webcal:// → https://
      return http.Response.bytes(utf8.encode(_sample), 200);
    });
    final text = await fetchCalendarText('webcal://learn.example/calendar/export_execute.php?x=1', client: ok);
    expect(parseIcs(text), hasLength(4));

    final denied = MockClient((_) async => http.Response('nope', 403));
    expect(
      () => fetchCalendarText('https://learn.example/cal', client: denied),
      throwsA(isA<EclassImportException>()),
    );
    expect(
      () => fetchCalendarText('주소 아님', client: denied),
      throwsA(isA<EclassImportException>()),
    );
  });

  test('가공: HTML 문자·강좌 괄호·코드 강좌·마감 꼬리말 정리 (실제 e-class 모양)', () {
    expect(decodeHtmlEntities('모바일&amp;스마트 &lt;A&gt; &#39;x&#39;'), "모바일&스마트 <A> 'x'");
    expect(courseLabel('웹프로그래밍1(2026년도, 2학기, V000001, D)'), '웹프로그래밍1');
    expect(courseLabel('모바일&amp;임베디드(2026년도, 2학기, V000002, 0)'), '모바일&임베디드');
    expect(courseLabel('2026_20_V000003-V000003_A,B,7,N_ZZ001_U'), 'V000003');
    expect(cleanSummary('과제26: REST 통신하기(제출마감: 12.03목 17:45 )'), '과제26: REST 통신하기');
    expect(cleanSummary('4차 수시험 (종료 일시)'), '4차 수시험');
    expect(cleanSummary('부품반납-12월8일까지'), '부품반납');
    expect(cleanSummary('동영상제출-미니프로젝트'), '동영상제출-미니프로젝트');
  });

  test('퀴즈 시작 일정은 빼고, 코드 강좌는 적어 둔 이름으로 제목을 만든다', () {
    const ics = 'BEGIN:VEVENT\nUID:q1o\nSUMMARY:2차 퀴즈 (시작 일시)\nCATEGORIES:2026_20_V000003-V000003_A_ZZ001_U\n'
        'DTSTART:20261203T090000\nEND:VEVENT\n'
        'BEGIN:VEVENT\nUID:q1c\nSUMMARY:2차 퀴즈 (종료 일시)\nCATEGORIES:2026_20_V000003-V000003_A_ZZ001_U\n'
        'DTSTART:20261204T235900\nEND:VEVENT\n';
    final items = eclassCandidates(parseIcs(ics), today: today);
    expect(items.map((i) => i.uid), <String>['q1c']);
    expect(items.single.title, '[V000003] 2차 퀴즈');
    expect(isCourseCode(items.single.course), isTrue);
    expect(items.single.titleWith(const <String, String>{'V000003': '운영체제'}), '[운영체제] 2차 퀴즈');
    final e = parseIcs(ics).last;
    expect(legacyEclassTitle(e), '[2026_20_V000003-V000003_A_ZZ001_U] 2차 퀴즈 (종료 일시)');
    expect(eclassTitle(e, const <String, String>{'V000003': '운영체제'}), '[운영체제] 2차 퀴즈');
  });
}
