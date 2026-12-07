/// F-114 알림 세팅 화면(목업 2026-12-07 "이대로") — 설정의 '알림' 묶음 줄([AlarmSettingsSection]) →
/// '알림 세팅' 화면([AlarmScreen]: 맨 위 '오늘 알림' 전체 스위치(그날만 — 자정에 꺼짐) · 묶음 줄 `월 화 수 목 금` / `09:00 ~ 18:00 · 30분마다` + 스위치 ·
/// 줄을 누르면 편집 창 · 맨 아래 [+ 알림 추가]). 계획 화면 오늘 보기의 `알림켜기`/`알림끄기`는 [toggleAlarmsFromToday].
/// 알림 표시 권한(안드로이드 13+)은 전체 스위치·`알림켜기`·묶음 스위치를 켤 때 묻는다.
library;

import 'package:flutter/material.dart';

import 'alarm_schedule.dart';
import 'alarm_settings.dart';
import 'log.dart';
import 'weekday.dart';

/// 켰는데 오늘 요일이 켜진 묶음 어느 것에도 없을 때.
const alarmNotTodayText = '오늘은 고른 요일이 아니라 울리지 않습니다';

/// 묶음 줄의 요일 글 — 월~일 순서.
String alarmDaysText(Alarm a) => [for (final d in a.days.toList()..sort()) weekdayNameKo(d)].join(' ');

/// 묶음 줄의 시각 글.
String alarmTimesText(Alarm a) => '${hhmm(a.start)} ~ ${hhmm(a.end)} · ${a.every}분마다';

/// 켤 때 권한을 묻는다 — 거부면 false(켜기는 그대로 하고 화면이 안내한다). 채널 오류는 로그 + false.
Future<bool> _askPermission(AlarmStore store) async {
  try {
    final ok = await store.platform.requestPermission();
    if (!ok) logWarn('알림 권한 거부 — 알림이 울리지 않는다');
    return ok;
  } on Object catch (e) {
    logError('알림 권한 묻기 실패', e);
    return false;
  }
}

void _snack(BuildContext context, String text, {SnackBarAction? action}) => ScaffoldMessenger.of(context)
  ..clearSnackBars()
  ..showSnackBar(SnackBar(content: Text(text), action: action));

/// 오늘 화면 `알림켜기`/`알림끄기` — 전체 스위치를 바꾼다. 켰는데 켜진 묶음이 0개면 '알림 세팅' 화면으로(울릴 시각을 정하게),
/// 오늘 요일이 켜진 묶음에 없으면 [alarmNotTodayText](오늘은 어차피 안 울리니 권한 안내보다 먼저).
Future<void> toggleAlarmsFromToday(BuildContext context, AlarmStore store) async {
  final turnOn = !store.enabled;
  final refused = await store.setEnabled(turnOn);
  if (!context.mounted) return;
  if (refused != null) {
    _snack(context, refused);
    return;
  }
  if (!turnOn) return;
  final granted = await _askPermission(store);
  if (!context.mounted) return;
  if (store.onCount == 0) {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AlarmScreen(store: store)));
  } else if (!store.ringsToday) {
    _snack(context, alarmNotTodayText);
  } else if (!granted) {
    _snack(context, '알림 권한이 꺼져 있어 울리지 않습니다',
        action: SnackBarAction(label: '설정 열기', onPressed: () => _openSettings(store)));
  }
}

Future<void> _openSettings(AlarmStore store) async {
  try {
    await store.platform.openSettings();
  } on Object catch (e) {
    logError('앱 알림 설정 열기 실패', e);
  }
}

/// 설정 화면 'AI' 묶음 위의 '알림' 묶음 — '알림 세팅' 줄 하나(오른쪽 `켜짐 · N개`/`꺼짐`, N = 켜진 묶음 수).
class AlarmSettingsSection extends StatelessWidget {
  const AlarmSettingsSection({super.key, required this.store});
  final AlarmStore store;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      const Divider(height: 32),
      Text('알림', style: theme.textTheme.titleMedium),
      ListenableBuilder(
        listenable: store,
        builder: (context, _) => ListTile(
          key: const ValueKey('alarm-tile'),
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.notifications_none),
          title: const Text('알림 세팅'),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(
                store.broken
                    ? '읽지 못함'
                    : store.enabled
                        ? '켜짐 · ${store.onCount}개'
                        : '꺼짐',
                key: const ValueKey('alarm-tile-state')),
            const Icon(Icons.chevron_right),
          ]),
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AlarmScreen(store: store))),
        ),
      ),
    ]);
  }
}

