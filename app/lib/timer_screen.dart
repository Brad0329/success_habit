/// F-115 타이머 설정 화면 — 설정의 '타이머' 묶음 줄([TimerSettingsSection], 오른쪽 `3개`/`없음`) →
/// '타이머 만들기' 화면([TimerScreen]: 줄마다 `⏱ 5분 00초`(만든 순서) · 줄을 누르면 편집 창(분·초, [삭제]·[확인]) · 맨 아래 [+ 타이머 추가]).
/// 전체 화면 알림(안드로이드 14+)이 꺼져 있으면 화면 위에 안내 한 줄 + [설정 열기]. 계획 화면 버튼 줄은 `timer_bar.dart`.
library;

import 'package:flutter/material.dart';

import 'log.dart';
import 'timer_settings.dart';

/// 타이머 줄 글 — 300 → `⏱ 5분 00초`.
String timerRowText(int seconds) => '⏱ ${seconds ~/ 60}분 ${(seconds % 60).toString().padLeft(2, '0')}초';

const timerFullScreenOffText = '잠금 화면에 해제 화면을 띄우려면 전체 화면 알림을 허용하세요';

/// 새 타이머의 처음 값(5분 00초).
const timerFreshSeconds = 5 * 60;

/// 설정 화면 '알림' 묶음 아래 '타이머' 묶음 — '타이머 만들기' 줄 하나.
class TimerSettingsSection extends StatelessWidget {
  const TimerSettingsSection({super.key, required this.store});
  final TimerStore store;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      const Divider(height: 32),
      Text('타이머', style: theme.textTheme.titleMedium),
      ListenableBuilder(
        listenable: store,
        builder: (context, _) => ListTile(
          key: const ValueKey('timer-tile'),
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.timer_outlined),
          title: const Text('타이머 만들기'),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(
                store.broken
                    ? '읽지 못함'
                    : store.timers.isEmpty
                        ? '없음'
                        : '${store.timers.length}개',
                key: const ValueKey('timer-tile-state')),
            const Icon(Icons.chevron_right),
          ]),
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TimerScreen(store: store))),
        ),
      ),
    ]);
  }
}

class TimerScreen extends StatefulWidget {
  const TimerScreen({super.key, required this.store});
  final TimerStore store;

  @override
  State<TimerScreen> createState() => _TimerScreenState();
}

class _TimerScreenState extends State<TimerScreen> with WidgetsBindingObserver {
  String? _note;
  bool? _fullScreen; // 전체 화면 알림 허용 — 모르면 null(안내 줄 없음)

