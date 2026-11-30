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
}
