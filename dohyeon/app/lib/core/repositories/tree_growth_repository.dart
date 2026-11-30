import '../models/task.dart';
import '../models/tree_growth.dart';
import 'task_repository.dart';

abstract interface class TreeGrowthRepository implements TaskRepository {
  Future<void> completeTask(Task task);
  Stream<TreeGrowth> watchGrowth();
  Future<void> plantNextTree(int expectedTreeNumber);
}
