/// F-117 친구 채팅 화면 — ⋯ 메뉴 '채팅'으로 연다. 방이 없으면 닉네임 + [방 만들기] / 초대 코드 + [들어가기],
/// 방 안이면 메시지 목록 + 입력칸. 모양은 목업 세 장(2026-12-17 사용자 "이대로").
/// 메시지 글은 [Text]로만 보인다(링크를 열지 않는다).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_menu.dart';
import 'chat.dart';
import 'chat_room.dart';
import 'log.dart';
import 'share_sheet.dart';

const chatNoticeText = '채팅 메시지와 닉네임은 구글 Firebase 서버에 저장됩니다. 계획·평가·수면은 보내지 않습니다.';
const chatBrokenText = '채팅 파일을 읽지 못했습니다';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.kit, this.share = const ShareSheet()});

  final ChatKit kit;

  /// 초대 코드 보내기 — 기존 공유 창(카카오톡 등).
  final ShareSheet share;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  /// 앱이 뒤로 가 화면이 안 보인다 — 그동안은 '읽는 중'이 아니다(안 읽은 수·위젯 점을 센다, 2026-12-18 버그 수정).
  bool _away = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // 안 읽은 수(⋯ 메뉴가 듣는다)를 바꾸므로 화면을 짓는 중이 아니라 그 뒤에 알린다.
    scheduleMicrotask(widget.kit.screenOpened);
    unawaited(widget.kit.retry());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 알림창을 내리는 정도(inactive)는 아직 보이는 것으로 둔다.
    if ((state == AppLifecycleState.hidden || state == AppLifecycleState.paused) && !_away) {
      _away = true;
      widget.kit.screenClosed();
    } else if (state == AppLifecycleState.resumed && _away) {
      _away = false;
      widget.kit.screenOpened();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (!_away) scheduleMicrotask(widget.kit.screenClosed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.kit,
        builder: (context, _) {
          final kit = widget.kit;
          if (kit.local.broken) return _message(chatBrokenText);
          return switch (kit.status) {
            ChatStatus.connecting => _message(null),
            ChatStatus.failed => _message(chatConnectFailedText),
            ChatStatus.ready => kit.local.room == null
                ? _NoRoom(kit: kit)
                : _Room(key: ValueKey(kit.local.room), kit: kit, share: widget.share),
          };
        },
      );

  Widget _message(String? text) => Scaffold(
        appBar: AppBar(title: const Text('채팅'), actions: const [AppMenu(current: AppMenuItem.chat)]),
        body: Center(child: text == null ? const CircularProgressIndicator() : Text(text)),
      );
}

void _snack(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..clearSnackBars()
  ..showSnackBar(SnackBar(content: Text(text)));

/// 방이 없을 때 — 안내 카드, 닉네임, [방 만들기], 또는, 초대 코드 + [들어가기].
class _NoRoom extends StatefulWidget {
  const _NoRoom({required this.kit});

  final ChatKit kit;

  @override
  State<_NoRoom> createState() => _NoRoomState();
}

class _NoRoomState extends State<_NoRoom> {
  final _name = TextEditingController();
  final _code = TextEditingController();
  String? _codeError;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _name.text = widget.kit.local.name ?? '';
  }

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<String?> Function() job, {bool code = false}) async {
    setState(() {
      _busy = true;
      _codeError = null;
    });
    final error = await job();
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (code && error == codeInvalidText) _codeError = error;
    });
    if (error != null && error != _codeError) _snack(context, error);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('채팅'), actions: const [AppMenu(current: AppMenuItem.chat)]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.info_outline, color: cs.primary),
              const SizedBox(width: 12),
              const Expanded(child: Text(chatNoticeText)),
            ]),
          ),
        ),
        const SizedBox(height: 20),
        TextField(
          key: const ValueKey('chat-name'),
          controller: _name,
          maxLength: maxChatNameChars,
          decoration: const InputDecoration(labelText: '닉네임'),
        ),
        const SizedBox(height: 8),
        FilledButton(
          key: const ValueKey('chat-create'),
          onPressed: _busy ? null : () => _run(() => widget.kit.create(_name.text)),
          child: const Text('방 만들기'),
        ),
        const SizedBox(height: 20),
        Row(children: [
          const Expanded(child: Divider()),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text('또는', style: TextStyle(color: cs.onSurfaceVariant)),
          ),
          const Expanded(child: Divider()),
        ]),
        const SizedBox(height: 20),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: TextField(
              key: const ValueKey('chat-code'),
              controller: _code,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(labelText: '초대 코드', errorText: _codeError),
            ),
          ),
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: OutlinedButton(
              key: const ValueKey('chat-join'),
              onPressed: _busy ? null : () => _run(() => widget.kit.join(_code.text, _name.text), code: true),
              child: const Text('들어가기'),
            ),
          ),
        ]),
      ]),
    );
  }
}

