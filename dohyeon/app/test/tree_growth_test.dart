import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:keepy_prototype/core/models/task.dart';
import 'package:keepy_prototype/core/models/tree_growth.dart';
import 'package:keepy_prototype/core/repositories/shared_preferences_task_repository.dart';
import 'package:keepy_prototype/features/task/viewmodels/task_view_model.dart';

import 'shared_preferences_task_repository_test.dart' show FakePreferences;

void main() {
  final firstDay = DateTime(2026, 11, 1);
  DateTime date(int offset) => DateTime(2026, 11, 1 + offset);

  TreeGrowth taskRewards(int count) {
    var growth = const TreeGrowth.empty();
    for (var i = 0; i < count; i++) {
      growth = growth.recordCompletion(
        date: firstDay,
        firstTaskReward: true,
        allDueComplete: false,
      );
    }
    return growth;
  }

  test('all five stages honor the XP thresholds', () {
    for (final (tasks, stage) in [
      (0, TreeStage.seed),
      (4, TreeStage.seed),
      (5, TreeStage.sprout),
      (14, TreeStage.sprout),
      (15, TreeStage.sapling),
      (29, TreeStage.sapling),
      (30, TreeStage.mature),
      (49, TreeStage.mature),
      (50, TreeStage.bloom),
    ]) {
      final growth = taskRewards(tasks);
      expect(growth.stage, stage);
      expect(
        growth.xpToNextStage,
        (stage.next?.requiredXp ?? 500) - tasks * 10,
      );
    }
  });

  test('daily and streak rewards are unique, and 7 days unlock decoration', () {
    var growth = const TreeGrowth.empty();
    TreeGrowth complete(int offset) => growth.recordCompletion(
      date: date(offset),
      firstTaskReward: false,
      allDueComplete: true,
    );
    for (var offset = 0; offset < 7; offset++) {
      growth = complete(offset);
      expect(complete(offset), same(growth));
      expect(growth.decorationUnlocked, offset == 6);
    }
    expect(growth.totalXp, 7 * 20 + 30);
    expect(growth.earnedOn(date(2)), 50);
    expect(growth.streakOn(date(7)), 7);
    expect(growth.streakOn(date(8)), 0);
    for (var offset = 8; offset < 11; offset++) {
      growth = complete(offset);
    }
    expect(growth.streakOn(date(10)), 3);
    expect(growth.streakRewardDays, hasLength(2));
    expect(growth.totalXp, 10 * 20 + 2 * 30);
    expect(growth.decorationUnlocked, isTrue);
  });

  test(
    'late daily records fill a gap without re-awarding an existing streak',
    () {
      var growth = const TreeGrowth.empty();
      for (final offset in [0, 1, 2, 4, 5, 6, 3]) {
        growth = growth.recordCompletion(
          date: date(offset),
          firstTaskReward: false,
          allDueComplete: true,
        );
        if (offset == 6) expect(growth.streakRewardDays, hasLength(2));
      }
      expect(growth.streakOn(date(6)), 7);
      expect(growth.streakRewardDays, hasLength(2));
      expect(growth.earnedOn(date(3)), 20);
      expect(growth.decorationUnlocked, isTrue);
    },
  );

  test(
    'garden registration is bound to the current tree and preserves overflow',
    () {
      final bloomed = taskRewards(106);
      expect(bloomed.currentXp, 500);
      expect(bloomed.overflowXp, 560);
      final first = bloomed.plantNextTree(1);
      expect(first.plantNextTree(1), same(first));
      expect(first.gardenSize, 1);
      expect(first.currentXp, 500);
      final second = first.plantNextTree(2);
      expect(second.gardenSize, 2);
      expect(second.totalXp, 1060);
      expect(second.currentXp, 60);
      expect(second.stage, TreeStage.sprout);
      expect(TreeGrowth.fromJson(second.toJson()).toJson(), second.toJson());
    },
  );

  test(
    'legacy tasks load with a seed; deletion and restart retain earned XP',
    () async {
      final prefs = FakePreferences();
      final legacyTask = Task(
        id: 'legacy',
        title: '기존 태스크',
        dueAt: firstDay,
        createdAt: firstDay,
        updatedAt: firstDay,
      );
      prefs.data[SharedPreferencesTaskRepository.storageKey] = jsonEncode([
        {'id': legacyTask.id, ...legacyTask.toJson()},
      ]);
      final repo = SharedPreferencesTaskRepository(preferences: prefs);
      addTearDown(repo.dispose);
      expect((await repo.watchTasks().first).single.id, 'legacy');
      expect((await repo.watchGrowth().first).stage, TreeStage.seed);

      final completed = legacyTask.copyWith(isCompleted: true);
      await repo.completeTask(completed);
      expect((await repo.watchGrowth().first).earnedOn(firstDay), 30);
      await repo.updateTask(legacyTask);
      await Future.wait([
        repo.completeTask(completed),
        repo.completeTask(completed),
      ]);
      expect((await repo.watchGrowth().first).totalXp, 30);
      await TaskViewModel(repo).delete(legacyTask.id);

      final restored = SharedPreferencesTaskRepository(preferences: prefs);
      addTearDown(restored.dispose);
      expect(await restored.watchTasks().first, isEmpty);
      final growth = await restored.watchGrowth().first;
      expect(growth.totalXp, 30);
      expect(growth.completedDays, {TreeGrowth.dayKey(firstDay)});
    },
  );

  test('only nonempty due dates can earn the daily reward', () async {
    final prefs = FakePreferences();
    final repo = SharedPreferencesTaskRepository(preferences: prefs);
    addTearDown(repo.dispose);
    final task = Task(
      id: 'no-due-date',
      title: '마감일 없는 태스크',
      createdAt: firstDay,
      updatedAt: firstDay,
    );
    expect(TreeGrowth.allDueTasksComplete([], firstDay), isFalse);
    await repo.addTask(task);
    await repo.completeTask(task.copyWith(isCompleted: true));
    expect((await repo.watchGrowth().first).totalXp, 10);
    expect((await repo.watchGrowth().first).completedDays, isEmpty);
  });

  test(
    'concurrent garden registration and restart preserve one tree',
    () async {
      final prefs = FakePreferences();
      final repo = SharedPreferencesTaskRepository(preferences: prefs);
      addTearDown(repo.dispose);
      for (var index = 0; index < 52; index++) {
        final task = Task(
          id: 'garden-$index',
          title: '태스크 $index',
          createdAt: firstDay,
          updatedAt: firstDay,
        );
        await repo.addTask(task);
        await repo.completeTask(task.copyWith(isCompleted: true));
      }
      await Future.wait([repo.plantNextTree(1), repo.plantNextTree(1)]);

      final restored = SharedPreferencesTaskRepository(preferences: prefs);
      addTearDown(restored.dispose);
      final growth = await restored.watchGrowth().first;
      expect(growth.gardenSize, 1);
      expect(growth.totalXp, 520);
      expect(growth.currentXp, 20);
    },
  );

  test('a failed local write changes neither the task nor growth', () async {
    final prefs = FakePreferences();
    final repo = SharedPreferencesTaskRepository(preferences: prefs);
    addTearDown(repo.dispose);
    await TaskViewModel(repo).add(title: '태스크');
    final task = (await repo.watchTasks().first).single;
    prefs.fail = true;
    await expectLater(TaskViewModel(repo).toggle(task), throwsStateError);
    expect((await repo.watchTasks().first).single.isCompleted, isFalse);
    expect((await repo.watchGrowth().first).totalXp, 0);
    prefs.fail = false;
    await TaskViewModel(repo).toggle(task);
    expect((await repo.watchGrowth().first).totalXp, 10);
  });
}
