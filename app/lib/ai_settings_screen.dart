/// F-111 설정 맨 아래 'AI' 묶음 — 'Gemini API 키'(`저장됨 · ••••abcd [바꾸기]` / `없음 [넣기]`) · '비밀번호 바꾸기' ·
/// '하루 코멘트 프롬프트' · '기간 코멘트 프롬프트'(목업 2026-12-06 "이대로"). 잠금은 **키 칸만** — [넣기]/[바꾸기]를 누르면 네 자리를 묻는다.
/// 입력 칸이 있는 창은 자기 State 위젯(컨트롤러는 창이 다 닫힌 뒤 버린다 — `dialog_controller_guard_test`).
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ai_settings.dart';
import 'log.dart';

class AiSettingsSection extends StatefulWidget {
  const AiSettingsSection({super.key, required this.settings});
  final AiSettings settings;

  @override
  State<AiSettingsSection> createState() => _AiSettingsSectionState();
}

class _AiSettingsSectionState extends State<AiSettingsSection> {
  String? _note;
  bool _noteError = false;

  AiSettings get s => widget.settings;

  void _say(String text, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _note = text;
      _noteError = error;
    });
  }

  /// 저장 함수를 부르고 결과를 한 줄로. 쓰기 실패는 로그(ai_settings가 원인을 남긴다) + 상태만.
  void _store(String okText, String? Function() save) {
    try {
      final refused = save();
      _say(refused ?? okText, error: refused != null);
    } on Object catch (e) {
      logError('설정: AI 값 저장 실패', e.runtimeType);
      _say('저장하지 못했습니다', error: true);
    }
  }

  Future<void> _editKey() async {
    final pw = await showDialog<String>(context: context, builder: (_) => const _PasswordDialog());
    if (pw == null || !mounted) return;
    if (!s.passwordMatches(pw)) {
      logWarn('설정: 키 칸 비밀번호가 맞지 않음');
      _say('비밀번호가 맞지 않습니다', error: true);
      return;
    }
    final key = await showDialog<String>(context: context, builder: (_) => const _KeyDialog());
    if (key == null || !mounted) return;
    _store(key.trim().isEmpty ? '키를 지웠습니다' : '키를 저장했습니다', () {
      s.setApiKey(key);
      return null;
    });
  }

  Future<void> _changePassword() async {
    final r = await showDialog<(String, String, String)>(context: context, builder: (_) => const _ChangePasswordDialog());
    if (r == null || !mounted) return;
    _store('비밀번호를 바꿨습니다', () => s.changePassword(r.$1, r.$2, r.$3));
  }

  Future<void> _editPrompt(AiPromptKind kind, String title) async {
    final r = await showDialog<String>(
        context: context, builder: (_) => _PromptDialog(title: title, initial: s.prompt(kind)));
    if (r == null || !mounted) return;
    _store(r.trim().isEmpty ? '기본 프롬프트로 되돌렸습니다' : '프롬프트를 저장했습니다', () => s.setPrompt(kind, r));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final masked = s.maskedKey;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      const Divider(height: 32),
      Text('AI', style: theme.textTheme.titleMedium),
      ListTile(
        key: const ValueKey('ai-key-tile'),
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.key),
        title: const Text('Gemini API 키'),
        subtitle: Text(masked == null ? '없음' : '저장됨 · $masked', key: const ValueKey('ai-key-state')),
        trailing: TextButton(
          key: const ValueKey('ai-key-button'),
          onPressed: _editKey,
          child: Text(masked == null ? '넣기' : '바꾸기'),
        ),
      ),
      ListTile(
        key: const ValueKey('ai-password-tile'),
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.lock_outline),
        title: const Text('비밀번호 바꾸기'),
        subtitle: const Text('키를 넣거나 바꿀 때 묻는 네 자리'),
        onTap: _changePassword,
      ),
      for (final (kind, title, key) in const [
        (AiPromptKind.day, '하루 코멘트 프롬프트', 'ai-prompt-day'),
        (AiPromptKind.period, '기간 코멘트 프롬프트', 'ai-prompt-period'),
      ])
        ListTile(
          key: ValueKey(key),
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.edit_note),
          title: Text(title),
          subtitle: Text(s.prompt(kind), maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _editPrompt(kind, title),
        ),
      if (_note != null)
        Text(_note!,
            key: const ValueKey('ai-settings-note'),
            style: theme.textTheme.bodySmall?.copyWith(color: _noteError ? theme.colorScheme.error : theme.colorScheme.outline)),
    ]);
  }
}

