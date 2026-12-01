import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keepy/data/repositories.dart';
import 'package:keepy/services/image_cleanup_io.dart';
import 'package:keepy/services/ocr_service.dart';
import 'package:keepy/state/task_store.dart';
import 'package:keepy/ui/ocr/ocr_review_sheet.dart';

void main() {
  test('줄 단위로 나누고 글머리표·빈 줄·중복을 정리한다 (FR-13)', () {
    const text = '''
- 자료구조 3주차 과제
• 팀 프로젝트 회의 준비

1. 알고리즘 복습
2) 알고리즘 복습
☐ 도서관 책 반납
''';
    expect(splitCandidates(text), <String>[
      '자료구조 3주차 과제',
      '팀 프로젝트 회의 준비',
      '알고리즘 복습',
      '도서관 책 반납',
    ]);
  });

  test('100자를 넘는 줄은 100자로 자른다 (CST-03)', () {
    final result = splitCandidates('가' * 130);
    expect(result.single.length, 100);
  });

  test('인식 결과 요약에 줄 수와 처리 시간(초, 소수 둘째 자리)을 적는다 (MP4)', () {
    const scan = OcrScan(<String>['가', '나', '다'], elapsed: Duration(milliseconds: 843));
    expect(scan.summary, '3줄 · 0.84초');
    expect(const OcrScan(<String>['가']).summary, '1줄');
  });

  testWidgets('검토 화면 위쪽에 인식 시간이 보인다 (MP4)', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showOcrReview(context, <String>['자료구조 과제', '회의 준비'],
              elapsed: const Duration(milliseconds: 1250)),
          child: const Text('열기'),
        ),
      ),
    ));
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ocr-meta')), findsOneWidget);
    expect(find.text('온디바이스 인식 · 2줄 · 1.25초'), findsOneWidget);
    expect(find.text('선택한 2개 추가'), findsOneWidget);
  });

  testWidgets('후보마다 기한을 정해 추가한다 (MP4 v0.8.1)', (tester) async {
    List<OcrPick>? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => result = await showOcrReview(
            context,
            <String>['자료구조 과제', '회의 준비'],
            today: DateTime(2026, 11, 30),
          ),
          child: const Text('열기'),
        ),
      ),
    ));
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    expect(find.text('기한'), findsNWidgets(2));

    await tester.tap(find.byKey(const Key('ocr-due-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('내일'));
    await tester.pumpAndSettle();
    expect(find.text('내일'), findsOneWidget); // 첫 후보의 기한 칩

    await tester.tap(find.text('선택한 2개 추가'));
    await tester.pumpAndSettle();
    expect(result!.map((p) => p.title), <String>['자료구조 과제', '회의 준비']);
    expect(result!.first.due, DateTime(2026, 12, 1));
    expect(result!.last.due, isNull);
  });

  test('고른 후보를 후보별 기한으로 추가한다 (MP4 v0.8.1)', () async {
    final store = TaskStore(repository: InMemoryTaskRepository(), clock: () => DateTime(2026, 11, 30, 9));
    await store.load();
    final added = store.addPicked(<({String title, DateTime? due})>[
      (title: '과제', due: DateTime(2026, 12, 3, 17)),
      (title: '  ', due: null), // 빈 제목은 건너뜀
      (title: '회의', due: null),
    ]);
    expect(added.map((t) => t.title), <String>['과제', '회의']);
    expect(added.first.due, DateTime(2026, 12, 3));
    expect(added.last.due, isNull);
  });

  test('image_picker 가 앱 캐시에 남긴 사진 복사본만 지운다 (NFR-05)', () async {
    expect(cacheDirOf('/data/user/0/com.keepy.keepy/cache/scaled_a.jpg')!.path, '/data/user/0/com.keepy.keepy/cache');
    expect(cacheDirOf('/tmp/a.jpg'), isNull);

    final root = await Directory.systemTemp.createTemp('keepy_cache_');
    addTearDown(() => root.delete(recursive: true));
    const uuid = '1a2b3c4d-5e6f-4a7b-8c9d-0e1f2a3b4c5d';
    await File('${root.path}/$uuid-1234.jpg').writeAsString('camera');
    await File('${root.path}/scaled_$uuid-1234.jpg').writeAsString('scaled');
    await Directory('${root.path}/$uuid').create();
    await File('${root.path}/$uuid/memo.jpg').writeAsString('gallery copy');
    await File('${root.path}/notes.json').writeAsString('{}'); // 다른 캐시 — 남아야 함
    await File('${root.path}/photo.jpg').writeAsString('x'); // 이름 규칙이 다른 사진 — 남아야 함

    expect(await sweepPickerCache(root), 3);
    final left = root.listSync().map((e) => e.uri.pathSegments.where((p) => p.isNotEmpty).last).toSet();
    expect(left, <String>{'notes.json', 'photo.jpg'});
  });
}
