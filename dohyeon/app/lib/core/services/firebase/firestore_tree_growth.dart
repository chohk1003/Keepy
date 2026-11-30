import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../../models/task.dart';
import '../../models/tree_growth.dart';

/// Completions upload with the task write, even after an offline restart.
/// A server transaction consumes each event and records each reward once.
class FirestoreTreeGrowth {
  FirestoreTreeGrowth(this._firestore, String uid, this._sessionIsCurrent)
    : _user = _firestore.collection('users').doc(uid);

  final FirebaseFirestore _firestore;
  final DocumentReference<Map<String, dynamic>> _user;
  final bool Function() _sessionIsCurrent;

  bool _accessDenied = false;
  bool get accessDenied => _accessDenied;

  DocumentReference<Map<String, dynamic>> get _state =>
      _user.collection('treeGrowth').doc('state');
  CollectionReference<Map<String, dynamic>> get _events =>
      _user.collection('treeGrowthEvents');
  CollectionReference<Map<String, dynamic>> get _taskRewards =>
      _user.collection('treeTaskRewards');

  Future<void> submitCompletion({
    required DocumentReference<Map<String, dynamic>> task,
    required Map<String, dynamic> update,
    required DateTime date,
    required bool dueToday,
    required List<String> observedCompleteIds,
  }) {
    final batch = _firestore.batch();
    batch.update(task, update);
    batch.set(_events.doc(), {
      'taskId': task.id,
      'day': TreeGrowth.dayKey(date),
      'dueToday': dueToday,
      'observedAt': date.toIso8601String(),
      'observedCompleteIds': observedCompleteIds,
      'committedAt': FieldValue.serverTimestamp(),
    });
    return batch.commit();
  }

  Stream<TreeGrowth> watchGrowth() => Stream.multi((controller) {
    QuerySnapshot<Map<String, dynamic>>? queued;
    Timer? retry;
    var processing = false;
    var cancelled = false;
    var hasServerSnapshot = false;

    void reportError(Object error, StackTrace stack) {
      if (cancelled) return;
      if (error is FirebaseException && error.code == 'permission-denied') {
        _accessDenied = true;
      }
      controller.addError(error, stack);
    }

    Future<void> drain() async {
      final snapshot = queued;
      if (processing || cancelled || snapshot == null || !_sessionIsCurrent()) {
        return;
      }
      queued = null;
      processing = true;
      try {
        for (final event in snapshot.docs) {
          if (cancelled || !_sessionIsCurrent()) return;
          if (!event.metadata.hasPendingWrites) await _consume(event);
        }
      } on FirebaseException catch (error, stack) {
        if (cancelled || !_sessionIsCurrent()) return;
        switch (error.code) {
          case 'unavailable':
          case 'deadline-exceeded':
          case 'aborted':
          case 'cancelled':
            if (hasServerSnapshot) {
              queued ??= snapshot;
              retry = Timer(
                const Duration(seconds: 3),
                () => unawaited(drain()),
              );
            }
          default:
            reportError(error, stack);
        }
      } catch (error, stack) {
        reportError(error, stack);
      } finally {
        processing = false;
        if (!cancelled && queued != null && retry?.isActive != true) {
          unawaited(drain());
        }
      }
    }

    final states = _state
        .snapshots(includeMetadataChanges: true)
        .map((snapshot) => TreeGrowth.fromJson(snapshot.data()))
        .listen(controller.add, onError: reportError);
    final events = _events
        .orderBy('committedAt')
        .snapshots(includeMetadataChanges: true)
        .listen((snapshot) {
          hasServerSnapshot = !snapshot.metadata.isFromCache;
          if (!hasServerSnapshot) {
            queued = null;
            retry?.cancel();
            return;
          }
          _accessDenied = false;
          queued = snapshot;
          retry?.cancel();
          unawaited(drain());
        }, onError: reportError);
    controller.onCancel = () async {
      cancelled = true;
      retry?.cancel();
      await Future.wait([states.cancel(), events.cancel()]);
    };
  });

  Future<void> _consume(
    QueryDocumentSnapshot<Map<String, dynamic>> event,
  ) async {
    final data = event.data();
    final date = DateTime.parse(data['day'] as String);
    final taskReward = _taskRewards.doc(data['taskId'] as String);
    final allDueComplete =
        data['dueToday'] == true &&
        await _serverDayComplete(
          date,
          DateTime.parse(data['observedAt'] as String),
          (data['observedCompleteIds'] as List<dynamic>).cast<String>().toSet(),
        );

    await _firestore.runTransaction<void>((transaction) async {
      if (!_sessionIsCurrent()) return;
      if (!(await transaction.get(event.reference)).exists) return;
      final existing = await transaction.get(_state);
      final reward = await transaction.get(taskReward);
      if (!_sessionIsCurrent()) return;
      final before = TreeGrowth.fromJson(existing.data());
      final after = before.recordCompletion(
        date: date,
        firstTaskReward: !reward.exists,
        allDueComplete: allDueComplete,
      );
      if (!reward.exists) {
        transaction.set(taskReward, {'day': TreeGrowth.dayKey(date)});
      }
      if (!identical(before, after)) transaction.set(_state, after.toJson());
      transaction.delete(event.reference);
    });
  }

  Future<bool> _serverDayComplete(
    DateTime date,
    DateTime observedAt,
    Set<String> observedCompleteIds,
  ) async {
    final key = TreeGrowth.dayKey(date);
    final snapshot = await _user
        .collection('tasks')
        .where('dueAt', isGreaterThanOrEqualTo: key)
        .where('dueAt', isLessThan: '${key}U')
        .get(const GetOptions(source: Source.server));
    if (snapshot.metadata.hasPendingWrites) {
      throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
    }
    // The current server view can catch different devices completing parts of
    // the same day. The earlier observation survives later undo or deletion,
    // but cannot cover a previously existing, incomplete task it omitted.
    final outstanding = <Task>[];
    for (final doc in snapshot.docs) {
      final data = doc.data();
      final task = Task.fromJson(doc.id, data);
      final completedOn = data['treeCompletedOn'] as String?;
      if (!task.isCompleted ||
          (completedOn != null && completedOn.compareTo(key) > 0)) {
        outstanding.add(task);
      }
    }
    if (snapshot.docs.isNotEmpty && outstanding.isEmpty) return true;
    return observedCompleteIds.isNotEmpty &&
        outstanding.every(
          (task) =>
              task.createdAt.isAfter(observedAt) ||
              (observedCompleteIds.contains(task.id) &&
                  task.updatedAt.isAfter(observedAt)),
        );
  }

  Future<void> plantNextTree(int expectedTreeNumber) =>
      _firestore.runTransaction<void>((transaction) async {
        if (!_sessionIsCurrent()) throw StateError('Firebase session changed.');
        final saved = await transaction.get(_state);
        if (!_sessionIsCurrent()) throw StateError('Firebase session changed.');
        final before = TreeGrowth.fromJson(saved.data());
        final after = before.plantNextTree(expectedTreeNumber);
        if (!identical(before, after)) transaction.set(_state, after.toJson());
      });
}
