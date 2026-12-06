/// F-112·F-113 AI 코멘트 공유 — [공유 ↗]를 누르면 아래에서 올라오는 목록: 맨 위 '복사', 그 아래 폰에 깔려 있고
/// 글 공유를 받는 앱만(고정 목록 순서, 카카오톡이 맨 끝). 앱을 고르면 그 앱으로 바로 보낸다(채널 `shareTargets`·`shareText`).
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'log.dart';
import 'platform.dart' as platform;

/// 고정 목록 (보일 이름, 패키지 이름) — 이름은 기억으로 적었다(실기기 미확인 2026-12-06). 앱이 실행 중에 '깔림 + 공유 받음'으로
/// 거르니 틀린 이름은 안 보일 뿐 고장 나지 않는다.
const shareApps = [
  ('ChatGPT', 'com.openai.chatgpt'),
  ('Gemini', 'com.google.android.apps.bard'),
  ('Claude', 'com.anthropic.claude'),
  ('Perplexity', 'ai.perplexity.app.android'),
  ('Copilot', 'com.microsoft.copilot'),
  ('Grok', 'ai.x.grok'),
  ('DeepSeek', 'com.deepseek.chat'),
  ('뤼튼', 'com.wrtn.app'),
  ('카카오톡', 'com.kakao.talk'),
];

/// 공유 글 — 받는 AI 앱이 맥락을 알게 요약과 코멘트를 함께.
String shareTextOf(String summary, String comment) => '[기록 요약]\n$summary\n\n[AI 코멘트]\n$comment';

/// 채널이 돌려준 깔린 앱 → 고정 목록 순서의 (이름, 패키지). 고정 목록에 없는 것은 버린다.
List<(String, String)> shareMenu(List<String> installed) => [
      for (final a in shareApps)
        if (installed.contains(a.$2)) a,
    ];

/// 기기 기능 — 테스트는 가짜를 넣는다.
class AiShare {
  const AiShare({this.targets = platform.shareTargets, this.send = platform.shareText});
  final Future<List<String>> Function(List<String> packages) targets;
  final Future<bool> Function(String package, String text) send;
}

void _snack(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..clearSnackBars()
  ..showSnackBar(SnackBar(content: Text(text)));

/// 공유 목록을 띄운다. 깔린 앱을 못 찾으면(채널 오류) 로그를 남기고 '복사'만.
Future<void> showAiShareSheet(BuildContext context, AiShare share, String text) async {
  var installed = const <String>[];
  try {
    installed = await share.targets([for (final a in shareApps) a.$2]);
  } on Object catch (e) {
    logError('공유할 앱 찾기 실패 — 복사만 보인다', e);
  }
  if (!context.mounted) return;
  final menu = shareMenu(installed);
  final picked = await showModalBottomSheet<String>(
    context: context,
    builder: (c) => SafeArea(
      child: ListView(shrinkWrap: true, children: [
        ListTile(
          key: const ValueKey('share-copy'),
          leading: const Icon(Icons.copy),
          title: const Text('복사'),
          onTap: () => Navigator.of(c).pop(''),
        ),
        for (final (name, pkg) in menu)
          ListTile(
            key: ValueKey('share-$pkg'),
            leading: const Icon(Icons.send),
            title: Text(name),
            onTap: () => Navigator.of(c).pop(pkg),
          ),
      ]),
    ),
  );
  if (picked == null || !context.mounted) return;
  if (picked.isEmpty) {
    await Clipboard.setData(ClipboardData(text: text));
    if (context.mounted) _snack(context, '복사했습니다');
    return;
  }
  var ok = false;
  try {
    ok = await share.send(picked, text);
    if (!ok) logWarn('공유: 그 앱으로 보내지 못함($picked)');
  } on Object catch (e) {
    logError('공유: 그 앱으로 보내기 실패($picked)', e);
  }
  if (!ok && context.mounted) _snack(context, '보내지 못했습니다');
}
