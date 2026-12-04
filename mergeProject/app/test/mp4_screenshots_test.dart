import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keepy/models/task.dart';
import 'package:keepy/util/dates.dart';

import 'companion_widget_test.dart' show advance, capture, launch;

/// 제출용 화면 캡처 (`screenshots/README.md` 의 '찍을 목록').
///
/// `flutter test --dart-define=KEEPY_PREVIEWS=<폴더>` 로 돌리면 그 폴더에 PNG 가
/// 떨어진다. 값이 없으면 `capture` 가 아무것도 쓰지 않으므로 평소 테스트에서는
/// 그냥 화면이 예외 없이 뜨는지 확인하는 용도다.
///
/// **여기서 찍을 수 없는 것** — 실기기가 있어야 하는 것들이다.
/// `02_source_photo`(종이 메모 원본), `06_airplane_review`(비행기 모드 인식),
/// `07·08_permission_*`(권한 거부), `09_cache_empty`(`adb shell ... ls -R cache`).
/// 데스크톱·웹에는 ML Kit 플러그인이 없어 인식이 '샘플' 폴백으로 빠지고,
/// 앱이 검토 화면에 '샘플' 배지를 붙인다 — 인식 증거로는 쓸 수 없다.
void main() {
  setUpAll(() async {
    final font = FontLoader('Pretendard')
      ..addFont(rootBundle.load('assets/fonts/Pretendard-Regular.otf'));
    await font.load();
    final icons = FontLoader('packages/cupertino_icons/CupertinoIcons')
      ..addFont(
        rootBundle.load('packages/cupertino_icons/assets/CupertinoIcons.ttf'),
      );
    await icons.load();
    final materialIcons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await materialIcons.load();
  });

  testWidgets('12 메인 목록 · 11 순서 편집', (tester) async {
    final state = await launch(tester);
    final today = dayOf(state.now);
    state.add('운영체제 3주차 과제', due: today, tags: {TaskTag.assignment});
    state.add('모바일 발표 자료', due: addDays(today, 2), tags: {TaskTag.team});
    state.add('도서관 책 반납', due: addDays(today, 4), tags: {TaskTag.personal});
    await advance(tester);

    // '05_saved_main'(저장 후 메인 목록)은 검토 화면에서 넘어온 연속 화면이어야
    // 증거가 되므로 여기서 찍지 않는다. 이건 목록 화면 자체를 보여 주는 부가 캡처.
    await capture(tester, '12_main_list');

    // 순서 편집 — 스와이프 대신 손잡이로 끌어 옮기는 상태
    final toggle = find.text('순서 편집');
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await advance(tester);
    expect(find.text('완료'), findsWidgets);
    await capture(tester, '11_reorder_editing');

    expect(tester.takeException(), isNull);
  });

  testWidgets('10 한 달 달력', (tester) async {
    final state = await launch(tester);
    final today = dayOf(state.now);
    state.add('운영체제 3주차 과제', due: today, tags: {TaskTag.assignment});
    state.add('모바일 발표 자료', due: addDays(today, 2), tags: {TaskTag.team});
    await advance(tester);

    await tester.tap(find.byTooltip('날짜'));
    await advance(tester);
    await tester.tap(find.byKey(const Key('month-title')));
    await advance(tester);

    await capture(tester, '10_month_calendar');
    expect(tester.takeException(), isNull);
  });

  testWidgets('01 가져오기 입구 — [촬영] [사진 선택]', (tester) async {
    await launch(tester);
    await tester.tap(find.byIcon(CupertinoIcons.camera_fill));
    await advance(tester);

    expect(find.text('촬영'), findsOneWidget);
    expect(find.text('사진 선택'), findsOneWidget);
    await capture(tester, '01_import_entry');

    expect(tester.takeException(), isNull);
  });
}
