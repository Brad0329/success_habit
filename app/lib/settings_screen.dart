/// 설정 화면 — 계획 줄(F-039·F-016·F-108)과 '알림' 묶음(F-114 '알림 세팅', `alarm_screen.dart`)·'타이머' 묶음(F-115 '타이머 만들기', `timer_screen.dart`)·'수면' 묶음(F-116 헬스 커넥트 연결·수면 목표, `sleep_screen.dart`), 맨 아래 'AI' 묶음(F-111 Gemini API 키·비밀번호·프롬프트, `ai_settings_screen.dart`).
library;

import 'package:flutter/material.dart';

import 'ai_settings.dart';
import 'alarm_screen.dart';
import 'alarm_settings.dart';
import 'ai_settings_screen.dart';
import 'app_menu.dart';
import 'plan_settings.dart';
import 'plans.dart';
import 'sleep_screen.dart';
import 'sleep_store.dart';
import 'timer_screen.dart';
import 'timer_settings.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.plans, this.ai, this.alarms, this.timers, this.sleep});

  final PlanStore plans;

  /// F-111 — null이면 'AI' 묶음이 없다(앱은 main이 늘 넣는다).
  final AiSettings? ai;

  /// F-114 — null이면 '알림' 묶음이 없다(앱은 main이 늘 넣는다).
  final AlarmStore? alarms;

  /// F-115 — null이면 '타이머' 묶음이 없다(앱은 main이 늘 넣는다).
  final TimerStore? timers;

  /// F-116 — null이면 '수면' 묶음이 없다(앱은 main이 늘 넣는다).
  final SleepStore? sleep;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('설정'),
        actions: const [AppMenu(current: AppMenuItem.settings)],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        PlanSettingsTile(store: plans),
        if (alarms != null) AlarmSettingsSection(store: alarms!),
        if (timers != null) TimerSettingsSection(store: timers!),
        if (sleep != null) SleepSettingsSection(store: sleep!),
        if (ai != null) AiSettingsSection(settings: ai!),
      ]),
    );
  }
}
