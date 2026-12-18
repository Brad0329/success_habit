/// F-117 친구 채팅 — Firebase(익명 로그인 + Firestore)와 폰 쪽 값([ChatLocal])을 묶는다.
///
/// 서버 데이터(docs/SCHEMA.md 변경 이력 2026-12-17·18): `rooms/{코드}` `{createdAt, createdBy, memberCount}` ·
/// `rooms/{코드}/members/{uid}` `{name, joinedAt}` · `rooms/{코드}/messages/{id}` `{uid, name, text, at}`.
/// **서버로 가는 값은 닉네임·메시지 글·uid·시각뿐이다** — 이 파일은 계획·평가·수면 저장소를 읽지 않는다(`chat_test` 소스 훑기).
///
/// Firebase는 앱 시작 때 계획 화면을 띄운 뒤 `main.dart`가 초기화해 [connect]에 넘긴다. 실패하면 [unavailable] —
/// 채팅 화면만 "연결하지 못했습니다", 계획 기능은 그대로. 테스트는 가짜 Firestore·Auth를 [connect]에 넣는다.
/// 로그에는 메시지 글·닉네임·코드를 쓰지 않는다(건수·상태만).
///
/// `memberCount`(2026-12-18 F-117 바뀜) = members 문서 수 — 만들기 1, 들어가기 +1·나가기 −1을 member 문서 쓰기와 한 batch로.
/// 마지막 사람(서버의 수가 1)이 나가면 메시지를 [_deleteBatch]개씩 지운 뒤 마지막 batch에서 내 member 문서 + 방 문서를 지운다.
/// 규칙(`app/firebase/firestore.rules`)이 같은 것을 서버에서 다시 지킨다.
///
/// F-118 위젯 빨간 점([ChatDot]): 안 읽은 수 세기가 남의 새 메시지를 1개 이상 보면 켜고, 채팅 화면을 열 때·방을 나갈 때 끈다.
library;

import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import 'chat.dart';
import 'chat_dot.dart';
import 'chat_local.dart';
import 'log.dart';

/// 로그에 남길 오류 종류 — Firestore 오류 글에는 문서 경로(= 방 코드)가 들어갈 수 있어 글을 쓰지 않고 종류만.
String _errKind(Object e) => e is FirebaseException ? ' — ${e.plugin}/${e.code}' : ' — ${e.runtimeType}';

const chatConnectFailedText = '연결하지 못했습니다';
const roomNotFoundText = '방을 찾지 못했습니다';

/// 마지막 사람이 나갈 때 메시지를 한 번에 지우는 수 — Firestore batch 한 번의 쓰기 상한.
const _deleteBatch = 500;

enum ChatStatus { connecting, failed, ready }

/// 메시지 하나(화면용). [at]이 null이면 서버 시각을 아직 못 받은 것(보내는 중).
class ChatMessage {
  const ChatMessage({required this.uid, required this.name, required this.text, required this.at, required this.pending});

  final String uid;
  final String name;
  final String text;
  final DateTime? at;

  /// 서버에 아직 안 간 내 메시지.
  final bool pending;
}

/// 채팅 화면이 받는 한 번의 목록 — 오래된 것이 앞.
class ChatPage {
  const ChatPage(this.messages, {required this.more, this.hidden});

  final List<ChatMessage> messages;

  /// 받은 것보다 이전 메시지가 더 있다(받은 수가 요청한 수에 닿았다).
  final bool more;

  /// 더 있는 메시지 수(전체 건수 − 받은 수). 건수를 못 셌으면 null — 그래도 [more]는 보인다.
  final int? hidden;
}

class ChatKit extends ChangeNotifier {
  ChatKit(this.local, {Random? random, this.dot}) : _random = random ?? Random.secure();

  final ChatLocal local;
  final Random _random;

  /// F-118 위젯 빨간 점 — null이면 점을 다루지 않는다(테스트).
  final ChatDot? dot;

  FirebaseFirestore? _db;
  FirebaseAuth? _auth;

  ChatStatus status = ChatStatus.connecting;

  /// 익명 계정 uid — [ChatStatus.ready]일 때만.
  String? uid;

  /// ⋯ 메뉴의 안 읽은 수 글 — null이면 숫자·점을 보이지 않는다(0·깨진 읽은 시각·채팅 화면이 열려 있음·연결 전).
  final unread = ValueNotifier<String?>(null);

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _unreadSub;
  int _screens = 0;

  DocumentReference<Map<String, dynamic>> _roomRef(String code) => _db!.collection('rooms').doc(code);
  CollectionReference<Map<String, dynamic>> _messages(String code) => _roomRef(code).collection('messages');
  CollectionReference<Map<String, dynamic>> _members(String code) => _roomRef(code).collection('members');

