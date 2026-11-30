import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/task.dart';
import '../models/tree_growth.dart';
import '../utils/date_helpers.dart';
import 'tree_growth_repository.dart';

/// MP2 local storage. The existing TaskRepository contract stays unchanged.
/// Queue/backup ideas reviewed in 서윤's TaskStore/LocalTaskRepository;
/// implemented here so every caller shares the same persistence guarantees.
class SharedPreferencesTaskRepository implements TreeGrowthRepository {
  SharedPreferencesTaskRepository({SharedPreferencesAsync? preferences})
    : _preferences = preferences ?? SharedPreferencesAsync();

  static const storageKey = 'keepy.dohyeon.tasks.v1';
  static const backupKey = '$storageKey.corrupt';
  final SharedPreferencesAsync _preferences;
  final _changes = StreamController<_LocalData>.broadcast();
  _LocalData _data = const _LocalData();
  Future<void>? _loading;
  Future<void> _pending = Future<void>.value();
  bool _disposed = false;

  Future<void> _ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    final raw = await _preferences.getString(storageKey);
    if (raw == null) return;
    try {
      final decoded = jsonDecode(raw);
      // MP1–MP4 saved a bare list. The v2 envelope commits the task and its
      // rewards in one write, while keeping paid task IDs after task deletion.
      final envelope =
          decoded is Map<String, dynamic> && decoded['version'] == 2
              ? decoded
              : null;
      final items = envelope == null ? decoded : envelope['tasks'];
      if (items is! List) throw const FormatException('Expected a task list');
      final loaded = <String, Task>{};
      for (final item in items) {
        if (item is! Map<String, dynamic> ||
            item['id'] is! String ||
            (item['id'] as String).isEmpty ||
            item['title'] is! String ||
            (item['title'] as String).trim().isEmpty ||
            item['isCompleted'] is! bool ||
            !TaskPriority.values.any((p) => p.name == item['priority'])) {
          throw const FormatException('Invalid task');
        }
        for (final field in ['createdAt', 'updatedAt', 'dueAt']) {
          if (field == 'dueAt' && item[field] == null) continue;
          if (item[field] is! String ||
              DateTime.tryParse(item[field]) == null) {
            throw FormatException('Invalid $field');
          }
        }
        final task = Task.fromJson(item['id'] as String, item);
        if (loaded.containsKey(task.id)) {
          throw const FormatException('Duplicate task ID');
        }
        loaded[task.id] = task;
      }
      _data = _LocalData(
        tasks: loaded,
        growth: TreeGrowth.fromJson(
          envelope?['growth'] as Map<String, dynamic>?,
        ),
        rewardedTaskIds:
            envelope == null
                ? const {}
                : Set.unmodifiable(
                  (envelope['rewardedTaskIds'] as List<dynamic>).cast<String>(),
                ),
      );
    } catch (_) {
      // Keep the original too; never silently replace damaged data with [].
      await _preferences.setString(backupKey, raw);
      throw const FormatException('저장 데이터가 손상되었습니다. 원본과 백업을 보존했습니다.');
    }
  }

  @override
  Stream<List<Task>> watchTasks() => _watchData().map(
    (data) => List.unmodifiable(data.tasks.values.toList()..sort(compareTasks)),
  );

  @override
  Stream<TreeGrowth> watchGrowth() =>
      _watchData().map((data) => data.growth).distinct();

  Stream<_LocalData> _watchData() => Stream.multi((controller) {
    if (_disposed) {
      controller.close();
      return;
    }
    // Subscribe before loading/snapshotting so no intervening write is lost.
    final subscription = _changes.stream.listen(
      controller.add,
      onError: controller.addError,
      onDone: controller.close,
    );
    controller.onCancel = subscription.cancel;
    _ensureLoaded().then(
      (_) {
        if (!_disposed) controller.add(_data);
      },
      onError: (Object error, StackTrace stack) {
        controller.addError(error, stack);
      },
    );
  });

  Future<void> _write(_LocalData Function(_LocalData) change) {
    if (_disposed) return Future.error(StateError('Repository is disposed'));
    final operation = _pending.then((_) async {
      await _ensureLoaded();
      final next = change(_data);
      if (identical(next, _data)) return;
      final raw = jsonEncode({
        'version': 2,
        'tasks': [
          for (final task in next.tasks.values)
            {'id': task.id, ...task.toJson()},
        ],
        'growth': next.growth.toJson(),
        'rewardedTaskIds': next.rewardedTaskIds.toList(),
      });
      await _preferences.setString(storageKey, raw);
      // A failed write must not appear successful in the UI.
      _data = next;
      _changes.add(next);
    });
    // Recover the queue, while returning the failure to this operation's caller.
    _pending = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return operation;
  }

  Future<void> _writeTasks(void Function(Map<String, Task>) change) =>
      _write((data) {
        final tasks = Map<String, Task>.of(data.tasks);
        change(tasks);
        return data.copyWith(tasks: tasks);
      });

  @override
  Future<void> addTask(Task task) => _writeTasks((tasks) {
    if (tasks.containsKey(task.id)) {
      throw StateError('Duplicate task: ${task.id}');
    }
    tasks[task.id] = task;
  });

  @override
  Future<void> updateTask(Task task) => _writeTasks((tasks) {
    if (!tasks.containsKey(task.id)) {
      throw StateError('Task does not exist: ${task.id}');
    }
    tasks[task.id] = task;
  });

  @override
  Future<void> deleteTask(String taskId) =>
      _writeTasks((tasks) => tasks.remove(taskId));

  @override
  Future<void> completeTask(Task task) => _write((data) {
    final current = data.tasks[task.id];
    if (current == null) throw StateError('Task does not exist: ${task.id}');
    if (current.isCompleted) return data;
    final tasks = {
      ...data.tasks,
      task.id: current.copyWith(isCompleted: true, updatedAt: task.updatedAt),
    };
    final rewarded = {...data.rewardedTaskIds};
    final growth = data.growth.recordCompletion(
      date: task.updatedAt,
      firstTaskReward: rewarded.add(task.id),
      allDueComplete:
          isSameDay(current.dueAt, task.updatedAt) &&
          TreeGrowth.allDueTasksComplete(tasks.values, task.updatedAt),
    );
    return data.copyWith(
      tasks: tasks,
      growth: growth,
      rewardedTaskIds: rewarded,
    );
  });

  @override
  Future<void> plantNextTree(int expectedTreeNumber) => _write((data) {
    final growth = data.growth.plantNextTree(expectedTreeNumber);
    return identical(growth, data.growth)
        ? data
        : data.copyWith(growth: growth);
  });

  Future<void> dispose() async {
    _disposed = true;
    await _pending;
    await _changes.close();
  }
}

class _LocalData {
  const _LocalData({
    this.tasks = const {},
    this.growth = const TreeGrowth.empty(),
    this.rewardedTaskIds = const {},
  });

  final Map<String, Task> tasks;
  final TreeGrowth growth;
  final Set<String> rewardedTaskIds;

  _LocalData copyWith({
    Map<String, Task>? tasks,
    TreeGrowth? growth,
    Set<String>? rewardedTaskIds,
  }) => _LocalData(
    tasks: tasks ?? this.tasks,
    growth: growth ?? this.growth,
    rewardedTaskIds: rewardedTaskIds ?? this.rewardedTaskIds,
  );
}
