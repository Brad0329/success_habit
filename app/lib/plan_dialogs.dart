/// F-105 요일 창(설정 편집) · F-106 당일 계획 추가 창(계획 화면) — 목업 2026-12-01 "이대로"(요일은 글자 단추로 연다).
library;

import 'package:flutter/material.dart';

import 'plans.dart';
import 'weekday.dart';

/// F-105 계획 이름 아래 글자 단추 — 골랐으면 "주 3회 · 월 수 금", 아니면 '매일'(F-108).
String daysLabel(PlanItem i) {
  final days = i.days;
  if (days == null) return '매일';
  return '주 ${days.length}회 · ${[for (final n in sundayFirst) if (days.contains(n)) weekdayNameKo(n)].join(' ')}';
}

/// F-105 요일 창 — 매일인 계획은 모두 골라진 채 열린다(F-108). 저장 = 고른 요일, 취소 = null.
class DaysDialog extends StatefulWidget {
  const DaysDialog({super.key, required this.item});
  final PlanItem item;

  @override
  State<DaysDialog> createState() => _DaysDialogState();
}

class _DaysDialogState extends State<DaysDialog> {
  late final _days = {...widget.item.days ?? sundayFirst};

  Widget _day(ThemeData theme, int n) {
    final on = _days.contains(n);
    final c = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.all(2),
      child: AspectRatio(
        aspectRatio: 1,
        child: Semantics(
          button: true,
          selected: on,
          child: Material(
            color: on ? c.primaryContainer : Colors.transparent,
            shape: CircleBorder(side: BorderSide(color: on ? c.primary : c.outlineVariant)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: ValueKey('day-$n'),
              onTap: () => setState(() => on ? _days.remove(n) : _days.add(n)),
              child: Center(
                child: FittedBox(
                  child: Text(weekdayNameKo(n), style: TextStyle(color: on ? c.onPrimaryContainer : c.onSurface)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text('요일 — ${widget.item.title}'),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            for (final n in sundayFirst) Expanded(child: _day(theme, n)),
          ]),
          const SizedBox(height: 10),
          Text(_days.isEmpty ? '요일을 하나 이상 고르세요' : '요일을 고르면 해당 요일만 나타납니다',
              style: theme.textTheme.bodySmall),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('취소')),
        FilledButton(
          key: const ValueKey('days-save'),
          onPressed: _days.isEmpty ? null : () => Navigator.of(context).pop({..._days}),
          child: const Text('저장'),
        ),
      ],
    );
  }
}

/// F-106 당일 계획 추가 창. [onAdd]가 이유를 돌려주면 창을 닫지 않고 보인다(친 글을 잃지 않게).
/// 컨트롤러는 창이 다 닫힌 뒤에 버린다(`dialog_controller_guard_test`).
class OneDayDialog extends StatefulWidget {
  const OneDayDialog({super.key, required this.onAdd});
  final Future<String?> Function(String title, PlanKind kind) onAdd;

  @override
  State<OneDayDialog> createState() => _OneDayDialogState();
}

class _OneDayDialogState extends State<OneDayDialog> {
  final _c = TextEditingController();
  var _kind = PlanKind.doIt;
  String? _error;
  var _busy = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return; // 저장 중에 또 누르면 같은 계획이 둘이 되지 않게
    _busy = true;
    final error = await widget.onAdd(_c.text, _kind);
    _busy = false;
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop();
    } else {
      setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('당일 계획 추가'),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 8, children: [
              for (final k in PlanKind.values)
                ChoiceChip(
                  key: ValueKey('oneday-${k.json}'),
                  label: Text(k == PlanKind.dont ? "DON'T" : 'DO'),
                  selected: _kind == k,
                  onSelected: (_) => setState(() => _kind = k),
                ),
            ]),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('oneday-field'),
              controller: _c,
              autofocus: true,
              maxLength: maxPlanChars,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                helperText: '오늘에만 나타납니다',
                errorText: _error,
                border: const OutlineInputBorder(),
              ),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('취소')),
          FilledButton(key: const ValueKey('oneday-save'), onPressed: _submit, child: const Text('추가')),
        ],
      );
}
