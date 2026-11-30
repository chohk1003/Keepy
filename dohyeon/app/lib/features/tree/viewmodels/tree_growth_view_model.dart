import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/tree_growth.dart';
import '../../../core/repositories/tree_growth_repository.dart';
import '../../task/viewmodels/task_view_model.dart';

final treeGrowthProvider = StreamProvider.autoDispose<TreeGrowth>((ref) {
  final repository = ref.watch(taskRepositoryProvider);
  return repository is TreeGrowthRepository
      ? repository.watchGrowth()
      : Stream.value(const TreeGrowth.empty());
});

final treeGrowthViewModelProvider = Provider<TreeGrowthViewModel>((ref) {
  final repository = ref.watch(taskRepositoryProvider);
  return TreeGrowthViewModel(
    repository is TreeGrowthRepository ? repository : null,
  );
});

class TreeGrowthViewModel {
  const TreeGrowthViewModel(this._repository);

  final TreeGrowthRepository? _repository;

  Future<void> plantNextTree(int treeNumber) async {
    await _repository?.plantNextTree(treeNumber);
  }
}
