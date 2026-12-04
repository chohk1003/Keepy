import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'companion_widget_test.dart' show advance, launch;

void main() {
  testWidgets('설정에서 e-class 팝업을 열고 주소를 입력한다', (tester) async {
    await launch(tester);
    await tester.tap(find.byTooltip('설정'));
    await advance(tester);
    final entry = find.text('e-class 마감 가져오기');
    await tester.ensureVisible(entry);
    await tester.tap(entry);
    await advance(tester);
    final field = find.widgetWithText(
      TextField,
      'https://eclass.hansung.ac.kr/calendar/export…',
    );
    await tester.enterText(field, 'https://example.org/course.ics');
    expect(
      tester.widget<TextField>(field).controller!.text,
      'https://example.org/course.ics',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('코드로만 온 강좌는 이름을 적으면 후보 제목에 바로 들어간다', (tester) async {
    final state = await launch(tester);

    // 오늘부터 10일 뒤 — '오늘~60일' 창 안이라 언제 돌려도 후보로 잡힌다.
    final due = DateTime.now().add(const Duration(days: 10));
    final day =
        '${due.year}'
        '${due.month.toString().padLeft(2, '0')}'
        '${due.day.toString().padLeft(2, '0')}';
    final ics =
        'BEGIN:VCALENDAR\r\n'
        'VERSION:2.0\r\n'
        'BEGIN:VEVENT\r\n'
        'UID:q1c@test\r\n'
        'SUMMARY:2차 퀴즈 (종료 일시)\r\n'
        'CATEGORIES:2026_20_V000003-V000003_A_ZZ001_U\r\n'
        'DTSTART;VALUE=DATE:$day\r\n'
        'END:VEVENT\r\n'
        'END:VCALENDAR\r\n';

    await tester.tap(find.byTooltip('설정'));
    await advance(tester);
    final entry = find.text('e-class 마감 가져오기');
    await tester.ensureVisible(entry);
    await tester.tap(entry);
    await advance(tester);

    // 주소 대신 .ics 내용을 붙여넣는 길 (학교 서버를 타지 않는다)
    await tester.tap(find.text('붙여넣기'));
    await advance(tester);
    await tester.enterText(
      find.widgetWithText(TextField, '.ics 내용 전체를 붙여넣기'),
      ics,
    );
    await tester.tap(find.text('가져오기'));
    await advance(tester);

    // 이름을 적기 전에는 교과목 코드가 제목에 들어간다
    expect(find.text('[V000003] 2차 퀴즈'), findsOneWidget);

    final nameField = find.byKey(const Key('eclass-course-V000003'));
    expect(nameField, findsOneWidget);
    await tester.enterText(nameField, '운영체제');
    await advance(tester);

    expect(find.text('[운영체제] 2차 퀴즈'), findsOneWidget);
    expect(find.text('[V000003] 2차 퀴즈'), findsNothing);

    await tester.tap(find.text('1개 가져오기'));
    await advance(tester);

    // 적어 둔 이름은 설정에 남고, 할 일 제목에도 그 이름이 들어간다
    expect(state.eclassCourseNames, <String, String>{'V000003': '운영체제'});
    expect(
      state.tasks.map((t) => t.title),
      contains('[운영체제] 2차 퀴즈'),
    );
    expect(tester.takeException(), isNull);
  });
}