  TimerStore get s => widget.store;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkFullScreen();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkFullScreen(); // 설정에서 허용하고 돌아왔을 때
  }

  Future<void> _checkFullScreen() async {
    bool ok;
    try {
      ok = await s.platform.fullScreenAllowed();
    } on Object catch (e) {
      logError('전체 화면 알림 허용 보기 실패', e);
      return;
    }
    if (!ok) logInfo('전체 화면 알림이 꺼져 있음 — 잠금 화면에 해제 화면이 안 뜬다(소리·상태바 해제는 된다)');
    if (mounted) setState(() => _fullScreen = ok);
  }

  Future<void> _openFullScreenSettings() async {
    try {
      await s.platform.openFullScreenSettings();
    } on Object catch (e) {
      logError('전체 화면 알림 설정 열기 실패', e);
    }
  }

  Future<void> _edit(int? index) async {
    final r = await showDialog<_EditResult>(
        context: context, builder: (_) => _TimerEditDialog(initial: index == null ? null : s.timers[index]));
    if (r == null || !mounted) return;
    final String? refused;
    if (r.delete) {
      refused = await s.remove(index!);
    } else if (index == null) {
      refused = await s.add(r.seconds!);
    } else {
      refused = await s.replace(index, r.seconds!);
    }
    if (mounted) setState(() => _note = refused);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('타이머 만들기')),
      body: ListenableBuilder(listenable: s, builder: (context, _) => _list(Theme.of(context))),
    );
  }

  Widget _list(ThemeData theme) {
    final dim = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline);
    final full = s.timers.length >= maxTimers;
    return ListView(padding: const EdgeInsets.all(16), children: [
      if (s.broken)
        Text(timerBrokenText, key: const ValueKey('timer-broken'), style: TextStyle(color: theme.colorScheme.error)),
      if (_fullScreen == false)
        Row(key: const ValueKey('timer-fullscreen-off'), children: [
          Expanded(
              child: Text(timerFullScreenOffText,
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error))),
          TextButton(onPressed: _openFullScreenSettings, child: const Text('설정 열기')),
        ]),
      if (s.timers.isEmpty && !s.broken)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text('타이머가 없습니다 — 아래 [+ 타이머 추가]로 분·초를 정하세요', style: dim),
        ),
      for (final (i, t) in s.timers.indexed)
        ListTile(
          key: ValueKey('timer-$i'),
          contentPadding: EdgeInsets.zero,
          title: Text(timerRowText(t)),
          onTap: () => _edit(i),
        ),
      const SizedBox(height: 8),
      Row(children: [
        TextButton.icon(
          key: const ValueKey('timer-add'),
          onPressed: full || s.broken ? null : () => _edit(null),
          icon: const Icon(Icons.add),
          label: const Text('타이머 추가'),
        ),
        if (full) Text('최대 $maxTimers개', key: const ValueKey('timer-full'), style: dim),
      ]),
      if (_note != null) Text(_note!, key: const ValueKey('timer-note'), style: TextStyle(color: theme.colorScheme.error)),
    ]);
  }
}

/// 편집 창 결과 — 저장이면 [seconds], 삭제면 [delete].
class _EditResult {
  const _EditResult.save(this.seconds) : delete = false;
  const _EditResult.remove()
      : seconds = null,
        delete = true;
  final int? seconds;
  final bool delete;
}

/// 편집 창 — 분(0~99)·초(0~59) 고르기 · [삭제](만든 타이머만, 확인 창 없음)·[확인]. 0분 0초는 창에 한 줄, 저장 안 함.
class _TimerEditDialog extends StatefulWidget {
  const _TimerEditDialog({this.initial});
  final int? initial;

  @override
  State<_TimerEditDialog> createState() => _TimerEditDialogState();
}

class _TimerEditDialogState extends State<_TimerEditDialog> {
  late int _min = (widget.initial ?? timerFreshSeconds) ~/ 60;
  late int _sec = (widget.initial ?? timerFreshSeconds) % 60;
  String? _error;

  void _save() {
    final seconds = _min * 60 + _sec;
    final problem = timerProblem(seconds);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    Navigator.of(context).pop(_EditResult.save(seconds));
  }

  Widget _picker(String key, int value, int max, String unit, void Function(int) set) => DropdownButton<int>(
        key: ValueKey(key),
        value: value,
        menuMaxHeight: 320,
        items: [for (var v = 0; v <= max; v++) DropdownMenuItem(value: v, child: Text('$v$unit'))],
        onChanged: (v) => setState(() {
          if (v != null) set(v);
          _error = null;
        }),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(widget.initial == null ? '타이머 추가' : '타이머 고치기'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          _picker('timer-min', _min, 99, '분', (v) => _min = v),
          const SizedBox(width: 16),
          _picker('timer-sec', _sec, 59, '초', (v) => _sec = v),
        ]),
        if (_error != null)
          Text(_error!, key: const ValueKey('timer-edit-error'), style: TextStyle(color: theme.colorScheme.error)),
      ]),
      actions: [
        if (widget.initial != null)
          TextButton(
            key: const ValueKey('timer-delete'),
            onPressed: () => Navigator.of(context).pop(const _EditResult.remove()),
            child: const Text('삭제'),
          ),
        TextButton(key: const ValueKey('timer-save'), onPressed: _save, child: const Text('확인')),
      ],
    );
  }
}
