/// F-116 설정 화면 '타이머' 묶음 아래 '수면' 묶음 — 줄 둘.
/// `헬스 커넥트 연결`(오른쪽 `연결됨`/`연결 안 됨`(누르면 권한 요청)/`쓸 수 없음`(누르면 안내)) ·
/// `수면 목표`(오른쪽 `7시간`/`7시간 30분`, 누르면 4시간~10시간 30분 고르기 창).
library;

import 'package:flutter/material.dart';

import 'sleep.dart';
import 'sleep_store.dart';

class SleepSettingsSection extends StatelessWidget {
  const SleepSettingsSection({super.key, required this.store});
  final SleepStore store;

  static void _say(BuildContext context, String text) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _tapLink(BuildContext context) async {
    if (store.link == SleepLink.unavailable) {
      _say(context, sleepUnavailableText);
      return;
    }
    final refused = await store.requestPermission();
    if (refused != null && context.mounted) _say(context, refused);
  }

  Future<void> _tapGoal(BuildContext context) async {
    final picked = await showDialog<int>(context: context, builder: (_) => _GoalDialog(current: store.goal));
    if (picked == null || !context.mounted) return;
    final refused = store.setGoal(picked);
    if (refused != null) _say(context, refused);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      const Divider(height: 32),
      Text('수면', style: theme.textTheme.titleMedium),
      ListenableBuilder(
        listenable: store,
        builder: (context, _) => Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            key: const ValueKey('sleep-link-tile'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.watch_outlined),
            title: const Text('헬스 커넥트 연결'),
            trailing: Text(store.link.label, key: const ValueKey('sleep-link-state')),
            // 연결됨이면 누를 일이 없다(권한 끄기는 헬스 커넥트 설정에서).
            onTap: store.link == SleepLink.connected ? null : () => _tapLink(context),
          ),
          ListTile(
            key: const ValueKey('sleep-goal-tile'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.bedtime_outlined),
            title: const Text('수면 목표'),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(sleepDurationText(store.goal), key: const ValueKey('sleep-goal-state')),
              const Icon(Icons.chevron_right),
            ]),
            onTap: () => _tapGoal(context),
          ),
        ]),
      ),
    ]);
  }
}

/// 목표 고르기 창 — 4시간~10시간 30분, 30분 간격. 지금 목표에 ✓.
class _GoalDialog extends StatelessWidget {
  const _GoalDialog({required this.current});
  final int current;

  @override
  Widget build(BuildContext context) {
    return SimpleDialog(title: const Text('수면 목표'), children: [
      for (final g in sleepGoalChoices)
        SimpleDialogOption(
          key: ValueKey('sleep-goal-$g'),
          onPressed: () => Navigator.of(context).pop(g),
          child: Row(children: [
            Expanded(child: Text(sleepDurationText(g))),
            if (g == current) const Icon(Icons.check, size: 20),
          ]),
        ),
    ]);
  }
}
