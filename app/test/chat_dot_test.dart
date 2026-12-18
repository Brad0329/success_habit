// F-118 위젯 빨간 점 — 안 읽은 수 세기(F-117)가 남의 새 메시지를 보면 widget/chat_dot.txt를 쓰고 위젯 다시 그리기,
// 채팅 화면을 열 때·방을 나갈 때 지운다, 깨진 chat_read.txt면 건드리지 않는다. 실제 파일을 읽어 본다(가짜 Firestore·Auth).
import 'dart:io';

import 'package:chaerok/app_paths.dart';
import 'package:chaerok/chat_dot.dart';
import 'package:chaerok/chat_local.dart';
import 'package:chaerok/chat_room.dart';
import 'package:chaerok/log.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';

const me = 'me-uid';
const room = 'ABCD2345';

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 30));

void main() {
  late Directory tmp;
  late AppPaths p;
  late FakeFirebaseFirestore db;
  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('chaerok_chat_dot');
    initLog(tmp);
    p = AppPaths(tmp.path);
    db = FakeFirebaseFirestore();
    await db.collection('rooms').doc(room).set({'createdAt': Timestamp.now(), 'createdBy': me, 'memberCount': 2});
    final members = db.collection('rooms').doc(room).collection('members');
    await members.doc(me).set({'name': '나', 'joinedAt': Timestamp.now()});
    await members.doc('friend').set({'name': '친구', 'joinedAt': Timestamp.now()});
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<void> put(String uid, int ms) =>
      db.collection('rooms').doc(room).collection('messages').add({'uid': uid, 'name': uid, 'text': '응원', 'at': Timestamp.fromMillisecondsSinceEpoch(ms)});

  /// 방에 들어가 있는 키트 + 다시 그리기 횟수.
  Future<(ChatKit, ChatDot, List<int>)> kit({String? read = '1000'}) async {
    final local = ChatLocal(roomFile: p.chatRoom, nameFile: p.chatName, readFile: p.chatRead)..setRoom(room, '나');
    if (read != null) p.chatRead.writeAsStringSync(read);
    final refreshes = <int>[];
    final dot = ChatDot(p.chatDot, refresh: () async => refreshes.add(1));
    final k = ChatKit(ChatLocal(roomFile: local.roomFile, nameFile: local.nameFile, readFile: local.readFile), dot: dot);
    addTearDown(k.dispose);
    await k.connect(db, MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: me, isAnonymous: true)));
    return (k, dot, refreshes);
  }

  test('남의 새 메시지가 오면 widget/chat_dot.txt가 생기고 위젯 다시 그리기 1회(둘째 메시지에도 1회 그대로)', () async {
    final (_, dot, refreshes) = await kit();
    await settle();
    expect(p.chatDot.existsSync(), isFalse);
    await put('friend', 2000);
    await settle();
    await dot.idle;
    expect(p.chatDot.existsSync(), isTrue);
    expect(int.tryParse(p.chatDot.readAsStringSync()), isNotNull, reason: '켠 시각 밀리초 한 줄');
    expect(refreshes.length, 1);
    await put('friend', 3000);
    await settle();
    await dot.idle;
    expect(refreshes.length, 1);
  });

  test('내 메시지만 오면 안 생김', () async {
    final (_, dot, refreshes) = await kit();
    await put(me, 2000);
    await put(me, 3000);
    await settle();
    await dot.idle;
    expect(p.chatDot.existsSync(), isFalse);
    expect(refreshes, isEmpty);
  });

  test('채팅 화면을 열면 지워짐(다시 그리기) — 열려 있는 동안 새 메시지에도 안 생김', () async {
    final (k, dot, refreshes) = await kit();
    await put('friend', 2000);
    await settle();
    await dot.idle;
    expect(p.chatDot.existsSync(), isTrue);
    k.screenOpened();
    await dot.idle;
    expect(p.chatDot.existsSync(), isFalse);
    expect(refreshes.length, 2);
    await put('friend', 3000);
    await settle();
    await dot.idle;
    expect(p.chatDot.existsSync(), isFalse);
  });

  test('방을 나가면 지워짐', () async {
    final (k, dot, _) = await kit();
    await put('friend', 2000);
    await settle();
    await dot.idle;
    expect(p.chatDot.existsSync(), isTrue);
    expect(await k.leave(), isNull);
    await dot.idle;
    expect(p.chatDot.existsSync(), isFalse);
  });

  test('깨진 chat_read.txt면 파일을 건드리지 않음 — 없으면 안 생기고, 있으면 바이트 그대로', () async {
    final (_, dot, refreshes) = await kit(read: '어제');
    await put('friend', 2000);
    await settle();
    await dot.idle;
    expect(p.chatDot.existsSync(), isFalse);

    p.chatDot.parent.createSync(recursive: true);
    p.chatDot.writeAsStringSync('42');
    final (_, dot2, refreshes2) = await kit(read: '어제');
    await put('friend', 3000);
    await settle();
    await dot2.idle;
    expect(p.chatDot.readAsStringSync(), '42');
    expect([...refreshes, ...refreshes2], isEmpty);
  });
}
