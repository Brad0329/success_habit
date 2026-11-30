/// F-104 추천 DO · DON'T — 고정 목록에서 골라 평일 계획에 한 번에 넣는다(목업 2026-11-30 "여러 개 골라 한 번에").
/// 저장은 기존 평일 계획 저장([PlanStore.saveItems]) 하나 — 저장 형식은 그대로다.
library;

import 'package:flutter/material.dart';

import 'app_menu.dart';
import 'log.dart';
import 'plans.dart';

/// (이름, 걸리는 분). DON'T는 분이 없다.
typedef Recommended = (String, int?);

const recommendedDo = <(String, List<Recommended>)>[
  ('아침', [
    ('일어나자마자 물 한 잔', 1),
    ('이불 정리', 1),
    ('창 열고 환기', 3),
    ('아침 햇빛 쬐기', 5),
    ('오늘 가장 중요한 일 하나 적기', 2),
  ]),
  ('몸', [
    ('플랭크 1분 2회', 3),
    ('한 발 서기 좌우 1분씩', 2),
    ('발뒤꿈치 들기 30회', 2),
    ('고관절 풀기', 5),
    ('턱 당기기·목 스트레칭', 3),
    ('1시간마다 일어나 움직이기', 2),
    ('점심 먹고 걷기', 10),
    ('손목·어깨 풀기', 5),
    ('골프 빈 스윙 20회', 5),
  ]),
  ('마음', [
    ('4-7-8 호흡 4번', 2),
    ('감사한 일 3가지 적기', 3),
    ('식사 첫 다섯 숟갈 천천히 맛보기', 5),
    ('나를 칭찬하는 한 문장', 1),
    ('음악 한 곡 온전히 듣기', 5),
  ]),
  ('공부/독서', [
    ('읽기 전에 질문 하나 적기', 1),
    ('책 덮고 3가지 떠올려 적기', 3),
    ('읽은 것 중 내일 해 볼 행동 하나 적기', 2),
    ('어제 메모 다시 보기', 3),
    ('모르는 낱말·개념 하나 찾아 정리하기', 5),
  ]),
  ('관계·생활', [
    ('가족에게 고맙다고 말하기', 1),
    ('친구 한 명에게 안부 보내기', 3),
    ('책상 위 정리', 5),
    ('오늘 쓴 돈 적기', 3),
    ('내일 옷과 가방 챙기기', 5),
    ('치실까지 하는 양치', 5),
  ]),
];

const recommendedDont = <(String, List<Recommended>)>[
  ('폰·영상', [
    ('침대에서 폰 보기', null),
    ('식사하면서 영상 보기', null),
    ('걸으면서 폰 보기', null),
    ('화장실에 폰 가져가기', null),
    ('짧은 영상을 끝없이 넘기기', null),
    ('알림이 올 때마다 바로 확인하기', null),
    ('자기 직전 뉴스·댓글 보기', null),
  ]),
  ('먹고 마시기', [
    ('아침 거르기', null),
    ('10분 안에 급하게 먹기', null),
    ('배부른데 더 먹기', null),
    ('단 음료 마시기', null),
    ('오후 2시 이후 커피', null),
    ('국물 끝까지 마시기', null),
    ('술자리에서 물 안 마시기', null),
    ('이틀 연속 술 마시기', null),
    ('식후 바로 담배 피우기', null),
  ]),
  ('몸·잠', [
    ('자정 넘어 자기', null),
    ('알람 끄고 다시 자기', null),
    ('1시간 넘게 계속 앉아 있기', null),
    ('다리 꼬고 앉기', null),
    ('구부정하게 폰 보기', null),
    ('식사 직후 눕기', null),
    ('준비운동 없이 운동하기', null),
  ]),
  ('말·마음', [
    ('남의 말 끊기', null),
    ('없는 사람 험담하기', null),
    ('화난 채로 바로 답장하기', null),
    ('남과 나를 비교하기', null),
    ('지난 실수 되씹기', null),
  ]),
  ('일·생활', [
    ('2분이면 끝날 일 미루기', null),
    ('계획에 없던 충동구매', null),
  ]),
];

List<(String, List<Recommended>)> recommendedOf(PlanKind k) => k == PlanKind.dont ? recommendedDont : recommendedDo;

