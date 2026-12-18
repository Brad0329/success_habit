// F-117 친구 채팅 — 서버 쪽 동작을 가짜 Firestore·Auth로(Firebase를 초기화하지 않는다).
// 안 읽은 수·처음 받기 100개·방 만들기/들어가기/나가기·보내기. 폰 쪽 값은 실제 settings/chat_*.txt를 읽어 본다.
import 'dart:io';
import 'dart:math';

import 'package:chaerok/app_paths.dart';
import 'package:chaerok/chat.dart';
import 'package:chaerok/chat_local.dart';
import 'package:chaerok/chat_room.dart';
import 'package:chaerok/log.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';

const me = 'me-uid';
const room = 'ABCD2345';

ChatLocal localIn(Directory root) {
  final p = AppPaths(root.path);
  return ChatLocal(roomFile: p.chatRoom, nameFile: p.chatName, readFile: p.chatRead);
}

MockFirebaseAuth signedIn([String uid = me]) => MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: uid, isAnonymous: true));

/// [room]에 메시지 하나 — [ms] 밀리초 시각.
Future<void> put(FakeFirebaseFirestore db, String uid, int ms, [String text = '응원']) => db
    .collection('rooms')
    .doc(room)
    .collection('messages')
    .add({'uid': uid, 'name': uid, 'text': text, 'at': Timestamp.fromMillisecondsSinceEpoch(ms)});

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 30));

/// 계획 폴더 아래 파일 목록(쓰기 0 확인용).
List<String> plansFiles(Directory root) {
  final d = Directory('${root.path}/plans');
  return d.existsSync() ? [for (final f in d.listSync(recursive: true)) f.path] : const [];
}