enum _RoomAction { invite, rename, leave }

/// 방 안 — 앱바 `채팅 · N명` + 방 메뉴, 메시지 목록, 입력칸.
class _Room extends StatefulWidget {
  const _Room({super.key, required this.kit, required this.share});

  final ChatKit kit;
  final ShareSheet share;

  @override
  State<_Room> createState() => _RoomState();
}

class _RoomState extends State<_Room> {
  final _input = TextEditingController();
  late final Stream<int> _members = widget.kit.memberCount();
  StreamSubscription<ChatPage>? _sub;
  ChatPage? _page;
  int _limit = chatPageLimit;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  void _listen() {
    unawaited(_sub?.cancel());
    _sub = widget.kit.messages(_limit).listen((p) {
      widget.kit.markRead(p.messages);
      setState(() {
        _page = p;
        _failed = false;
      });
    }, onError: (Object e) {
      logError('채팅: 메시지 받기 실패 — 연결하지 못했습니다(${e.runtimeType})');
      setState(() => _failed = true);
    });
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    _input.dispose();
    super.dispose();
  }

  void _more() {
    setState(() => _limit += chatPageLimit);
    _listen();
  }

  void _send() {
    if (widget.kit.send(_input.text)) _input.clear();
  }

  Future<void> _action(_RoomAction a) async {
    final kit = widget.kit;
    switch (a) {
      case _RoomAction.invite:
        final code = kit.local.room!;
        await showShareSheet(context, widget.share, '성공습관 채팅방 초대 코드: $code\n⋯ 메뉴 → 채팅 → 초대 코드로 들어가기');
      case _RoomAction.rename:
        final error = await showDialog<String?>(context: context, builder: (_) => _RenameDialog(kit: kit));
        if (error != null && mounted) _snack(context, error);
      case _RoomAction.leave:
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('방을 나갈까요?'),
            content: const Text('내가 보낸 메시지는 방에 남습니다. 마지막 사람이면 방과 대화가 모두 지워집니다. 다시 들어오려면 초대 코드가 필요합니다.'),
            actions: [
              TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('취소')),
              TextButton(key: const ValueKey('chat-leave-ok'), onPressed: () => Navigator.of(c).pop(true), child: const Text('나가기')),
            ],
          ),
        );
        if (ok != true) return;
        // 서버를 기다린다 — 실패면 "연결하지 못했습니다", 방·폰 파일 그대로.
        final error = await kit.leave();
        if (error != null && mounted) _snack(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: StreamBuilder<int>(
          stream: _members,
          builder: (_, s) => Text(s.hasData ? '채팅 · ${s.data}명' : '채팅'),
        ),
        actions: [
          PopupMenuButton<_RoomAction>(
            key: const ValueKey('chat-room-menu'),
            icon: const Icon(Icons.more_horiz),
            tooltip: '방 메뉴',
            onSelected: _action,
            itemBuilder: (_) => const [
              PopupMenuItem(value: _RoomAction.invite, child: Text('초대 코드 보내기')),
              PopupMenuItem(value: _RoomAction.rename, child: Text('닉네임 바꾸기')),
              PopupMenuItem(value: _RoomAction.leave, child: Text('방 나가기')),
            ],
          ),
          const AppMenu(current: AppMenuItem.chat),
        ],
      ),
      body: Column(children: [
        Expanded(child: _list()),
        _inputBar(),
      ]),
    );
  }

  Widget _list() {
    final page = _page;
    if (page == null) return Center(child: _failed ? const Text(chatConnectFailedText) : const CircularProgressIndicator());
    final items = page.messages.reversed.toList(); // 아래가 최신(reverse 목록)
    final extra = page.more ? 1 : 0;
    return ListView.builder(
      key: const ValueKey('chat-list'),
      reverse: true,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      itemCount: items.length + extra,
      itemBuilder: (_, i) => i < items.length ? _Bubble(items[i], mine: items[i].uid == widget.kit.uid) : _moreRow(page),
    );
  }

  Widget _moreRow(ChatPage page) => Center(
        child: TextButton(
          key: const ValueKey('chat-more'),
          onPressed: _more,
          child: Text(page.hidden == null ? '이전 메시지 더 있음 · 더 보기' : '이전 메시지 ${page.hidden}개 더 있음 · 더 보기'),
        ),
      );

  Widget _inputBar() => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 8, 8),
          child: Row(children: [
            Expanded(
              child: TextField(
                key: const ValueKey('chat-input'),
                controller: _input,
                minLines: 1,
                maxLines: 4,
                inputFormatters: [LengthLimitingTextInputFormatter(maxChatMessageChars)],
                decoration: const InputDecoration(hintText: '메시지', isDense: true),
              ),
            ),
            const SizedBox(width: 8),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: _input,
              builder: (_, v, _) => IconButton.filled(
                key: const ValueKey('chat-send'),
                tooltip: '보내기',
                icon: const Icon(Icons.send),
                onPressed: chatMessageText(v.text) == null ? null : _send,
              ),
            ),
          ]),
        ),
      );
}

