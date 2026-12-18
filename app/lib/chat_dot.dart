/// F-118 채팅 새 메시지 — 홈 화면 위젯의 빨간 점. 산출물 `widget/chat_dot.txt`가 있으면 점, 없으면 점 없음
/// (내용은 켠 시각 밀리초 한 줄 — 위젯 `PlanWidget.kt`는 있는지만 본다. 사용자 데이터 아님, SCHEMA 변경 이력 2026-12-18).
///
/// 켜고 끄는 때는 [ChatKit](`chat_room.dart`)이 정한다: 남의 새 메시지를 1개 이상 세면 켜고, 채팅 화면을 열 때·방을 나갈 때 끈다.
/// 앱이 살아 있을 때만 돈다(백그라운드 작업 없음 — 2026-12-18 사용자가 Kotlin 의존성 추가를 거절).
/// 쓰기·지우기 실패는 로그 1줄 — 점이 틀려도 채팅·계획은 그대로. 로그에는 메시지 글·닉네임·코드를 쓰지 않는다.
library;

import 'dart:io';

import 'atomic_file.dart';
import 'log.dart';

class ChatDot {
  ChatDot(this.file, {required this.refresh}) : _on = file.existsSync();

  final File file;

  /// 위젯 다시 그리기(안드로이드 채널 — main이 `widget_summary.dart`의 `refreshWidget`을 넘긴다. 채팅 파일은 계획 쪽 파일을
  /// import하지 않는다 — `chat_test` 소스 훑기). 테스트는 가짜를 넘긴다.
  final Future<void> Function() refresh;

  /// 파일이 있다고 아는 상태 — 같은 상태로 다시 부르면 쓰기·다시 그리기 0.
  bool _on;

  Future<void> _queue = Future.value();

  /// 줄 선 쓰기·지우기가 다 끝날 때(테스트용).
  Future<void> get idle => _queue;

  /// 점 켜기 — 이미 켜져 있으면 아무것도 안 한다.
  void on() {
    if (_on) return;
    _on = true;
    _queue = _queue.then((_) => _write());
  }

  /// 점 끄기 — 이미 꺼져 있으면 아무것도 안 한다.
  void off() {
    if (!_on) return;
    _on = false;
    _queue = _queue.then((_) => _delete());
  }

  Future<void> _write() async {
    try {
      await file.parent.create(recursive: true);
      await writeAtomic(file, '${DateTime.now().millisecondsSinceEpoch}');
    } on Object catch (e, st) {
      // 다음 새 메시지 때 다시 켜 보게 상태를 되돌린다.
      _on = false;
      logError('채팅 점: 위젯 점 파일 쓰기 실패 — 점이 안 보일 수 있음(채팅·계획은 그대로)', e, st);
      return;
    }
    await _refresh();
  }

  Future<void> _delete() async {
    try {
      if (await file.exists()) await file.delete();
    } on Object catch (e, st) {
      // 파일이 남아 있으니 다음 끄기 때 다시 지워 보게 상태를 되돌린다.
      _on = true;
      logError('채팅 점: 위젯 점 파일 지우기 실패 — 점이 남아 보일 수 있음(채팅·계획은 그대로)', e, st);
      return;
    }
    await _refresh();
  }

  Future<void> _refresh() async {
    try {
      await refresh();
    } on Object catch (e, st) {
      logError('채팅 점: 위젯 다시 그리기 실패 — 다음 위젯 갱신 때 보인다', e, st);
    }
  }
}