  /// Firebase 초기화가 실패했다 — 다시 시도하지 않는다(앱을 다시 켜야 한다).
  void unavailable() {
    status = ChatStatus.failed;
    notifyListeners();
  }

  /// Firebase가 준비되면 부른다 — 익명 로그인 후 안 읽은 수 세기를 시작한다.
  Future<void> connect(FirebaseFirestore db, FirebaseAuth auth) async {
    _db = db;
    _auth = auth;
    await _signIn();
  }

  /// 로그인이 실패해 있으면(인터넷 없음 등) 채팅 화면을 열 때 다시 한다.
  Future<void> retry() async {
    if (status != ChatStatus.failed || _auth == null) return;
    status = ChatStatus.connecting;
    notifyListeners();
    await _signIn();
  }

  Future<void> _signIn() async {
    final auth = _auth!;
    try {
      final user = auth.currentUser ?? (await auth.signInAnonymously()).user;
      if (user == null) throw StateError('익명 로그인 결과에 계정이 없다');
      uid = user.uid;
      status = ChatStatus.ready;
      logInfo('채팅: 연결됨(방 ${local.room == null ? '없음' : '있음'})');
    } on Object catch (e) {
      status = ChatStatus.failed;
      logError('채팅: 익명 로그인 실패 — 채팅 화면에 연결하지 못했습니다${_errKind(e)}');
    }
    _watchUnread();
    notifyListeners();
  }

  // ---- 안 읽은 수 ----

  /// 채팅 화면이 보이지 않는 동안 받은 목록 — 다시 보일 때 읽은 것으로 쓴다([markRead]).
  List<ChatMessage>? _seenLater;

  /// 채팅 화면이 열리고 닫힐 때 — 보이는 동안은 안 읽은 수를 보이지 않는다(읽고 있다).
  /// 채팅 화면을 연 채 앱이 뒤로 가면 화면이 [screenClosed]를 부른다(2026-12-18 버그 — 뒤에서도 '읽는 중'이라 위젯 점이 안 켜졌다).
  void screenOpened() {
    _screens++;
    dot?.off();
    final later = _seenLater;
    if (later != null) markRead(later);
    _watchUnread();
  }

  void screenClosed() {
    if (_screens > 0) _screens--;
    _watchUnread();
  }

  void _watchUnread() {
    unawaited(_unreadSub?.cancel());
    _unreadSub = null;
    final room = local.room;
    if (status != ChatStatus.ready || room == null || local.readBroken || _screens > 0) {
      unread.value = null;
      return;
    }
    // 저장한 시각은 밀리초인데 서버 시각은 마이크로초까지 있다 — "읽은 시각보다 늦은"을 1밀리초 뒤부터로 센다
    // (그러지 않으면 마지막으로 읽은 메시지가 다시 안 읽은 것으로 세어진다).
    final from = Timestamp.fromMillisecondsSinceEpoch((local.readMs ?? -1) + 1);
    _unreadSub = _messages(room)
        .where('at', isGreaterThanOrEqualTo: from)
        .orderBy('at')
        .limit(maxUnreadCount)
        .snapshots()
        .listen((s) {
      final others = s.docs.where((d) => d.data()['uid'] != uid).length;
      unread.value = unreadLabel(others, s.docs.length);
      if (others > 0) dot?.on();
    }, onError: (Object e) {
      unread.value = null;
      logError('채팅: 안 읽은 수 받기 실패 — 숫자를 보이지 않음${_errKind(e)}');
    });
  }