void main() {
  late Directory tmp;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('chaerok_chat_room');
    initLog(tmp);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<(ChatKit, FakeFirebaseFirestore)> roomKit({int? readMs}) async {
    final local = localIn(tmp)..setRoom(room, '나');
    if (readMs != null) local.setRead(readMs);
    final db = FakeFirebaseFirestore();
    await db.collection('rooms').doc(room).set({'createdAt': Timestamp.now(), 'createdBy': 'x'});
    final kit = ChatKit(local);
    addTearDown(kit.dispose);
    return (kit, db);
  }

  group('안 읽은 수', () {
    test('읽은 시각보다 늦은 남의 메시지만 센다(내 것·같은 시각·이전 것은 세지 않음)', () async {
      final (kit, db) = await roomKit(readMs: 1000);
      await put(db, 'friend', 900); // 이전
      await put(db, 'friend', 1000); // 읽은 그 메시지
      await put(db, 'friend', 1001);
      await put(db, 'friend2', 2000);
      await put(db, me, 3000); // 내 것
      await kit.connect(db, signedIn());
      await settle();
      expect(kit.unread.value, '2');
      await put(db, 'friend', 4000);
      await settle();
      expect(kit.unread.value, '3');
    });

    test('남의 메시지가 120개면 99+ (100개에서 세기를 멈춘다)', () async {
      final (kit, db) = await roomKit(readMs: 0);
      for (var i = 1; i <= 120; i++) {
        await put(db, 'friend', i * 10);
      }
      await kit.connect(db, signedIn());
      await settle();
      expect(kit.unread.value, '99+');
    });

    test('채팅 화면을 열면 0(표시 없음) — 닫으면 다시 센다', () async {
      final (kit, db) = await roomKit(readMs: 1000);
      await put(db, 'friend', 2000);
      await kit.connect(db, signedIn());
      await settle();
      expect(kit.unread.value, '1');
      kit.screenOpened();
      expect(kit.unread.value, isNull);
      kit.screenClosed();
      await settle();
      expect(kit.unread.value, '1');
    });

    test('markRead: 마지막 메시지 시각을 chat_read.txt에 쓰고, 그 뒤로는 0', () async {
      final (kit, db) = await roomKit(readMs: 1000);
      await put(db, 'friend', 2000);
      await put(db, 'friend', 5000);
      await kit.connect(db, signedIn());
      kit.screenOpened();
      final page = await kit.messages(chatPageLimit).first;
      kit.markRead(page.messages);
      expect(AppPaths(tmp.path).chatRead.readAsStringSync(), '5000');
      kit.screenClosed();
      await settle();
      expect(kit.unread.value, isNull);
    });

    test('깨진 chat_read.txt → 안 읽은 수를 보이지 않음, 파일 그대로', () async {
      final (_, db) = await roomKit();
      final p = AppPaths(tmp.path);
      p.chatRead.writeAsStringSync('어제');
      final broken = ChatKit(localIn(tmp));
      addTearDown(broken.dispose);
      await put(db, 'friend', 2000);
      await broken.connect(db, signedIn());
      await settle();
      expect(broken.unread.value, isNull);
      expect(p.chatRead.readAsStringSync(), '어제');
    });
  });

  group('처음 받기', () {
    Future<ChatKit> withMessages(int n) async {
      final (kit, db) = await roomKit();
      for (var i = 1; i <= n; i++) {
        await put(db, 'friend', i * 10, '$i');
      }
      await kit.connect(db, signedIn());
      return kit;
    }

    test('150개면 최근 100개(51~150) + 50개 더 있음 / 더 보기(200) → 150개, 더 없음', () async {
      final kit = await withMessages(150);
      final first = await kit.messages(chatPageLimit).first;
      expect(first.messages.length, 100);
      expect((first.messages.first.text, first.messages.last.text), ('51', '150'));
      expect((first.more, first.hidden), (true, 50));
      final all = await kit.messages(chatPageLimit * 2).first;
      expect((all.messages.length, all.more), (150, false));
    });

    test('100개면 더 없음(전체 건수가 같다)', () async {
      final p100 = await (await withMessages(100)).messages(chatPageLimit).first;
      expect((p100.messages.length, p100.more, p100.hidden), (100, false, 0));
    });

    test('99개면 더 없음', () async {
      final p99 = await (await withMessages(99)).messages(chatPageLimit).first;
      expect((p99.messages.length, p99.more), (99, false));
    });
  });

  group('방', () {
    test('방 만들기: rooms/{코드}{createdAt, createdBy}·members/{uid}{name, joinedAt}, 폰에 코드·닉네임 / plans 쓰기 0', () async {
      final db = FakeFirebaseFirestore();
      final kit = ChatKit(localIn(tmp), random: Random(1));
      addTearDown(kit.dispose);
      await kit.connect(db, signedIn());
      expect(await kit.create('  민수 '), isNull);
      final code = kit.local.room!;
      expect(isInviteCode(code), isTrue);
      final r = (await db.collection('rooms').doc(code).get()).data()!;
      expect(r.keys.toSet(), {'createdAt', 'createdBy'});
      expect(r['createdBy'], me);
      final m = (await db.collection('rooms').doc(code).collection('members').doc(me).get()).data()!;
      expect(m.keys.toSet(), {'name', 'joinedAt'});
      expect(m['name'], '민수');
      final again = localIn(tmp);
      expect((again.room, again.name), (code, '민수'));
      expect(plansFiles(tmp), isEmpty);
    });

    test('들어가기: 소문자·공백 코드로 찾는다 / 형식이 틀리면 찾지 않고 "코드를 확인해 주세요" / 없는 방', () async {
      final db = FakeFirebaseFirestore();
      await db.collection('rooms').doc(room).set({'createdAt': Timestamp.now(), 'createdBy': 'friend'});
      final kit = ChatKit(localIn(tmp));
      addTearDown(kit.dispose);
      await kit.connect(db, signedIn());
      expect(await kit.join('abcd234', '민수'), codeInvalidText);
      expect(await kit.join('ZZZZ2345', '민수'), roomNotFoundText);
      expect(kit.local.room, isNull);
      expect(await kit.join(' abcd2345  ', '민수'), isNull);
      expect(kit.local.room, room);
      expect((await db.collection('rooms').doc(room).collection('members').doc(me).get()).exists, isTrue);
    });

    test('닉네임 1~12자가 아니면 만들기·들어가기 거부', () async {
      final db = FakeFirebaseFirestore();
      final kit = ChatKit(localIn(tmp));
      addTearDown(kit.dispose);
      await kit.connect(db, signedIn());
      expect(await kit.create(' '), nameInvalidText);
      expect(await kit.create('가' * 13), nameInvalidText);
      expect(kit.local.room, isNull);
    });

    test('방 나가기: 내 member 문서와 chat_*.txt 셋을 지운다 / 내 메시지는 남는다', () async {
      final (kit, db) = await roomKit(readMs: 10);
      await db.collection('rooms').doc(room).collection('members').doc(me).set({'name': '나', 'joinedAt': Timestamp.now()});
      await put(db, me, 20);
      await kit.connect(db, signedIn());
      kit.leave();
      await settle();
      final p = AppPaths(tmp.path);
      expect([p.chatRoom.existsSync(), p.chatName.existsSync(), p.chatRead.existsSync()], [false, false, false]);
      expect((await db.collection('rooms').doc(room).collection('members').doc(me).get()).exists, isFalse);
      expect((await db.collection('rooms').doc(room).collection('messages').get()).size, 1);
      expect(plansFiles(tmp), isEmpty);
    });

    test('닉네임 바꾸기: 폰·member 문서는 새 이름, 그 뒤 메시지부터 새 이름', () async {
      final (kit, db) = await roomKit();
      await db.collection('rooms').doc(room).collection('members').doc(me).set({'name': '나', 'joinedAt': Timestamp.now()});
      await kit.connect(db, signedIn());
      kit.send('전');
      expect(kit.rename(' 새이름 '), isNull);
      kit.send('후');
      await settle();
      expect(localIn(tmp).name, '새이름');
      expect((await db.collection('rooms').doc(room).collection('members').doc(me).get()).data()!['name'], '새이름');
      final msgs = (await db.collection('rooms').doc(room).collection('messages').orderBy('at').get()).docs.map((d) => d.data()).toList();
      expect(msgs.map((m) => (m['text'], m['name'])), [('전', '나'), ('후', '새이름')]);
    });
  });

  group('보내기', () {
    test('앞뒤 공백을 뺀 1~500자만 간다 — 키는 uid·name·text·at뿐', () async {
      final (kit, db) = await roomKit();
      await kit.connect(db, signedIn());
      expect(kit.send('   '), isFalse);
      expect(kit.send('가' * 501), isFalse);
      expect(kit.send('  힘내 '), isTrue);
      expect(kit.send('가' * 500), isTrue);
      await settle();
      final docs = (await db.collection('rooms').doc(room).collection('messages').get()).docs.map((d) => d.data()).toList();
      expect(docs.length, 2);
      expect(docs.map((d) => d['text']).toSet(), {'힘내', '가' * 500});
      for (final d in docs) {
        expect(d.keys.toSet(), {'uid', 'name', 'text', 'at'});
        expect((d['uid'], d['name']), (me, '나'));
        expect(d['at'], isA<Timestamp>());
      }
      expect(plansFiles(tmp), isEmpty);
    });
  });

  test('연결 실패: Firebase 초기화 실패면 failed, 방 만들기는 "연결하지 못했습니다"', () async {
    final kit = ChatKit(localIn(tmp));
    addTearDown(kit.dispose);
    kit.unavailable();
    expect(kit.status, ChatStatus.failed);
    expect(await kit.create('민수'), chatConnectFailedText);
    expect(kit.local.room, isNull);
  });
}
