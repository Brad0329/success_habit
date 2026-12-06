/// F-112 하루 AI 코멘트 저장(`plans/ai_comments.json` — `{"<yyyy-MM-dd>": {"text": 코멘트, "at": 받은 시각 ISO-8601}}`,
/// SCHEMA 변경 이력 2026-12-06)과 AI 코멘트 받기 흐름(키 확인 → Gemini → 실패 문구). 기간 코멘트(F-113)는 저장하지 않는다.
/// 깨진 파일이면 저장을 거부한다(덮어쓰기 0, 로그) — 계획·평가 파일과 따로라 그쪽 저장은 그대로 된다.
library;

import 'dart:convert';
import 'dart:io';

import 'ai_settings.dart';
import 'ai_share.dart';
import 'atomic_file.dart';
import 'gemini.dart';
import 'log.dart';
import 'plans.dart' show dayKey;

/// 저장된 하루 코멘트.
typedef DayComment = ({String text, String at});

class AiCommentStore {
  AiCommentStore(this.file) {
    _load();
  }

  final File file;
  final _byDay = <String, DayComment>{};

  /// 파일이 깨졌으면 true — 저장을 거부한다(파일은 그대로).
  bool broken = false;

  void _load() {
    if (!file.existsSync()) return;
    try {
      final j = jsonDecode(file.readAsStringSync());
      if (j is! Map) throw const FormatException('객체가 아님');
      j.forEach((k, v) {
        final m = v as Map;
        _byDay[k as String] = (text: m['text'] as String, at: m['at'] as String);
      });
    } on Object catch (e) {
      // FormatException의 글에는 파일 내용(코멘트 글)이 붙는다 — 로그에는 이유만(로그에 AI 답 글 0번).
      logError('AI 코멘트 파일을 읽지 못함 — 코멘트 저장을 막는다(파일은 그대로 둠)',
          e is FormatException ? 'FormatException: ${e.message}' : e);
      _byDay.clear();
      broken = true;
    }
  }

  DayComment? commentOn(DateTime day) => _byDay[dayKey(day)];

  /// 그날 코멘트를 저장(같은 날이면 덮어씀, 다른 날은 그대로). 깨진 파일이면 false(쓰기 0). 쓰기 실패는 되돌리고 다시 던진다.
  bool save(DateTime day, String text, DateTime at) {
    if (broken) {
      logWarn('AI 코멘트 저장 거부 — 파일이 깨져 있음');
      return false;
    }
    final k = dayKey(day);
    final old = _byDay[k];
    _byDay[k] = (text: text, at: at.toIso8601String());
    try {
      file.parent.createSync(recursive: true);
      writeAtomicSync(file, jsonEncode({for (final e in _byDay.entries) e.key: {'text': e.value.text, 'at': e.value.at}}));
    } on Object catch (e, st) {
      if (old == null) {
        _byDay.remove(k);
      } else {
        _byDay[k] = old;
      }
      logError('AI 코멘트 저장 실패', e, st);
      rethrow;
    }
    logInfo('AI 코멘트 저장: $k ${text.length}자');
    return true;
  }
}

/// AI 코멘트에 필요한 것 묶음 — main이 만들어 계획·통계·설정 화면에 넘긴다.
class AiKit {
  AiKit({required this.settings, required this.comments, required this.gemini, this.share = const AiShare()});
  final AiSettings settings;
  final AiCommentStore comments;
  final Gemini gemini;
  final AiShare share;
}

/// 받은 답 또는 화면에 보일 실패 문구(상태만) 중 하나.
typedef AiAnswer = ({String? text, String? error});

/// 키를 확인하고 한 번 묻는다. 키가 없으면 요청 0회. 로그에는 종류·길이만(키·요약·답 글 없음).
Future<AiAnswer> requestAiComment(AiKit kit, AiPromptKind kind, String summary) async {
  final key = kit.settings.apiKey;
  if (key == null) {
    logWarn('AI 코멘트(${kind.name}): 키 없음 — 요청 안 함');
    return (text: null, error: AiFail.noKey.text);
  }
  try {
    final text = await kit.gemini.ask(key, kit.settings.prompt(kind), summary);
    logInfo('AI 코멘트(${kind.name}) 받음: 요약 ${summary.length}자 → 답 ${text.length}자');
    return (text: text, error: null);
  } on GeminiError catch (e) {
    logWarn('AI 코멘트(${kind.name}) 실패: ${e.kind.name} — ${e.detail}');
    return (text: null, error: e.kind.text);
  } on Object catch (e, st) {
    logError('AI 코멘트(${kind.name}) 실패(예상 밖)', e.runtimeType, st);
    return (text: null, error: AiFail.other.text);
  }
}