class RecommendScreen extends StatefulWidget {
  const RecommendScreen({super.key, required this.store, this.now = DateTime.now});
  final PlanStore store;
  final DateTime Function() now;

  @override
  State<RecommendScreen> createState() => _RecommendScreenState();
}

class _RecommendScreenState extends State<RecommendScreen> {
  var _kind = PlanKind.doIt;
  final _picked = <String>{}; // 고른 이름 — DO·DON'T를 오가도 남는다
  var _saving = false;
  String? _note;
  bool _error = false;

  PlanStore get s => widget.store;

  /// 지금 있는 계획 이름 열쇠 → 평일 계획인가(false = 주말에만).
  Map<String, bool> get _have => {for (final i in s.current) planNameKey(i.title): i.weekday};

  /// 기존 평일 계획 뒤에 고른 것을 추천 목록 순서로 — DO 묶음 다음 DON'T 묶음(평일 편집 화면과 같은 순서).
  List<PlanRow> _rows() => [
        for (final k in PlanKind.values) ...[
          for (final i in s.weekdayItems)
            if (i.kind == k) (i.id, i.title, i.kind),
          for (final (_, items) in recommendedOf(k))
            for (final (title, _) in items)
              if (_picked.contains(title)) (null, title, k),
        ],
      ];

  Future<void> _add() async {
    final n = _picked.length;
    setState(() => _saving = true);
    String? error;
    try {
      error = await s.saveItems(_rows(), widget.now());
    } on Object catch (e) {
      logError('추천 계획 넣기 실패', e);
      error = '저장하지 못했습니다';
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      _error = error != null;
      _note = error ?? '$n개를 평일 계획에 넣었습니다';
      if (error == null) _picked.clear();
    });
  }

  void _toggle(String title) => setState(() {
        if (!_picked.remove(title)) _picked.add(title);
        _note = null;
      });

  Widget _tile(ThemeData theme, Recommended r, bool? weekday) {
    final (title, minutes) = r;
    final label = weekday == null
        ? (minutes == null ? null : '$minutes분')
        : weekday
            ? '평일 계획에 있음'
            : '주말 계획에 있음';
    return CheckboxListTile(
      key: ValueKey('recommend-$title'),
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      value: weekday != null || _picked.contains(title),
      onChanged: weekday != null || s.broken || _saving ? null : (_) => _toggle(title),
      title: Text(title),
      secondary: label == null
          ? null
          : Text(label, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.outline)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall;
    final have = _have;
    return Scaffold(
      appBar: AppBar(title: const Text("추천 DO · DON'T"), actions: const [AppMenu()]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (s.broken)
          Text('계획 파일을 읽지 못했습니다 — 저장을 막아 두었습니다',
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.error)),
        Text('마음에 드는 것을 고른 뒤 아래 버튼을 누르면 평일 계획에 들어갑니다. 처음에는 한두 개만 고르는 것이 좋습니다.', style: small),
        const SizedBox(height: 4),
        Text('여기 없는 계획도 설정 → 평일 계획에서 자유롭게 넣고, 이름 바꾸기·순서·지우기를 할 수 있습니다.', style: small),
        const SizedBox(height: 4),
        Text('지금 ${s.current.length}개 · 평일·주말을 합쳐 최대 $maxPlanItems개', style: small),
        const SizedBox(height: 10),
        Wrap(spacing: 6, children: [
          for (final k in PlanKind.values)
            ChoiceChip(
              label: Text(k == PlanKind.dont ? "DON'T" : 'DO'),
              selected: _kind == k,
              onSelected: (_) => setState(() => _kind = k),
            ),
        ]),
        for (final (group, items) in recommendedOf(_kind)) ...[
          Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 2),
            child: Text(group, style: theme.textTheme.titleSmall),
          ),
          for (final r in items) _tile(theme, r, have[planNameKey(r.$1)]),
        ],
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (_note != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(_note!, style: small?.copyWith(color: _error ? theme.colorScheme.error : null)),
              ),
            FilledButton(
              key: const ValueKey('recommend-add'),
              onPressed: _picked.isEmpty || s.broken || _saving ? null : _add,
              child: Text('평일 계획에 넣기 (${_picked.length})'),
            ),
          ]),
        ),
      ),
    );
  }
}
