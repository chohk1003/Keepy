import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../../models/task.dart';
import '../../models/tree_growth.dart';
import '../../repositories/tree_growth_repository.dart';
import '../../utils/date_helpers.dart';
import 'firestore_tree_growth.dart';

typedef TaskSyncStatus = ({bool fromCache, bool pending, bool rejected});

/// A repository instance belongs to exactly one Firebase user.
class FirestoreTaskRepository implements TreeGrowthRepository {
  FirestoreTaskRepository({
    required String uid,
    required FirebaseAuth auth,
    FirebaseFirestore? firestore,
  }) : _uid = uid,
       _auth = auth,
       _firestore = firestore ?? FirebaseFirestore.instance;

  final String _uid;
  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;
  late final _growth = FirestoreTreeGrowth(_firestore, _uid, _sessionIsCurrent);
  Map<String, Task> _latestTasks = const {};
  final _status = ValueNotifier<TaskSyncStatus>((
    fromCache: true,
    pending: false,
    rejected: false,
  ));
  ValueListenable<TaskSyncStatus> get status => _status;

  bool _disposed = false;
  bool _fromCache = true;
  bool _pendingSnapshot = false;
  bool _rejected = false;
  int _writesInFlight = 0;

  bool _sessionIsCurrent() => !_disposed && _auth.currentUser?.uid == _uid;

  CollectionReference<Map<String, dynamic>> get _collection {
    if (!_sessionIsCurrent()) {
      throw StateError('Firebase session changed.');
    }
    return _firestore.collection('users').doc(_uid).collection('tasks');
  }

  @override
  Stream<List<Task>> watchTasks() =>
      _collection.snapshots(includeMetadataChanges: true).map((snapshot) {
        _fromCache = snapshot.metadata.isFromCache;
        _pendingSnapshot = snapshot.metadata.hasPendingWrites;
        _publishStatus();
        _latestTasks = {
          for (final doc in snapshot.docs)
            doc.id: Task.fromJson(doc.id, doc.data()),
        };
        return _latestTasks.values.toList()..sort(compareTasks);
      });

  void _publishStatus() {
    if (_disposed) return;
    _status.value = (
      fromCache: _fromCache,
      pending: _pendingSnapshot || _writesInFlight > 0,
      rejected: _rejected,
    );
  }

  void dismissWriteError() {
    _rejected = false;
    _publishStatus();
  }

  Future<void> _enqueue(Future<void> Function() dispatch) async {
    // Firestore's write future waits for server acknowledgement, but snapshots
    // already include local changes. Leave it running across offline periods.
    final acknowledgement = dispatch();
    _writesInFlight++;
    _publishStatus();
    unawaited(
      acknowledgement.then<void>(
        (_) => _settleWrite(),
        onError:
            (Object error, StackTrace stack) => _settleWrite(rejected: true),
      ),
    );
  }

  void _settleWrite({bool rejected = false}) {
    _writesInFlight--;
    _rejected = _rejected || rejected;
    _publishStatus();
  }

  @override
  Future<void> addTask(Task task) =>
      _enqueue(() => _collection.doc(task.id).set(task.toJson()));

  // update requires an existing document. An offline edit cannot resurrect a
  // task already deleted by another device.
  @override
  Future<void> updateTask(Task task) =>
      _enqueue(() => _collection.doc(task.id).update(task.toJson()));

  @override
  Future<void> completeTask(Task task) {
    final target = _collection.doc(task.id);
    final date = task.updatedAt;
    final dueToday = isSameDay((_latestTasks[task.id] ?? task).dueAt, date);
    final dueTasks = _latestTasks.values.where(
      (entry) => isSameDay(entry.dueAt, date),
    );
    final observedCompleteIds =
        dueToday &&
                _latestTasks.containsKey(task.id) &&
                dueTasks.every(
                  (entry) => entry.id == task.id || entry.isCompleted,
                )
            ? dueTasks.map((entry) => entry.id).toList()
            : const <String>[];
    final update = {
      'isCompleted': true,
      'updatedAt': date.toIso8601String(),
      'treeCompletedOn': TreeGrowth.dayKey(date),
    };
    return _enqueue(() async {
      if (!_growth.accessDenied) {
        try {
          await _growth.submitCompletion(
            task: target,
            update: update,
            date: date,
            dueToday: dueToday,
            observedCompleteIds: observedCompleteIds,
          );
          return;
        } on FirebaseException catch (error) {
          if (error.code != 'permission-denied') rethrow;
        }
      }
      // Older deployed rules can still accept ordinary task completions.
      if (!_sessionIsCurrent()) throw StateError('Firebase session changed.');
      await target.update(update);
    });
  }

  @override
  Stream<TreeGrowth> watchGrowth() => _growth.watchGrowth();

  @override
  Future<void> plantNextTree(int expectedTreeNumber) =>
      _growth.plantNextTree(expectedTreeNumber);

  @override
  Future<void> deleteTask(String taskId) =>
      _enqueue(() => _collection.doc(taskId).delete());

  void dispose() {
    _disposed = true;
    _status.dispose();
  }
}
