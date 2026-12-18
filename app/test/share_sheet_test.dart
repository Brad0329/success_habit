// F-117 초대 코드 공유 창 — 목록(복사 + 깔린 앱만, 고정 순서)·고정 목록 모양·복사 글·채널 메서드 Dart↔Kotlin 대조.
// 실제 앱 목록·보내기는 사용자 실테스트.
import 'dart:io';

import 'package:chaerok/log.dart';
import 'package:chaerok/share_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _kt = 'android/app/src/main/kotlin/com/brad0329/chaerok/phone/MainActivity.kt';

/// 클립보드에 쓴 글을 모은다(시스템 채널 가로채기). 테스트 끝에 원래대로.
List<String> captureClipboard() {
  final copied = <String>[];
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map)['text'] as String);
    return null;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
  return copied;
}

void main() {
  late Directory tmp;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('chaerok_share_sheet');
    initLog(tmp);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  /// 공유 버튼 하나뿐인 화면 — 누르면 목록을 띄운다.
  Future<List<(String, String)>> openSheet(WidgetTester t, List<String> installed, {String text = '공유 글'}) async {
    final sent = <(String, String)>[];
    final share = ShareSheet(targets: (_) async => installed, send: (pkg, txt) async {
      sent.add((pkg, txt));
      return true;
    });
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (c) => TextButton(onPressed: () => showShareSheet(c, share, text), child: const Text('열기'))),
      ),
    ));
    await t.tap(find.text('열기'));
    await t.pumpAndSettle();
    return sent;
  }

  List<String> tiles(WidgetTester t) => [
        for (final w in t.widgetList<ListTile>(find.byType(ListTile))) (w.title! as Text).data!,
      ];

  testWidgets('목록 = 복사 + 채널이 돌려준 깔린 앱 중 고정 목록에 있는 것만 / 고르면 그 앱으로 그 글', (t) async {
    final sent = await openSheet(t, ['com.example.unknown', 'com.kakao.talk']);
    expect(tiles(t), ['복사', '카카오톡']);
    await t.tap(find.text('카카오톡'));
    await t.pumpAndSettle();
    expect(sent, [('com.kakao.talk', '공유 글')]);
  });

  testWidgets('깔린 앱이 0개면 복사만', (t) async {
    await openSheet(t, const []);
    expect(tiles(t), ['복사']);
  });

  test('고정 목록 = 카카오톡 하나(패키지 이름 모양)', () {
    expect(shareApps, [('카카오톡', 'com.kakao.talk')]);
    final shape = RegExp(r'^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$');
    for (final a in shareApps) {
      expect(shape.hasMatch(a.$2), isTrue, reason: a.$2);
    }
  });

  testWidgets("'복사' → 클립보드 글 = 넘긴 글 그대로", (t) async {
    final copied = captureClipboard();
    await openSheet(t, const [], text: '초대 코드: ABC');
    await t.tap(find.byKey(const ValueKey('share-copy')));
    await t.pumpAndSettle();
    expect(copied, ['초대 코드: ABC']);
    expect(find.text('복사했습니다'), findsOneWidget);
  });

  test('채널 메서드 이름 shareTargets·shareText가 Dart와 MainActivity.kt에 같게 있다', () {
    final dart = File('lib/platform.dart').readAsStringSync();
    final kt = File(_kt).readAsStringSync();
    final called = {for (final m in RegExp(r"invoke(?:List)?Method<\w+>\('(share\w+)'").allMatches(dart)) m.group(1)!};
    final handled = {for (final m in RegExp(r'"(share\w+)" ->').allMatches(kt)) m.group(1)!};
    expect(called, {'shareTargets', 'shareText'});
    expect(handled, called);
    // shareText 인자 이름도 같게(Dart 맵 키 = Kotlin call.argument 이름)
    final dartArgs = {for (final m in RegExp(r"'shareText', \{([^}]*)\}").firstMatch(dart)!.group(1)!.split(',')) m.split(':').first.trim().replaceAll("'", '')};
    final ktArgs = {for (final m in RegExp(r'call\.argument<String>\("(\w+)"\)').allMatches(kt)) m.group(1)!};
    expect(dartArgs, {'package', 'text'});
    expect(ktArgs, dartArgs);
  });
}
