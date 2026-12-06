/// 설정 화면 — 계획 줄(F-039·F-016·F-108)과 맨 아래 'AI' 묶음(F-111 Gemini API 키·비밀번호·프롬프트, `ai_settings_screen.dart`).
library;

import 'package:flutter/material.dart';

import 'ai_settings.dart';
import 'ai_settings_screen.dart';
import 'app_menu.dart';
import 'plan_settings.dart';
import 'plans.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.plans, this.ai});

  final PlanStore plans;

  /// F-111 — null이면 'AI' 묶음이 없다(앱은 main이 늘 넣는다).
  final AiSettings? ai;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('설정'),
        actions: const [AppMenu(current: AppMenuItem.settings)],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        PlanSettingsTile(store: plans),
        if (ai != null) AiSettingsSection(settings: ai!),
      ]),
    );
  }
}