class AlarmScreen extends StatefulWidget {
  const AlarmScreen({super.key, required this.store});
  final AlarmStore store;

  @override
  State<AlarmScreen> createState() => _AlarmScreenState();
}

class _AlarmScreenState extends State<AlarmScreen> with WidgetsBindingObserver {
  String? _note;
  bool? _granted; // 알림 권한 — 모르면 null(안내 줄 없음)

  AlarmStore get s => widget.store;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkPermission();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkPermission(); // 설정에서 권한을 켜고 돌아왔을 때
  }

  Future<void> _checkPermission() async {
    bool ok;
    try {
      ok = await s.platform.permissionGranted();
    } on Object catch (e) {
      logError('알림 권한 상태 보기 실패', e);
      return;
    }
    if (mounted) setState(() => _granted = ok);
  }

  /// 저장 결과를 한 줄로(됐으면 지운다). [askPermission]이면 켠 뒤 권한을 묻는다.
  /// [checkToday]면(오늘 켜기) 저장 뒤 오늘 요일이 켜진 묶음에 없을 때 [alarmNotTodayText] — 묶음 0개면 이 화면에서 정하면 되니 안 띄운다.
  Future<void> _run(Future<String?> Function() save, {bool askPermission = false, bool checkToday = false}) async {
    final refused = await save();
    if (!mounted) return;
    setState(() => _note = refused);
    if (refused == null && checkToday && s.onCount > 0 && !s.ringsToday) _snack(context, alarmNotTodayText);
    if (refused == null && askPermission) {
      final ok = await _askPermission(s);
      if (mounted) setState(() => _granted = ok);
    }
  }

  Future<void> _edit(int? index) async {
    final r = await showDialog<_EditResult>(
        context: context, builder: (_) => _AlarmEditDialog(initial: index == null ? null : s.alarms[index]));
    if (r == null || !mounted) return;
    if (r.delete) {
      await _run(() => s.remove(index!));
    } else if (index == null) {
      await _run(() => s.add(r.alarm!));
    } else {
      await _run(() => s.replace(index, r.alarm!));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dim = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline);
    return Scaffold(
      appBar: AppBar(title: const Text('알림 세팅')),
      body: ListenableBuilder(
        listenable: s,
        builder: (context, _) => _list(theme, dim, full: s.alarms.length >= maxAlarms),
      ),
    );
  }

  Widget _list(ThemeData theme, TextStyle? dim, {required bool full}) => ListView(padding: const EdgeInsets.all(16), children: [
          if (s.broken)
            Text(alarmBrokenText,
                key: const ValueKey('alarm-broken'), style: TextStyle(color: theme.colorScheme.error)),
          if (s.enabled && _granted == false)
            Row(key: const ValueKey('alarm-permission-off'), children: [
              Expanded(
                  child: Text('알림 권한이 꺼져 있어 울리지 않습니다',
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error))),
              TextButton(onPressed: () => _openSettings(s), child: const Text('설정 열기')),
            ]),
          SwitchListTile(
            key: const ValueKey('alarm-enabled'),
            contentPadding: EdgeInsets.zero,
            title: const Text('오늘 알림'),
            subtitle: Text('자정에 저절로 꺼집니다', style: dim),
            value: s.enabled,
            onChanged: (v) => _run(() => s.setEnabled(v), askPermission: v, checkToday: v),
          ),
          const Divider(),
          if (s.alarms.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text('알림 묶음이 없습니다 — 아래 [+ 알림 추가]로 울릴 요일·시각을 정하세요', style: dim),
            ),
          for (final (i, a) in s.alarms.indexed)
            ListTile(
              key: ValueKey('alarm-$i'),
              contentPadding: EdgeInsets.zero,
              title: Text(alarmDaysText(a)),
              subtitle: Text(alarmTimesText(a)),
              trailing: Switch(
                key: ValueKey('alarm-on-$i'),
                value: a.on,
                onChanged: (v) => _run(() => s.setOn(i, v), askPermission: v),
              ),
              onTap: () => _edit(i),
            ),
          const SizedBox(height: 8),
          Row(children: [
            TextButton.icon(
              key: const ValueKey('alarm-add'),
              onPressed: full || s.broken ? null : () => _edit(null),
              icon: const Icon(Icons.add),
              label: const Text('알림 추가'),
            ),
            if (full) Text('최대 $maxAlarms개', key: const ValueKey('alarm-full'), style: dim),
          ]),
          if (_note != null)
            Text(_note!, key: const ValueKey('alarm-note'), style: TextStyle(color: theme.colorScheme.error)),
        ]);
}