/// 네 자리 숫자 칸 하나.
TextField _digits(TextEditingController c, String label, {Key? key, bool autofocus = false}) => TextField(
      key: key,
      controller: c,
      autofocus: autofocus,
      obscureText: true,
      maxLength: 4,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
    );

/// 비밀번호 창 — 확인이면 입력 글, 취소면 null(맞는지는 부르는 쪽이 본다).
class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog();

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('비밀번호'),
        content: _digits(_c, '네 자리 숫자', key: const ValueKey('ai-password-field'), autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('취소')),
          FilledButton(
              key: const ValueKey('ai-password-ok'), onPressed: () => Navigator.of(context).pop(_c.text), child: const Text('확인')),
        ],
      );
}

/// 키 입력 창 — [저장] = 입력 글(비면 지움), [지우기] = 빈 글, 취소 = null.
class _KeyDialog extends StatefulWidget {
  const _KeyDialog();

  @override
  State<_KeyDialog> createState() => _KeyDialogState();
}

class _KeyDialogState extends State<_KeyDialog> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Gemini API 키'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(
            key: const ValueKey('ai-key-field'),
            controller: _c,
            autofocus: true,
            decoration: const InputDecoration(hintText: '키를 붙여 넣으세요', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 8),
          Text('무료 키로 보낸 내용은 Google이 검토할 수 있습니다', style: Theme.of(context).textTheme.bodySmall),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('취소')),
          TextButton(key: const ValueKey('ai-key-clear'), onPressed: () => Navigator.of(context).pop(''), child: const Text('지우기')),
          FilledButton(key: const ValueKey('ai-key-save'), onPressed: () => Navigator.of(context).pop(_c.text), child: const Text('저장')),
        ],
      );
}

/// 비밀번호 바꾸기 창 — (지금, 새, 새 다시). 맞는지·네 자리인지는 [AiSettings.changePassword]가 본다.
class _ChangePasswordDialog extends StatefulWidget {
  const _ChangePasswordDialog();

  @override
  State<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<_ChangePasswordDialog> {
  final _now = TextEditingController();
  final _next = TextEditingController();
  final _again = TextEditingController();

  @override
  void dispose() {
    _now.dispose();
    _next.dispose();
    _again.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('비밀번호 바꾸기'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          _digits(_now, '지금 비밀번호', key: const ValueKey('ai-password-now'), autofocus: true),
          _digits(_next, '새 비밀번호', key: const ValueKey('ai-password-next')),
          _digits(_again, '새 비밀번호 다시', key: const ValueKey('ai-password-again')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('취소')),
          FilledButton(
            key: const ValueKey('ai-password-change-ok'),
            onPressed: () => Navigator.of(context).pop((_now.text, _next.text, _again.text)),
            child: const Text('바꾸기'),
          ),
        ],
      );
}

/// 프롬프트 편집 창 — [저장] = 입력 글, [기본으로] = 빈 글(파일을 지워 기본), 취소 = null. 잠그지 않는다.
class _PromptDialog extends StatefulWidget {
  const _PromptDialog({required this.title, required this.initial});
  final String title;
  final String initial;

  @override
  State<_PromptDialog> createState() => _PromptDialogState();
}

class _PromptDialogState extends State<_PromptDialog> {
  late final _c = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: SizedBox(
          width: double.maxFinite,
          child: TextField(
            key: const ValueKey('ai-prompt-field'),
            controller: _c,
            minLines: 6,
            maxLines: 14,
            maxLength: maxPromptChars,
            keyboardType: TextInputType.multiline,
            decoration: const InputDecoration(border: OutlineInputBorder()),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('취소')),
          TextButton(key: const ValueKey('ai-prompt-reset'), onPressed: () => Navigator.of(context).pop(''), child: const Text('기본으로')),
          FilledButton(key: const ValueKey('ai-prompt-save'), onPressed: () => Navigator.of(context).pop(_c.text), child: const Text('저장')),
        ],
      );
}
