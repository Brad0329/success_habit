/// F-105 요일 창(설정 편집) · F-106 당일 계획 추가 창(계획 화면) — 목업 2026-12-01 "이대로"(요일은 글자 단추로 연다).
library;

import 'package:flutter/material.dart';

import 'plans.dart';
import 'weekday.dart';

/// F-105 계획 이름 아래 글자 단추 — 골랐으면 "주 3회 · 월 수 금", 안 골랐으면 지금 나타나는 날.
/// [onRest] = 주말 계획에도 든 평일 계획(주말에도 보류 없이 나타난다).
String daysLabel(PlanItem i, {required bool onRest}) {
  final days = i.days;
  if (days == null) return i.weekday ? (onRest ? '매일' : '평일마다') : '주말·휴일마다';
  return '주 ${days.length}회 · ${[for (final n in sundayFirst) if (days.contains(n)) weekdayNameKo(n)].join(' ')}';
}

/// 요일 창의 답 — [days]가 null이면 '기본으로'.
typedef DaysChoice = ({Set<int>? days});

/// F-105 요일 창. 저장 = 고른 요일, 기본으로 = 요일 지우기, 취소 = null.
class DaysDialog extends StatefulWidget {
  const DaysDialog({super.key, required this.item, required this.onRest});
  final PlanItem item;
  final bool onRest;

  @override
  State<DaysDialog> createState() => _DaysDialogState();
}

class _DaysDialogState extends State<DaysDialog> {
  late final _days = {...widget.item.days ?? _defaults};

  /// 안 고른 계획은 지금 보류 없이 나타나는 요일에서 시작한다.
  List<int> get _defaults => !widget.item.weekday
      ? const [6, 7]
      : widget.onRest
          ? const [1, 2, 3, 4, 5, 6, 7]
          : const [1, 2, 3, 4, 5];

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
    final allowed = PlanStore.allowedDays(widget.item);
    return AlertDialog(
      title: Text('요일 — ${widget.item.title}'),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            // 주말에만 넣은 계획은 두 칸뿐 — 일곱 칸일 때와 같은 크기로 왼쪽에.
            for (final n in sundayFirst)
              if (allowed.contains(n)) Expanded(child: _day(theme, n)),
            for (var k = allowed.length; k < 7; k++) const Expanded(child: SizedBox.shrink()),
          ]),
          const SizedBox(height: 10),
          Text(_days.isEmpty ? '요일을 하나 이상 고르세요' : '주 ${_days.length}회 · 고른 요일에만 나타납니다',
              style: theme.textTheme.bodySmall),
        ]),
      ),
      actions: [
        if (widget.item.days != null)
          TextButton(
            key: const ValueKey('days-clear'),
            onPressed: () => Navigator.of(context).pop<DaysChoice>((days: null)),
            child: const Text('기본으로'),
          ),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('취소')),
        FilledButton(
          key: const ValueKey('days-save'),
          onPressed: _days.isEmpty ? null : () => Navigator.of(context).pop<DaysChoice>((days: {..._days})),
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