/// 편집 창 결과 — 저장이면 [alarm], 삭제면 [delete].
class _EditResult {
  const _EditResult.save(this.alarm) : delete = false;
  const _EditResult.remove()
      : alarm = null,
        delete = true;
  final Alarm? alarm;
  final bool delete;
}

/// 묶음 편집 창 — 요일 칩 7개(월~일) · 시작·끝 시각(시계) · 간격 · [삭제](기존 묶음만)[취소][저장]. 규칙에 어긋나면 창에 한 줄, 저장 안 함.
class _AlarmEditDialog extends StatefulWidget {
  const _AlarmEditDialog({this.initial});
  final Alarm? initial;

  @override
  State<_AlarmEditDialog> createState() => _AlarmEditDialogState();
}

class _AlarmEditDialogState extends State<_AlarmEditDialog> {
  late final Alarm _base = widget.initial ?? Alarm.fresh;
  late final Set<int> _days = {..._base.days};
  late int _start = _base.start;
  late int _end = _base.end;
  late int _every = _base.every;
  String? _error;

  Future<void> _pick(bool start) async {
    final now = start ? _start : _end;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: now ~/ 60, minute: now % 60));
    if (t == null || !mounted) return;
    setState(() => start ? _start = t.hour * 60 + t.minute : _end = t.hour * 60 + t.minute);
  }

  void _save() {
    final a = Alarm(on: _base.on, days: _days.toList()..sort(), start: _start, end: _end, every: _every);
    final problem = alarmProblem(a);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    Navigator.of(context).pop(_EditResult.save(a));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(widget.initial == null ? '알림 추가' : '알림 고치기'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 4, runSpacing: 4, children: [
            for (var d = 1; d <= 7; d++)
              FilterChip(
                key: ValueKey('alarm-day-$d'),
                label: Text(weekdayNameKo(d)),
                selected: _days.contains(d),
                onSelected: (v) => setState(() => v ? _days.add(d) : _days.remove(d)),
              ),
          ]),
          const SizedBox(height: 8),
          for (final (start, label) in const [(true, '시작'), (false, '끝')])
            ListTile(
              key: ValueKey(start ? 'alarm-start' : 'alarm-end'),
              contentPadding: EdgeInsets.zero,
              title: Text(label),
              trailing: Text(hhmm(start ? _start : _end), style: theme.textTheme.titleMedium),
              onTap: () => _pick(start),
            ),
          Row(children: [
            const Expanded(child: Text('간격')),
            DropdownButton<int>(
              key: const ValueKey('alarm-every'),
              value: _every,
              items: [for (final m in alarmIntervals) DropdownMenuItem(value: m, child: Text('$m분'))],
              onChanged: (v) => setState(() => _every = v ?? _every),
            ),
          ]),
          if (_error != null)
            Text(_error!, key: const ValueKey('alarm-edit-error'), style: TextStyle(color: theme.colorScheme.error)),
        ]),
      ),
      actions: [
        if (widget.initial != null)
          TextButton(
            key: const ValueKey('alarm-delete'),
            onPressed: () => Navigator.of(context).pop(const _EditResult.remove()),
            child: const Text('삭제'),
          ),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('취소')),
        TextButton(key: const ValueKey('alarm-save'), onPressed: _save, child: const Text('저장')),
      ],
    );
  }
}
