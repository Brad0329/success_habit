/// F-117 친구 채팅의 규칙 — 초대 코드·글·닉네임 길이·안 읽은 수 글. 화면·서버와 따로 둬 바로 테스트한다.
/// 상한 값의 근거는 docs/requirements/채팅.md(2026-12-17). 서버 쪽 같은 상한은 `app/firebase/firestore.rules`가 다시 지킨다.
library;

import 'dart:math';

/// 초대 코드에 쓰는 글자 — 헷갈리는 `0 O 1 I L`을 뺀 대문자·숫자 31자(규칙 파일의 정규식과 같다).
const inviteCodeAlphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

/// 초대 코드 글자 수(딱 이 길이만 받는다).
const maxInviteCodeChars = 8;

/// 닉네임 최대 글자 수(앞뒤 공백을 뺀 뒤 1자 이상).
const maxChatNameChars = 12;

/// 메시지 최대 글자 수(앞뒤 공백을 뺀 뒤 1자 이상).
const maxChatMessageChars = 500;

/// 채팅 화면을 처음 열 때 받는 최근 메시지 수 — [더 보기]마다 이만큼 더.
const chatPageLimit = 100;

/// 안 읽은 메시지를 세는 상한 — 여기에 닿으면 `99+`(세다 멈춘 것을 글로 보인다).
const maxUnreadCount = 100;

const codeInvalidText = '코드를 확인해 주세요';
const nameInvalidText = '닉네임은 1~$maxChatNameChars자입니다';

/// 새 초대 코드 — [inviteCodeAlphabet]에서 [maxInviteCodeChars]자.
String newInviteCode(Random random) =>
    String.fromCharCodes([for (var i = 0; i < maxInviteCodeChars; i++) inviteCodeAlphabet.codeUnitAt(random.nextInt(inviteCodeAlphabet.length))]);

/// 들어가기 칸의 글 → 찾을 코드. 앞뒤 공백을 빼고 대문자로. 길이·글자가 틀리면 null(찾지 않는다).
String? normalizeInviteCode(String input) {
  final c = input.trim().toUpperCase();
  return isInviteCode(c) ? c : null;
}

/// 저장된 코드가 형식에 맞는가(정확히 [maxInviteCodeChars]자, 허용 글자만).
bool isInviteCode(String c) => c.length == maxInviteCodeChars && c.split('').every(inviteCodeAlphabet.contains);

/// 보낼 글 — 앞뒤 공백을 뺀 글이 1~[maxChatMessageChars]자면 그 글, 아니면 null(보내지 않는다).
String? chatMessageText(String input) {
  final t = input.trim();
  return t.isEmpty || t.length > maxChatMessageChars ? null : t;
}

/// 닉네임 — 앞뒤 공백을 뺀 글이 1~[maxChatNameChars]자면 그 글, 아니면 null.
String? chatName(String input) {
  final t = input.trim();
  return t.isEmpty || t.length > maxChatNameChars ? null : t;
}

/// 안 읽은 수 글 — [others] = 받은 것 중 남의 메시지 수, [fetched] = 받은 메시지 수(최대 [maxUnreadCount]).
/// 상한에 닿았으면 더 있을 수 있어 `99+`. 0이면 null(표시 없음).
String? unreadLabel(int others, int fetched) {
  if (fetched >= maxUnreadCount) return '${maxUnreadCount - 1}+';
  return others == 0 ? null : '$others';
}
