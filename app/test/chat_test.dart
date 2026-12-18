// F-117 친구 채팅 — 규칙(초대 코드·글·닉네임·안 읽은 수 글)과 폰 쪽 파일(settings/chat_*.txt), 소스 훑기.
// 서버 쪽은 chat_room_test(가짜 Firestore), 화면은 chat_screen_test, 보안 규칙은 app/firebase(에뮬레이터).
import 'dart:io';
import 'dart:math';

import 'package:chaerok/app_paths.dart';
import 'package:chaerok/chat.dart';
import 'package:chaerok/chat_local.dart';
import 'package:chaerok/log.dart';
import 'package:flutter_test/flutter_test.dart';

ChatLocal localIn(Directory root) {
  final p = AppPaths(root.path);
  return ChatLocal(roomFile: p.chatRoom, nameFile: p.chatName, readFile: p.chatRead);
}

void main() {
  late Directory tmp;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('chaerok_chat');
    initLog(tmp);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  group('초대 코드', () {
    test('새 코드는 8자, 허용 글자만(1000개)', () {
      final r = Random(7);
      for (var i = 0; i < 1000; i++) {
        final c = newInviteCode(r);
        expect(c.length, 8);
        expect(c.split('').every(inviteCodeAlphabet.contains), isTrue, reason: c);
      }
      expect(inviteCodeAlphabet, 'ABCDEFGHJKMNPQRSTUVWXYZ23456789');
      for (final bad in ['0', 'O', '1', 'I', 'L']) {
        expect(inviteCodeAlphabet.contains(bad), isFalse, reason: bad);
      }
    });

    test('들어가기 칸: 소문자·앞뒤 공백은 대문자·공백 뺀 값으로 / 길이·글자가 틀리면 null', () {
      expect(normalizeInviteCode('  abcd2345 '), 'ABCD2345');
      expect(normalizeInviteCode('ABCD2345'), 'ABCD2345');
      expect(normalizeInviteCode('ABCD234'), isNull); // 7자
      expect(normalizeInviteCode('ABCD23456'), isNull); // 9자
      expect(normalizeInviteCode('ABCD2340'), isNull); // 0은 허용 글자 아님
      expect(normalizeInviteCode('ABCD 345'), isNull); // 가운데 공백
      expect(normalizeInviteCode(''), isNull);
    });

    test('상한 경계: 8자면 코드 / 9자면 아님(maxInviteCodeChars)', () {
      expect(isInviteCode('A' * maxInviteCodeChars), isTrue);
      expect(isInviteCode('A' * (maxInviteCodeChars + 1)), isFalse);
    });
  });

  group('글·닉네임', () {
    test('보낼 글: 앞뒤 공백을 뺀 1~500자만 / 공백뿐·0자는 null', () {
      expect(chatMessageText('  안녕 '), '안녕');
      expect(chatMessageText('   '), isNull);
      expect(chatMessageText(''), isNull);
    });

    test('상한 경계: 500자면 감 / 501자면 null(maxChatMessageChars) — 앞뒤 공백은 세지 않음', () {
      expect(chatMessageText('가' * 500), '가' * 500);
      expect(chatMessageText('  ${'가' * 500}  '), '가' * 500);
      expect(chatMessageText('가' * 501), isNull);
    });

    test('상한 경계: 닉네임 12자면 됨 / 13자면 null(maxChatNameChars), 공백뿐은 null', () {
      expect(chatName(' ${'나' * 12} '), '나' * 12);
      expect(chatName('나' * 13), isNull);
      expect(chatName('  '), isNull);
    });
  });

  group('안 읽은 수 글', () {
    test('0이면 표시 없음 / 남의 것 수 / 상한 경계: 받은 99개면 숫자 / 100개(maxUnreadCount)면 99+', () {
      expect(unreadLabel(0, 0), isNull);
      expect(unreadLabel(0, 3), isNull); // 내 것만 3개
      expect(unreadLabel(2, 3), '2');
      expect(unreadLabel(99, 99), '99');
      expect(unreadLabel(100, 100), '99+');
      expect(unreadLabel(60, 100), '99+'); // 세다 멈췄다 — 더 있을 수 있다
    });
  });

  group('폰 쪽 파일', () {
    test('새로 읽으면 쓴 값 그대로 / 방 나가기 뒤 셋 다 없음', () {
      final a = localIn(tmp);
      expect(a.room, isNull);
      a.setRoom('ABCD2345', '민수');
      a.setRead(1765900000123);
      final b = localIn(tmp);
      expect((b.room, b.name, b.readMs, b.broken, b.readBroken), ('ABCD2345', '민수', 1765900000123, false, false));
      final p = AppPaths(tmp.path);
      expect(p.chatRoom.readAsStringSync(), 'ABCD2345');
      expect(p.chatName.readAsStringSync(), '민수');
      expect(p.chatRead.readAsStringSync(), '1765900000123');
      b.clear();
      expect([p.chatRoom.existsSync(), p.chatName.existsSync(), p.chatRead.existsSync()], [false, false, false]);
      final c = localIn(tmp);
      expect((c.room, c.name, c.readMs), (null, null, null));
    });

    test('깨진 chat_read.txt(숫자 아님) → 로그 1줄·readBroken, 파일 바이트 그대로 / setRead만 새 시각으로 덮는다', () {
      final p = AppPaths(tmp.path);
      p.settings.createSync(recursive: true);
      p.chatRead.writeAsBytesSync([0x31, 0x32, 0x78, 0x0a]); // "12x\n"
      final log = File('${tmp.path}/$logFileName');
      final before = log.existsSync() ? log.readAsLinesSync().length : 0;
      final a = localIn(tmp);
      expect((a.readBroken, a.readMs), (true, null));
      final lines = log.readAsLinesSync().skip(before).where((l) => l.contains('읽은 시각')).toList();
      expect(lines.length, 1, reason: '$lines');
      expect(p.chatRead.readAsBytesSync(), [0x31, 0x32, 0x78, 0x0a]);
      a.setRead(42);
      expect((p.chatRead.readAsStringSync(), a.readBroken, a.readMs), ('42', false, 42));
    });

    test('깨진 방 코드 파일 → broken, 방 없음으로 보이지 않고 쓰기 거부, 파일 그대로', () {
      final p = AppPaths(tmp.path);
      p.settings.createSync(recursive: true);
      p.chatRoom.writeAsStringSync('abc');
      final a = localIn(tmp);
      expect((a.broken, a.room), (true, null));
      expect(() => a.setRoom('ABCD2345', '민수'), throwsStateError);
      expect(() => a.clear(), throwsStateError);
      expect(p.chatRoom.readAsStringSync(), 'abc');
    });
  });

  test('서버로 가는 값은 닉네임·글·uid·시각뿐 — 채팅 파일은 계획·평가·수면·AI 저장소를 읽지 않는다(소스 훑기)', () {
    final files = Directory('lib')
        .listSync()
        .whereType<File>()
        .where((f) => f.uri.pathSegments.last.startsWith('chat') && f.path.endsWith('.dart'))
        .toList();
    expect(files.length, greaterThanOrEqualTo(4), reason: '훑을 파일을 못 찾으면 통과해 버린다');
    final forbidden = RegExp(
        r"import '(plans|plan_\w+|sleep\w*|ai_comments|ai_summary|ai_settings|widget_summary|alarm_\w+|timer_\w+)\.dart'|"
        r'\b(PlanStore|SleepStore|AiCommentStore|AiSettings|AlarmStore|TimerStore)\b');
    final hits = <String>[];
    for (final f in files) {
      for (final (i, line) in f.readAsLinesSync().indexed) {
        if (forbidden.hasMatch(line)) hits.add('${f.uri.pathSegments.last}:${i + 1}');
      }
    }
    expect(hits, isEmpty);
    // 서버에 쓰는 키는 SCHEMA의 것뿐 — 문서 쓰기에 나오는 키 이름을 모은다.
    final src = files.map((f) => f.readAsStringSync()).join('\n');
    final keys = RegExp(r"'(\w+)':\s").allMatches(src).map((m) => m.group(1)!).toSet();
    expect(keys, {'createdAt', 'createdBy', 'memberCount', 'name', 'joinedAt', 'uid', 'text', 'at'}); // memberCount: SCHEMA 2026-12-18
  });
}
