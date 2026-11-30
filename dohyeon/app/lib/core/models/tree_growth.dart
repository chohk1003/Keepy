import 'dart:math';

import '../utils/date_helpers.dart';
import 'task.dart';

enum TreeStage {
  seed(1, '씨앗', 0),
  sprout(2, '새싹', 50),
  sapling(3, '묘목', 150),
  mature(4, '성목', 300),
  bloom(5, '개화', 500);

  const TreeStage(this.number, this.label, this.requiredXp);

  final int number;
  final String label;
  final int requiredXp;

  String get asset => 'assets/tree_stage_$number.png';
  TreeStage? get next =>
      this == TreeStage.bloom ? null : TreeStage.values[index + 1];
}

class TreeGrowth {
  const TreeGrowth.empty()
    : totalXp = 0,
      gardenSize = 0,
      xpByDay = const {},
      completedDays = const {},
      streakRewardDays = const {},
      decorationUnlocked = false;

  const TreeGrowth._({
    required this.totalXp,
    required this.gardenSize,
    required this.xpByDay,
    required this.completedDays,
    required this.streakRewardDays,
    required this.decorationUnlocked,
  });

  static const maxXp = 500;
  static const taskXp = 10;
  static const dailyXp = 20;
  static const streakXp = 30;

  final int totalXp;
  final int gardenSize;
  final Map<String, int> xpByDay;
  final Set<String> completedDays;
  final Set<String> streakRewardDays;
  final bool decorationUnlocked;

  int get treeNumber => gardenSize + 1;
  int get currentXp => min(maxXp, totalXp - gardenSize * maxXp);
  int get overflowXp => totalXp - gardenSize * maxXp - currentXp;
  TreeStage get stage =>
      TreeStage.values.lastWhere((stage) => currentXp >= stage.requiredXp);
  int get xpToNextStage => (stage.next?.requiredXp ?? maxXp) - currentXp;

  static DateTime day(DateTime date) =>
      DateTime.utc(date.year, date.month, date.day);
  static String dayKey(DateTime date) => formatDate(date).replaceAll('.', '-');

  int earnedOn(DateTime date) => xpByDay[dayKey(date)] ?? 0;

  int streakOn(DateTime date) {
    var cursor = day(date);
    // Yesterday's streak stays active while today's tasks are still open.
    if (!completedDays.contains(dayKey(cursor))) {
      cursor = cursor.subtract(const Duration(days: 1));
    }
    var length = 0;
    while (completedDays.contains(dayKey(cursor))) {
      length++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return length;
  }

  static bool allDueTasksComplete(Iterable<Task> tasks, DateTime date) {
    final due = tasks.where((task) => isSameDay(task.dueAt, date));
    return due.isNotEmpty && due.every((task) => task.isCompleted);
  }

  TreeGrowth recordCompletion({
    required DateTime date,
    required bool firstTaskReward,
    required bool allDueComplete,
  }) {
    final key = dayKey(date);
    var earned = firstTaskReward ? taskXp : 0;
    var unlocked = decorationUnlocked;
    final days = {...completedDays};
    final streakRewards = {...streakRewardDays};
    if (allDueComplete && days.add(key)) {
      earned += dailyXp;
      // Scan both directions because an offline date can arrive out of order.
      const oneDay = Duration(days: 1);
      final run = {key};
      for (
        var cursor = day(date).subtract(oneDay);
        days.contains(dayKey(cursor));
        cursor = cursor.subtract(oneDay)
      ) {
        run.add(dayKey(cursor));
      }
      for (
        var cursor = day(date).add(oneDay);
        days.contains(dayKey(cursor));
        cursor = cursor.add(oneDay)
      ) {
        run.add(dayKey(cursor));
      }
      if (run.length >= 3 && !run.any(streakRewards.contains)) {
        streakRewards.add(key);
        earned += streakXp;
      }
      unlocked = unlocked || run.length >= 7;
    }
    if (earned == 0) return this;
    return TreeGrowth._(
      totalXp: totalXp + earned,
      gardenSize: gardenSize,
      xpByDay: Map.unmodifiable({...xpByDay, key: earnedOn(date) + earned}),
      completedDays: Set.unmodifiable(days),
      streakRewardDays: Set.unmodifiable(streakRewards),
      decorationUnlocked: unlocked,
    );
  }

  TreeGrowth plantNextTree(int expectedTreeNumber) {
    if (expectedTreeNumber != treeNumber || currentXp < maxXp) return this;
    return TreeGrowth._(
      totalXp: totalXp,
      gardenSize: gardenSize + 1,
      xpByDay: xpByDay,
      completedDays: completedDays,
      streakRewardDays: streakRewardDays,
      decorationUnlocked: decorationUnlocked,
    );
  }

  Map<String, dynamic> toJson() => {
    'totalXp': totalXp,
    // Each registration is represented by its stable ordinal, 1..gardenSize.
    'gardenSize': gardenSize,
    'xpByDay': xpByDay,
    'completedDays': completedDays.toList(),
    'streakRewardDays': streakRewardDays.toList(),
    'decorationUnlocked': decorationUnlocked,
  };

  factory TreeGrowth.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const TreeGrowth.empty();
    return TreeGrowth._(
      totalXp: json['totalXp'] as int,
      gardenSize: json['gardenSize'] as int,
      xpByDay: Map.unmodifiable(
        (json['xpByDay'] as Map<String, dynamic>).cast<String, int>(),
      ),
      completedDays: Set.unmodifiable(
        (json['completedDays'] as List<dynamic>).cast<String>(),
      ),
      streakRewardDays: Set.unmodifiable(
        (json['streakRewardDays'] as List<dynamic>).cast<String>(),
      ),
      decorationUnlocked: json['decorationUnlocked'] as bool,
    );
  }
}
