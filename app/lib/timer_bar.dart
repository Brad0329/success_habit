/// F-115 계획 화면 맨 위 타이머 버튼 줄 — 앱바 아래·정체성 문장 위, 만든 순서, 넘치면 옆으로 밀어 봄. 어느 날짜를 봐도 같다.
/// 타이머 0개·깨진 파일이면 줄째 없음. 버튼 글 = `5:00`, 도는 버튼 = `■ 남은 분:초`(1초마다 줄어듦, 끝나면 원래 글).
/// 누르면 [TimerStore.press](도는 버튼이면 취소). 처음 그릴 때·앱이 다시 앞으로 올 때 Kotlin이 쥔 도는 상태를 다시 받는다.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'timer_settings.dart';

class TimerBar extends StatefulWidget {
  const TimerBar({super.key, required this.store});
  final TimerStore store;

  @override
  State<TimerBar> createState() => _TimerBarState();
}

class _TimerBarState extends State<TimerBar> with WidgetsBindingObserver {
  Timer? _ticker;

  TimerStore get s => widget.store;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    s.addListener(_onStore);
    unawaited(s.refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    s.removeListener(_onStore);
    _ticker?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(s.refresh());
  }

  /// 도는 동안만 1초마다 다시 그린다.
  void _onStore() {
    if (!mounted) return;
    setState(() {});
    if (s.running == null) {
      _ticker?.cancel();
      _ticker = null;
    } else {
      _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) => _onStore());
    }
  }

  Future<void> _press(int i) async {
    final refused = await s.press(i);
    if (refused == null || !mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(refused)));
  }

  @override
  Widget build(BuildContext context) {
    final timers = s.timers;
    if (timers.isEmpty) return const SizedBox.shrink();
    final run = s.running;
    final left = s.remaining;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SingleChildScrollView(
        key: const ValueKey('timer-bar'),
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final (i, t) in timers.indexed)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: OutlinedButton(
                key: ValueKey('timer-btn-$i'),
                onPressed: () => _press(i),
                child: Text(run?.index == i && left != null ? '■ ${timerText(_ceilSeconds(left))}' : timerText(t)),
              ),
            ),
        ]),
      ),
    );
  }

  /// 남은 시간을 초로 올림 — 600초 타이머의 첫 1초 동안은 `10:00`, 1초 뒤 `9:59`.
  static int _ceilSeconds(Duration d) => (d.inMilliseconds + 999) ~/ 1000;
}