  /// 채팅 화면이 메시지를 받았을 때 — 마지막 메시지 시각을 읽은 시각으로 쓴다.
  /// 화면이 보이지 않으면(앱이 뒤로 감) 쓰지 않고 두었다가 다시 보일 때 쓴다 — 그동안 온 남의 메시지는 안 읽은 것으로 센다.
  void markRead(List<ChatMessage> messages) {
    if (_screens == 0) {
      _seenLater = messages;
      return;
    }
    _seenLater = null;
    final last = messages.map((m) => m.at).whereType<DateTime>().fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);
    if (last == null) return;
    try {
      local.setRead(last.millisecondsSinceEpoch);
    } on Object catch (e) {
      // 저장 실패는 setRead가 로그를 남겼다 — 화면은 계속 보인다(다음 메시지 때 다시 쓴다).
      logWarn('채팅: 읽은 시각을 못 써 다음에 다시 씀${_errKind(e)}');
    }
  }

  // ---- 방 ----

  /// 방 만들기 — 실패면 화면에 보일 글, 됐으면 null.
  Future<String?> create(String nameInput) async {
    final name = chatName(nameInput);
    if (name == null) return nameInvalidText;
    if (status != ChatStatus.ready || local.broken) return chatConnectFailedText;
    try {
      // 코드가 겹치면(31^8 중 하나) 다시 뽑는다 — 규칙도 있는 방 덮어쓰기를 거부한다.
      for (var n = 0; n < 3; n++) {
        final code = newInviteCode(_random);
        if ((await _roomRef(code).get()).exists) continue;
        // 방 문서(memberCount 1) + 내 member 문서를 한 batch로 — 규칙이 둘이 함께일 때만 받는다.
        final batch = _db!.batch()
          ..set(_roomRef(code), {'createdAt': FieldValue.serverTimestamp(), 'createdBy': uid, 'memberCount': 1})
          ..set(_members(code).doc(uid), _member(name));
        await batch.commit();
        _entered(code, name);
        logInfo('채팅: 방을 만듦');
        return null;
      }
      logError('채팅: 새 코드가 세 번 겹침 — 방을 만들지 않음');
      return chatConnectFailedText;
    } on Object catch (e) {
      logError('채팅: 방 만들기 실패${_errKind(e)}');
      return chatConnectFailedText;
    }
  }

  /// 초대 코드로 들어가기 — 실패면 화면에 보일 글, 됐으면 null. 코드 형식이 틀리면 찾지 않는다.
  Future<String?> join(String codeInput, String nameInput) async {
    final code = normalizeInviteCode(codeInput);
    if (code == null) return codeInvalidText;
    final name = chatName(nameInput);
    if (name == null) return nameInvalidText;
    if (status != ChatStatus.ready || local.broken) return chatConnectFailedText;
    try {
      if (!(await _roomRef(code).get()).exists) {
        logInfo('채팅: 들어가기 — 그 코드의 방이 없음');
        return roomNotFoundText;
      }
      // 내 member 문서 + memberCount +1을 한 batch로.
      final batch = _db!.batch()
        ..set(_members(code).doc(uid), _member(name))
        ..update(_roomRef(code), {'memberCount': FieldValue.increment(1)});
      await batch.commit();
      _entered(code, name);
      logInfo('채팅: 방에 들어감');
      return null;
    } on Object catch (e) {
      logError('채팅: 들어가기 실패${_errKind(e)}');
      return chatConnectFailedText;
    }
  }

  Map<String, Object?> _member(String name) => {'name': name, 'joinedAt': FieldValue.serverTimestamp()};

  void _entered(String code, String name) {
    local.setRoom(code, name);
    _watchUnread();
    notifyListeners();
  }

  /// 닉네임 바꾸기 — 그 뒤 메시지부터 새 이름(옛 메시지는 보낸 때 이름 그대로).
  String? rename(String nameInput) {
    final name = chatName(nameInput);
    if (name == null) return nameInvalidText;
    final room = local.room;
    if (room == null || status != ChatStatus.ready) return chatConnectFailedText;
    local.setName(name);
    // 인터넷이 없으면 연결될 때 간다 — 기다리지 않는다.
    unawaited(_members(room).doc(uid).update({'name': name}).then((_) {}, onError: (Object e) {
      logError('채팅: 서버의 닉네임 바꾸기 실패(폰에는 바뀜)${_errKind(e)}');
    }));
    notifyListeners();
    return null;
  }

  /// 방 나가기 — 실패면 화면에 보일 글, 됐으면 null. **서버를 기다린다**(남은 사람 수를 서버에서 읽어야 한다).
  /// 남은 사람이 2명 이상이면 내 member 문서 + memberCount −1, 나 하나면 메시지·member·방을 모두 지운다.
  /// 서버가 끝난 뒤에만 `settings/chat_*.txt` 셋을 지운다 — 실패(인터넷 없음·거부)면 폰 파일·방 그대로.
  Future<String?> leave() async {
    final room = local.room;
    if (room == null) return null;
    if (status != ChatStatus.ready || local.broken) return chatConnectFailedText;
    try {
      final snap = await _roomRef(room).get(const GetOptions(source: Source.server));
      if (!snap.exists) {
        // 방이 서버에 없다(콘솔에서 지운 옛 방 등) — 남길 것이 없으니 폰에서만 나간다.
        logWarn('채팅: 나가기 — 서버에 방이 없어 폰에서만 나감');
      } else if (snap.data()?['memberCount'] == 1) {
        await _leaveLast(room);
      } else {
        await _leaveOne(room);
      }
    } on Object catch (e) {
      logError('채팅: 방 나가기 실패 — 폰 파일·방 그대로${_errKind(e)}');
      return chatConnectFailedText;
    }
    local.clear();
    _seenLater = null;
    dot?.off();
    logInfo('채팅: 방을 나감');
    _watchUnread();
    notifyListeners();
    return null;
  }

  /// 남은 사람이 더 있을 때 — 내 member 문서 + memberCount −1을 한 batch로.
  Future<void> _leaveOne(String room) async {
    final batch = _db!.batch()
      ..delete(_members(room).doc(uid))
      ..update(_roomRef(room), {'memberCount': FieldValue.increment(-1)});
    await batch.commit();
  }

  /// 마지막 사람 — 메시지를 [_deleteBatch]개씩 지운 뒤 마지막 batch에서 내 member 문서 + 방 문서
  /// (Firestore는 문서를 지워도 하위 컬렉션이 남아 메시지를 먼저 지운다). 그 사이 누가 들어와 거부되면 보통 나가기로 다시 한다
  /// — 이미 지운 메시지는 돌아오지 않는다(2026-12-18 사용자에게 보여 준 가정).
  Future<void> _leaveLast(String room) async {
    var deleted = 0;
    try {
      while (true) {
        final page = await _messages(room).limit(_deleteBatch).get(const GetOptions(source: Source.server));
        if (page.docs.isEmpty) break;
        final batch = _db!.batch();
        for (final d in page.docs) {
          batch.delete(d.reference);
        }
        await batch.commit();
        deleted += page.docs.length;
      }
      final last = _db!.batch()
        ..delete(_members(room).doc(uid))
        ..delete(_roomRef(room));
      await last.commit();
      logInfo('채팅: 마지막 사람이 나가 방을 지움(메시지 $deleted개)');
    } on Object catch (e) {
      logWarn('채팅: 방 지우기 거부·실패(메시지 $deleted개 지운 뒤) — 보통 나가기로 다시 함${_errKind(e)}');
      await _leaveOne(room);
    }
  }

  // ---- 메시지 ----

  /// 보내기 — 앞뒤 공백을 뺀 글이 1~[maxChatMessageChars]자일 때만 간다(갔으면 true).
  /// 인터넷이 없으면 Firestore가 쥐고 있다가 연결되면 보낸다(화면에는 "보내는 중") — 기다리지 않는다.
  bool send(String input) {
    final text = chatMessageText(input);
    final room = local.room;
    final name = local.name;
    if (text == null || room == null || name == null || status != ChatStatus.ready) return false;
    unawaited(_messages(room)
        .add({'uid': uid, 'name': name, 'text': text, 'at': FieldValue.serverTimestamp()})
        .then((_) {}, onError: (Object e) {
      logError('채팅: 메시지 보내기 실패(${text.length}자)${_errKind(e)}');
    }));
    return true;
  }

  /// 앱바 `N명` — members 문서 수.
  Stream<int> memberCount() => _members(local.room!).snapshots().map((s) => s.size);

  /// 최근 [limit]개(오래된 것이 앞). 받은 수가 [limit]에 닿으면 전체 건수를 세어 [ChatPage.hidden]에.
  Stream<ChatPage> messages(int limit) => _messages(local.room!)
      .orderBy('at', descending: true)
      .limit(limit)
      .snapshots(includeMetadataChanges: true)
      .asyncMap((s) => _page(s, limit));

  Future<ChatPage> _page(QuerySnapshot<Map<String, dynamic>> s, int limit) async {
    final list = [
      for (final d in s.docs.reversed) _message(d),
    ];
    if (s.docs.length < limit) return ChatPage(list, more: false);
    try {
      final total = (await _messages(local.room!).count().get()).count;
      if (total == null) throw StateError('건수가 비어 옴');
      final hidden = total - list.length;
      return ChatPage(list, more: hidden > 0, hidden: hidden);
    } on Object catch (e) {
      // 건수를 몰라도 '더 있음'은 보인다(조용한 절단 금지) — 숫자만 뺀다.
      logError('채팅: 전체 메시지 건수 세기 실패 — 숫자 없이 더 있음만${_errKind(e)}');
      return ChatPage(list, more: true);
    }
  }

  ChatMessage _message(QueryDocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data();
    final at = m['at'];
    return ChatMessage(
      uid: m['uid'] is String ? m['uid'] as String : '',
      name: m['name'] is String ? m['name'] as String : '',
      text: m['text'] is String ? m['text'] as String : '',
      at: at is Timestamp ? at.toDate() : null,
      pending: d.metadata.hasPendingWrites,
    );
  }

  @override
  void dispose() {
    unawaited(_unreadSub?.cancel());
    unread.dispose();
    super.dispose();
  }
}
