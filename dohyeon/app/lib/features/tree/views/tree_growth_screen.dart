import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/tree_growth.dart';
import '../../../core/widgets/empty_state.dart';
import '../viewmodels/tree_growth_view_model.dart';

class TreeGrowthScreen extends ConsumerStatefulWidget {
  const TreeGrowthScreen({super.key});

  @override
  ConsumerState<TreeGrowthScreen> createState() => _TreeGrowthScreenState();
}

class _TreeGrowthScreenState extends ConsumerState<TreeGrowthScreen>
    with WidgetsBindingObserver {
  DateTime _today = DateTime.now();
  Timer? _midnight;
  bool _planting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleMidnight();
  }

  void _scheduleMidnight() {
    _midnight?.cancel();
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    _midnight = Timer(tomorrow.difference(now), _refreshDate);
  }

  void _refreshDate() {
    if (!mounted) return;
    setState(() => _today = DateTime.now());
    _scheduleMidnight();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshDate();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _midnight?.cancel();
    super.dispose();
  }

  Future<void> _plantNextTree(int treeNumber) async {
    setState(() => _planting = true);
    try {
      await ref.read(treeGrowthViewModelProvider).plantNextTree(treeNumber);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('정원에 등록하지 못했습니다. 연결을 확인하고 다시 시도해 주세요.')),
        );
      }
    } finally {
      if (mounted) setState(() => _planting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final data = ref.watch(treeGrowthProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('나의 나무')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 800),
          child: data.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error:
                (_, _) => Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const EmptyState(
                        message: '나무 성장 정보를 불러오지 못했습니다.',
                        icon: Icons.error_outline,
                      ),
                      TextButton(
                        onPressed: () => ref.invalidate(treeGrowthProvider),
                        child: const Text('다시 시도'),
                      ),
                    ],
                  ),
                ),
            data:
                (growth) => CustomScrollView(
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
                      sliver: SliverList.list(
                        children: [
                          _GrowthCard(
                            growth: growth,
                            planting: _planting,
                            onPlant: () => _plantNextTree(growth.treeNumber),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: _Statistic(
                                  label: '오늘 획득한 경험치',
                                  value: '${growth.earnedOn(_today)} XP',
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _Statistic(
                                  label: '연속 완료',
                                  value: '${growth.streakOn(_today)}일',
                                ),
                              ),
                            ],
                          ),
                          if (growth.decorationUnlocked)
                            Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: Text(
                                '특별 장식 해금',
                                style: textTheme.labelLarge?.copyWith(
                                  color: scheme.primary,
                                ),
                              ),
                            ),
                          const SizedBox(height: 22),
                          Text('나의 정원', style: textTheme.titleLarge),
                          if (growth.gardenSize == 0) ...[
                            const SizedBox(height: 12),
                            const EmptyState(
                              message: '개화한 나무를 정원에 등록할 수 있어요.',
                              icon: Icons.park_outlined,
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (growth.gardenSize > 0)
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
                        sliver: SliverGrid.builder(
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 152,
                                mainAxisExtent: 128,
                                crossAxisSpacing: 8,
                                mainAxisSpacing: 8,
                              ),
                          itemCount: growth.gardenSize,
                          itemBuilder:
                              (context, index) => Card(
                                elevation: 0,
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Image.asset(
                                      TreeStage.bloom.asset,
                                      width: 78,
                                      height: 78,
                                      excludeFromSemantics: true,
                                    ),
                                    Text('${index + 1}번째 나무'),
                                  ],
                                ),
                              ),
                        ),
                      ),
                  ],
                ),
          ),
        ),
      ),
    );
  }
}

class _GrowthCard extends StatelessWidget {
  const _GrowthCard({
    required this.growth,
    required this.planting,
    required this.onPlant,
  });

  final TreeGrowth growth;
  final bool planting;
  final VoidCallback onPlant;

  @override
  Widget build(BuildContext context) {
    final stage = growth.stage;
    final theme = Theme.of(context);
    final nextStage = stage.next;
    return Card(
      elevation: 0,
      color: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${stage.number}단계 · ${stage.label}',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 260),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 400),
                    layoutBuilder:
                        (current, previous) => Stack(
                          fit: StackFit.expand,
                          alignment: Alignment.bottomCenter,
                          children: [...previous, if (current != null) current],
                        ),
                    child: Image.asset(
                      stage.asset,
                      key: ValueKey(stage),
                      fit: BoxFit.contain,
                      alignment: Alignment.bottomCenter,
                      excludeFromSemantics: true,
                    ),
                  ),
                ),
              ),
            ),
            Text(
              '${growth.currentXp} / ${TreeGrowth.maxXp} XP',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: growth.currentXp / TreeGrowth.maxXp,
              minHeight: 8,
              borderRadius: BorderRadius.circular(8),
              semanticsLabel: '나무 성장 진행도',
            ),
            const SizedBox(height: 8),
            Text(
              nextStage == null
                  ? '성장 완료'
                  : '${nextStage.label}까지 ${growth.xpToNextStage} XP',
            ),
            if (nextStage == null) ...[
              if (growth.overflowXp > 0)
                Text('다음 나무에 ${growth.overflowXp} XP가 이어져요.'),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: planting ? null : onPlant,
                child: Text(planting ? '등록 중…' : '정원에 등록하고 새 씨앗 심기'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Statistic extends StatelessWidget {
  const _Statistic({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      color: theme.colorScheme.surface,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: theme.textTheme.labelMedium),
            Text(value, style: theme.textTheme.titleMedium),
          ],
        ),
      ),
    );
  }
}
