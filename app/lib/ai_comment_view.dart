/// F-112 하루 AI 코멘트 카드(계획 화면 '하루 평가하기' 칸 아래) · F-113 기간 AI 코멘트 버튼·팝업(통계 화면 기간 글 옆) — 목업 2026-12-06 "이대로".
/// 사용자가 버튼을 누를 때만 보낸다. 받는 동안 버튼 자리에 돌아가는 표시(두 번 누르기 막음), 실패는 상태 한 줄.
library;

import 'package:flutter/material.dart';

import 'ai_comments.dart';
import 'ai_settings.dart';
import 'ai_share.dart';
import 'ai_summary.dart';
import 'log.dart';
import 'plans.dart';

Widget _spinner() => const Padding(
      padding: EdgeInsets.all(8),
      child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
    );

Widget _errorLine(ThemeData theme, String text) =>
    Text(text, key: const ValueKey('ai-error'), style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error));

/// F-112 그날의 AI 코멘트 — 저장된 것이 있으면 카드, 없으면 [✦ AI 코멘트] 버튼. 날짜마다 새로 만든다(부르는 쪽이 key로).
class DayAiComment extends StatefulWidget {
  const DayAiComment({super.key, required this.kit, required this.store, required this.day, required this.now});
  final AiKit kit;
  final PlanStore store;
  final DateTime day;
  final DateTime Function() now;

  @override
  State<DayAiComment> createState() => _DayAiCommentState();
}

class _DayAiCommentState extends State<DayAiComment> {
  bool _loading = false;
  String? _fresh; // 이번에 받은 글 — 저장하지 못했어도 카드로 보인다
  String? _error;

  Future<void> _ask() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final summary = daySummary(widget.store, widget.day, dayOf(widget.now()));
    final a = await requestAiComment(widget.kit, AiPromptKind.day, summary);
    String? note;
    final text = a.text;
    if (text != null) {
      try {
        if (!widget.kit.comments.save(widget.day, text, widget.now())) note = '저장하지 못했습니다';
      } on Object catch (e) {
        logError('하루 AI 코멘트 저장 실패', e.runtimeType);
        note = '저장하지 못했습니다';
      }
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _fresh = text ?? _fresh; // 실패하면 옛 카드 그대로
      _error = a.error ?? note;
    });
  }

  Future<void> _share(String comment) => showAiShareSheet(
      context, widget.kit.share, shareTextOf(daySummary(widget.store, widget.day, dayOf(widget.now())), comment));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final comment = _fresh ?? widget.kit.comments.commentOn(widget.day)?.text;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (comment == null)
          Align(
            alignment: Alignment.centerLeft,
            child: _loading
                ? _spinner()
                : OutlinedButton(key: const ValueKey('ai-day-button'), onPressed: _ask, child: const Text('✦ AI 코멘트')),
          )
        else
          _card(theme, comment),
        if (_error != null) _errorLine(theme, _error!),
      ]),
    );
  }

  Widget _card(ThemeData theme, String comment) => Container(
        key: const ValueKey('ai-day-card'),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        decoration: BoxDecoration(
          border: Border.all(color: theme.colorScheme.outlineVariant),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('✦ AI 코멘트 · ${widget.day.month}월 ${widget.day.day}일', style: theme.textTheme.titleSmall),
          const SizedBox(height: 6),
          Text(comment, key: const ValueKey('ai-day-text'), style: theme.textTheme.bodyMedium),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            if (_loading)
              _spinner()
            else
              TextButton(key: const ValueKey('ai-day-again'), onPressed: _ask, child: const Text('다시 받기')),
            TextButton(key: const ValueKey('ai-day-share'), onPressed: () => _share(comment), child: const Text('공유 ↗')),
          ]),
        ]),
      );
}

/// F-113 기간 AI 코멘트 버튼 — 누르면 받아 팝업으로 보인다(저장 안 함, 닫으면 사라진다).
class PeriodAiButton extends StatefulWidget {
  const PeriodAiButton({super.key, required this.kit, required this.store, required this.from, required this.to, required this.now});
  final AiKit kit;
  final PlanStore store;

  /// 통계가 센 기간(오늘까지로 자른 끝).
  final DateTime from;
  final DateTime to;
  final DateTime Function() now;

  @override
  State<PeriodAiButton> createState() => _PeriodAiButtonState();
}

class _PeriodAiButtonState extends State<PeriodAiButton> {
  bool _loading = false;
  String? _error;

  static String _md(DateTime d) => '${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';

  Future<void> _ask() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final summary = periodSummary(widget.store, widget.from, widget.to, dayOf(widget.now()));
    final a = await requestAiComment(widget.kit, AiPromptKind.period, summary);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = a.error;
    });
    final text = a.text;
    if (text == null) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        key: const ValueKey('ai-period-dialog'),
        title: Text('✦ AI 코멘트 · ${_md(widget.from)}~${_md(widget.to)}'),
        content: SingleChildScrollView(child: Text(text, key: const ValueKey('ai-period-text'))),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('닫기')),
          TextButton(
            key: const ValueKey('ai-period-share'),
            onPressed: () => showAiShareSheet(c, widget.kit.share, shareTextOf(summary, text)),
            child: const Text('공유 ↗'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
      if (_loading)
        _spinner()
      else
        TextButton(key: const ValueKey('ai-period-button'), onPressed: _ask, child: const Text('✦ AI 코멘트')),
      if (_error != null) _errorLine(theme, _error!),
    ]);
  }
}
