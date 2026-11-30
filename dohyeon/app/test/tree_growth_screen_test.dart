import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keepy_prototype/app/keepy_app.dart';
import 'package:keepy_prototype/core/models/task.dart';
import 'package:keepy_prototype/core/models/tree_growth.dart';
import 'package:keepy_prototype/core/repositories/shared_preferences_task_repository.dart';
import 'package:keepy_prototype/features/task/viewmodels/task_view_model.dart';
import 'package:keepy_prototype/features/tree/views/tree_growth_screen.dart';

import 'shared_preferences_task_repository_test.dart' show FakePreferences;

void main() {
  testWidgets('app opens on tasks and all existing destinations still work', (
    tester,
  ) async {
    final repo = SharedPreferencesTaskRepository(
      preferences: FakePreferences(),
    );
    await TaskViewModel(repo).add(title: '오늘 할 일', dueAt: DateTime.now());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [taskRepositoryProvider.overrideWithValue(repo)],
        child: const KeepyApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Keepy'), findsOneWidget);
    final navigation = find.byType(NavigationBar);
    expect(tester.widget<NavigationBar>(navigation).selectedIndex, 1);

    Future<void> go(String label) async {
      await tester.tap(
        find.descendant(of: navigation, matching: find.text(label)),
      );
      await tester.pumpAndSettle();
    }

    await go('날짜');
    expect(find.text('날짜별 태스크'), findsOneWidget);
    await tester.ensureVisible(find.byType(Checkbox));
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();

    await go('나무');
    expect(find.text('나의 나무'), findsOneWidget);
    expect(find.text('30 / 500 XP'), findsOneWidget);
    expect(find.text('1일'), findsOneWidget);

    await go('OCR');
    expect(find.text('메모에서 태스크 추출'), findsOneWidget);
    await tester.tap(find.text('후보 만들기'));
    await tester.pumpAndSettle();
    final save = find.text('선택한 4개 저장');
    await tester.scrollUntilVisible(
      save,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(save);
    await tester.pumpAndSettle();
    final savedTasks = await tester.runAsync(() => repo.watchTasks().first);
    expect(savedTasks, hasLength(5));

    await go('설정');
    expect(find.widgetWithText(AppBar, '설정'), findsOneWidget);
    await go('태스크');
    expect(find.text('Keepy'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    final closing = repo.dispose();
    await tester.pump();
    await closing;
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));

  testWidgets(
    'growth page displays all five provided images and registers a tree',
    (tester) async {
      final repo = SharedPreferencesTaskRepository(
        preferences: FakePreferences(),
      );
      final model = TaskViewModel(repo);
      final now = DateTime.now();
      final tasks = [
        for (var index = 0; index < 52; index++)
          Task(
            id: 'growth-$index',
            title: '태스크 $index',
            createdAt: now,
            updatedAt: now,
          ),
      ];
      for (final task in tasks) {
        await repo.addTask(task);
      }
      await tester.pumpWidget(
        ProviderScope(
          overrides: [taskRepositoryProvider.overrideWithValue(repo)],
          child: const MaterialApp(home: TreeGrowthScreen()),
        ),
      );
      var completed = 0;
      for (final (xp, stage) in [
        (0, TreeStage.seed),
        (50, TreeStage.sprout),
        (150, TreeStage.sapling),
        (300, TreeStage.mature),
        (520, TreeStage.bloom),
      ]) {
        while (completed < xp ~/ 10) {
          await model.toggle(tasks[completed++]);
        }
        await tester.pumpAndSettle();
        final tree = tester.widget<Image>(find.byKey(ValueKey(stage)));
        expect((tree.image as AssetImage).assetName, stage.asset);
        expect(tester.takeException(), isNull);
      }
      final plant = find.widgetWithText(FilledButton, '정원에 등록하고 새 씨앗 심기');
      await tester.ensureVisible(plant);
      await tester.pumpAndSettle();
      await tester.tap(plant.hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('20 / 500 XP'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('1번째 나무'), 250);
      expect(find.text('1번째 나무'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      final closing = repo.dispose();
      await tester.pump();
      await closing;
    },
  );
}
