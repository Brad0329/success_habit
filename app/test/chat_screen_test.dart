// F-117 친구 채팅 화면 — 눈으로 안 보이는 동작만(코드 확인 글·보내기 버튼·500자 막기·처음 100개·읽음 처리·⋯ 메뉴 숫자/점).
// 모양·배치·색은 사용자 실테스트. Firebase는 초기화하지 않고 가짜 Firestore·Auth를 넣는다.
import 'dart:io';

import 'package:chaerok/app_menu.dart';
import 'package:chaerok/app_paths.dart';
import 'package:chaerok/chat.dart';
import 'package:chaerok/chat_local.dart';
import 'package:chaerok/chat_room.dart';
import 'package:chaerok/chat_screen.dart';
import 'package:chaerok/log.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const me = 'me-uid';
const room = 'ABCD2345';

void main() {
  late Directory tmp;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('chaerok_chat_screen');
    initLog(tmp);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  ChatLocal local() {
    final p = AppPaths(tmp.path);
    return ChatLocal(roomFile: p.chatRoom, nameFile: p.chatName, readFile: p.chatRead);
  }

  /// 방이 있는 가짜 서버 + 메시지 [n]개(남의 것, i*10 밀리초).
  Future<FakeFirebaseFirestore> server({int n = 0}) async {
    final db = FakeFirebaseFirestore();
    await db.collection('rooms').doc(room).set({'createdAt': Timestamp.now(), 'createdBy': 'friend'});
    for (var i = 1; i <= n; i++) {
      await db.collection('rooms').doc(room).collection('messages').add(
          {'uid': 'friend', 'name': '친구', 'text': 'm$i', 'at': Timestamp.fromMillisecondsSinceEpoch(i * 10)});
    }
    return db;
  }

  Future<ChatKit> kitWith(WidgetTester t, FakeFirebaseFirestore db) async {
    final kit = ChatKit(local());
    addTearDown(kit.dispose);
    await t.runAsync(() => kit.connect(db, MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: me, isAnonymous: true))));
    return kit;
  }

  /// 바닥 화면 + ⋯ 메뉴(채팅 입구·안 읽은 수).
  Widget app(ChatKit kit) => MaterialApp(
        builder: (_, child) => AppNav(
          openPlan: (c) => Navigator.of(c).popUntil((r) => r.isFirst),
          openChat: (c) => Navigator.of(c).push(MaterialPageRoute<void>(builder: (_) => ChatScreen(kit: kit))),
          chatUnread: kit.unread,
          child: child!,
        ),
        home: Scaffold(appBar: AppBar(title: const Text('바닥'), actions: const [AppMenu(current: AppMenuItem.plan)])),
      );

  Future<void> openChat(WidgetTester t) async {
    await t.tap(find.byTooltip('메뉴').last);
    await t.pumpAndSettle();
    await t.tap(find.text('채팅').last);
    await t.pumpAndSettle();
  }

  bool dot(WidgetTester t) => t.widget<Badge>(find.byKey(const ValueKey('menu-dot')).first).isLabelVisible;

  testWidgets('방 없음: 7자 코드 → "코드를 확인해 주세요"·방 그대로 / 소문자·공백 코드 → 그 방에 들어감', (t) async {
    final db = await t.runAsync(server);
    final kit = await kitWith(t, db!);
    await t.pumpWidget(MaterialApp(home: ChatScreen(kit: kit)));
    await t.pumpAndSettle();
    expect(find.text(chatNoticeText), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('chat-name')), '민수');
    await t.enterText(find.byKey(const ValueKey('chat-code')), ' abcd234 ');
    await t.tap(find.byKey(const ValueKey('chat-join')));
    await t.pumpAndSettle();
    expect(find.text(codeInvalidText), findsOneWidget);
    expect(kit.local.room, isNull);
    await t.enterText(find.byKey(const ValueKey('chat-code')), ' abcd2345 ');
    await t.runAsync(() async {
      await t.tap(find.byKey(const ValueKey('chat-join')));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await t.pumpAndSettle();
    expect(kit.local.room, room);
    expect(find.byKey(const ValueKey('chat-input')), findsOneWidget);
  });

  testWidgets('보내기: 0자·공백뿐이면 버튼 꺼짐 / 글이 있으면 켜짐 / 501자를 넣으면 입력칸이 500자에서 막는다', (t) async {
    final db = await t.runAsync(server);
    local().setRoom(room, '나');
    final kit = await kitWith(t, db!);
    await t.pumpWidget(MaterialApp(home: ChatScreen(kit: kit)));
    await t.pumpAndSettle();
    IconButton send() => t.widget<IconButton>(find.byKey(const ValueKey('chat-send')));
    expect(send().onPressed, isNull);
    await t.enterText(find.byKey(const ValueKey('chat-input')), '   ');
    await t.pump();
    expect(send().onPressed, isNull);
    await t.enterText(find.byKey(const ValueKey('chat-input')), '힘내');
    await t.pump();
    expect(send().onPressed, isNotNull);
    await t.enterText(find.byKey(const ValueKey('chat-input')), '가' * 501);
    await t.pump();
    expect(t.widget<TextField>(find.byKey(const ValueKey('chat-input'))).controller!.text.length, maxChatMessageChars);
  });

  int shown(WidgetTester t) =>
      (t.widget<ListView>(find.byKey(const ValueKey('chat-list'))).childrenDelegate as SliverChildBuilderDelegate).childCount!;

  testWidgets('처음 받기: 150개면 100개 + "이전 메시지 50개 더 있음" / 더 보기 → 150개, 문구 없음', (t) async {
    final db = await t.runAsync(() => server(n: 150));
    local().setRoom(room, '나');
    final kit = await kitWith(t, db!);
    await t.pumpWidget(MaterialApp(home: ChatScreen(kit: kit)));
    await t.pumpAndSettle();
    expect(shown(t), 101); // 100개 + 맨 위 더 보기 줄
    // 맨 위(오래된 쪽)는 위로 올려야 지어진다 — 아래가 최신인 reverse 목록.
    await t.dragUntilVisible(find.byKey(const ValueKey('chat-more')), find.byKey(const ValueKey('chat-list')), const Offset(0, 600));
    expect(find.text('이전 메시지 50개 더 있음 · 더 보기'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('chat-more')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-more')), findsNothing);
    expect(shown(t), 150);
  });

  testWidgets('처음 받기: 100개면 문구 없음', (t) async {
    final db = await t.runAsync(() => server(n: 100));
    local().setRoom(room, '나');
    final kit = await kitWith(t, db!);
    await t.pumpWidget(MaterialApp(home: ChatScreen(kit: kit)));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-more')), findsNothing);
    expect(shown(t), 100);
  });

  testWidgets('안 읽은 수: ⋯ 점·채팅 줄 숫자 2 → 채팅 화면을 열면 0이 되고 chat_read.txt = 마지막 메시지 시각', (t) async {
    final db = await t.runAsync(() => server(n: 3));
    local()
      ..setRoom(room, '나')
      ..setRead(10);
    final kit = await kitWith(t, db!);
    await t.pumpWidget(app(kit));
    await t.pumpAndSettle();
    expect(kit.unread.value, '2');
    expect(dot(t), isTrue);
    await t.tap(find.byTooltip('메뉴').last);
    await t.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const ValueKey('menu-chat-unread')), matching: find.text('2')), findsOneWidget);
    await t.tap(find.text('채팅').last);
    await t.pumpAndSettle();
    expect(kit.unread.value, isNull);
    expect(AppPaths(tmp.path).chatRead.readAsStringSync(), '30');
    await t.pageBack();
    await t.pumpAndSettle();
    expect(kit.unread.value, isNull);
    expect(dot(t), isFalse);
  });

  // 버그(2026-12-18 사용자 "위젯의 빨간점 안나오는거 같다"): 채팅 화면을 연 채 홈으로 나가면 화면이 닫히지 않아 '읽는 중'으로 남았다 —
  // 안 읽은 수를 세지 않고(위젯 점이 안 켜짐) 새 메시지를 읽은 것으로 썼다. 앱이 뒤로 가면 읽는 중이 아니다.
  testWidgets('채팅 화면을 연 채 앱이 뒤로 가면: 새 남의 메시지는 안 읽은 것(읽은 시각 그대로, 숫자 1) / 다시 앞으로 오면 읽음', (t) async {
    final db = await t.runAsync(() => server(n: 3));
    local()
      ..setRoom(room, '나')
      ..setRead(30);
    final kit = await kitWith(t, db!);
    await t.pumpWidget(app(kit));
    await t.pumpAndSettle();
    await openChat(t);
    final read = AppPaths(tmp.path).chatRead;
    expect(read.readAsStringSync(), '30');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pumpAndSettle();
    await t.runAsync(() => db.collection('rooms').doc(room).collection('messages').add(
        {'uid': 'friend', 'name': '친구', 'text': '뒤에서 온 글', 'at': Timestamp.fromMillisecondsSinceEpoch(40)}));
    await t.pumpAndSettle();
    expect(read.readAsStringSync(), '30');
    expect(kit.unread.value, '1');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(read.readAsStringSync(), '40');
    expect(kit.unread.value, isNull);
  });

  testWidgets('깨진 chat_read.txt → 점·숫자 없음, 파일 그대로 / 채팅 화면을 열면 새 시각으로 덮어쓴다', (t) async {
    final db = await t.runAsync(() => server(n: 3));
    local().setRoom(room, '나');
    final p = AppPaths(tmp.path);
    p.chatRead.writeAsStringSync('abc');
    final kit = await kitWith(t, db!);
    await t.pumpWidget(app(kit));
    await t.pumpAndSettle();
    expect(kit.unread.value, isNull);
    expect(dot(t), isFalse);
    expect(p.chatRead.readAsStringSync(), 'abc');
    await openChat(t);
    expect(p.chatRead.readAsStringSync(), '30');
  });

  testWidgets('방 나가기(확인 창) → 셋 다 지우고 방 없음 화면', (t) async {
    final db = await t.runAsync(server);
    local()
      ..setRoom(room, '나')
      ..setRead(5);
    final kit = await kitWith(t, db!);
    await t.pumpWidget(MaterialApp(home: ChatScreen(kit: kit)));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('chat-room-menu')));
    await t.pumpAndSettle();
    await t.tap(find.text('방 나가기'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('chat-leave-ok')));
    await t.pumpAndSettle();
    final p = AppPaths(tmp.path);
    expect([p.chatRoom.existsSync(), p.chatName.existsSync(), p.chatRead.existsSync()], [false, false, false]);
    expect(find.byKey(const ValueKey('chat-create')), findsOneWidget);
  });

  testWidgets('연결 실패면 "연결하지 못했습니다"', (t) async {
    final kit = ChatKit(local());
    addTearDown(kit.dispose);
    kit.unavailable();
    await t.pumpWidget(MaterialApp(home: ChatScreen(kit: kit)));
    await t.pumpAndSettle();
    expect(find.text(chatConnectFailedText), findsOneWidget);
  });
}