String _time(DateTime? at, DateTime now) {
  if (at == null) return '';
  String two(int n) => n.toString().padLeft(2, '0');
  final hm = '${two(at.hour)}:${two(at.minute)}';
  final sameDay = at.year == now.year && at.month == now.month && at.day == now.day;
  return sameDay ? hm : '${at.month}/${at.day} $hm';
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.m, {required this.mine});

  final ChatMessage m;
  final bool mine;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final small = TextStyle(fontSize: 12, color: cs.onSurfaceVariant);
    final time = _time(m.at, DateTime.now());
    final bubble = Container(
      constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.75),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: mine ? cs.primaryContainer : cs.surfaceContainerHigh,
        borderRadius: const BorderRadius.all(Radius.circular(18)),
      ),
      child: Text(m.text, style: TextStyle(color: mine ? cs.onPrimaryContainer : cs.onSurface)),
    );
    final pending = mine && (m.pending || m.at == null);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: mine
            ? [
                Opacity(opacity: pending ? 0.5 : 1, child: bubble),
                const SizedBox(height: 2),
                Text(pending ? '보내는 중' : time, style: small),
              ]
            : [
                Text(time.isEmpty ? m.name : '${m.name} · $time', style: small),
                const SizedBox(height: 2),
                bubble,
              ],
      ),
    );
  }
}

/// 닉네임 바꾸기 창 — 입력 칸이 있는 창은 자기 State로(dialog_controller_guard_test). 닫을 때 오류 글을 돌려준다.
class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.kit});

  final ChatKit kit;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _name = TextEditingController(text: widget.kit.local.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('닉네임 바꾸기'),
        content: TextField(
          key: const ValueKey('chat-rename'),
          controller: _name,
          autofocus: true,
          maxLength: maxChatNameChars,
          decoration: const InputDecoration(helperText: '다음 메시지부터 새 이름으로 보입니다'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('취소')),
          TextButton(
            key: const ValueKey('chat-rename-ok'),
            onPressed: () => Navigator.of(context).pop(widget.kit.rename(_name.text)),
            child: const Text('바꾸기'),
          ),
        ],
      );
}
