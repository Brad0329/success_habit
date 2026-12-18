/// F-117 채팅의 폰 쪽 값 — `settings/chat_room.txt`(방 코드) · `chat_name.txt`(닉네임) · `chat_read.txt`(읽은 시각, 밀리초 정수).
/// settings/의 '값 하나에 파일 하나'(SCHEMA 변경 이력 2026-12-17). 비면 파일 없음, 방 나가기 때 셋 다 지운다.
///
/// 형식이 틀린 파일은 **깨진 파일** — 로그 1줄, 파일 바이트 그대로(덮어쓰기 0):
/// - 방·닉네임이 깨졌으면 [broken] — 채팅 화면은 "채팅 파일을 읽지 못했습니다"만 보이고 방 만들기·들어가기·나가기를 막는다.
/// - 읽은 시각이 깨졌으면 [readBroken] — 안 읽은 수·점을 보이지 않는다. 채팅 화면을 열 때만 새 시각으로 덮어쓴다([setRead]).
///
/// 로그에는 코드·닉네임을 쓰지 않는다(상태만).
library;

import 'dart:io';

import 'atomic_file.dart';
import 'chat.dart';
import 'log.dart';

class ChatLocal {
  ChatLocal({required this.roomFile, required this.nameFile, required this.readFile}) {
    _load();
  }

  final File roomFile;
  final File nameFile;
  final File readFile;

  /// 방 초대 코드 — 없으면 방 없음.
  String? room;

  /// 닉네임.
  String? name;

  /// 마지막으로 읽은 메시지의 서버 시각(밀리초) — 없으면 아직 읽은 것이 없다.
  int? readMs;

  /// 방·닉네임 파일이 깨졌다 — 쓰기를 막는다(파일 그대로).
  bool broken = false;

  /// 읽은 시각 파일이 깨졌다 — 안 읽은 수를 보이지 않는다.
  bool readBroken = false;

  static String? _text(File f, String label) {
    if (!f.existsSync()) return null;
    try {
      final t = f.readAsStringSync().trim();
      return t.isEmpty ? null : t;
    } on Object catch (e) {
      // "없음"으로 보이면 방이 사라진 줄 안다 — 깨진 것으로 두고 파일은 건드리지 않는다.
      logError('채팅: $label 파일을 읽지 못함(파일은 그대로 둠)', e);
      return '';
    }
  }

  void _load() {
    final r = _text(roomFile, '방 코드');
    final n = _text(nameFile, '닉네임');
    final d = _text(readFile, '읽은 시각');
    if (r != null && !isInviteCode(r)) {
      logError('채팅: 방 코드 파일 형식이 틀림(${r.length}자) — 깨진 파일, 그대로 둠');
      broken = true;
    }
    if (n != null && chatName(n) == null) {
      logError('채팅: 닉네임 파일 형식이 틀림(${n.length}자) — 깨진 파일, 그대로 둠');
      broken = true;
    }
    if (!broken) {
      room = r;
      name = n;
    }
    if (d != null) {
      final ms = int.tryParse(d);
      if (ms == null || ms < 0) {
        logError('채팅: 읽은 시각 파일이 숫자가 아님 — 안 읽은 수를 보이지 않음(파일 그대로, 채팅 화면을 열면 새로 씀)');
        readBroken = true;
      } else {
        readMs = ms;
      }
    }
  }

  void _write(File f, String? value, String label) {
    try {
      if (value == null) {
        if (f.existsSync()) f.deleteSync();
        return;
      }
      f.parent.createSync(recursive: true);
      writeAtomicSync(f, value);
    } on Object catch (e) {
      logError('채팅: $label 저장 실패', e);
      rethrow;
    }
  }

  /// 방에 들어간 뒤 — 코드와 닉네임을 함께 쓴다.
  void setRoom(String code, String nickname) {
    if (broken) throw StateError('채팅 파일이 깨져 쓰지 않는다');
    _write(roomFile, code, '방 코드');
    _write(nameFile, nickname, '닉네임');
    room = code;
    name = nickname;
  }

  void setName(String nickname) {
    if (broken) throw StateError('채팅 파일이 깨져 쓰지 않는다');
    _write(nameFile, nickname, '닉네임');
    name = nickname;
  }

  /// 읽은 시각 — 채팅 화면이 열려 있을 때만 부른다(깨진 파일도 여기서 덮어쓴다).
  void setRead(int ms) {
    if (!readBroken && readMs == ms) return;
    _write(readFile, '$ms', '읽은 시각');
    readMs = ms;
    readBroken = false;
  }

  /// 방 나가기 — 셋 다 지운다.
  void clear() {
    if (broken) throw StateError('채팅 파일이 깨져 쓰지 않는다');
    _write(roomFile, null, '방 코드');
    _write(nameFile, null, '닉네임');
    _write(readFile, null, '읽은 시각');
    room = null;
    name = null;
    readMs = null;
    readBroken = false;
  }
}
