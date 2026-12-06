/// F-111 AI 설정 값 — Gemini API 키·설정 비밀번호·하루/기간 프롬프트. `settings/` 안에 값 하나에 파일 하나
/// (privaterecord chat_settings.dart 방식, 파일 이름은 app_paths.dart). 값이 비면 파일을 지운다 — "빈 파일"과 "없음"을 나누지 않는다.
///
/// **키를 코드·커밋·로그에 넣지 않는다** — 사용자가 설정 화면에서 넣은 값을 폰 앱 폴더에만 둔다(allowBackup=false).
/// 못 읽은 파일은 "없음"으로 보이되 지우거나 덮지 않는다(fail-closed — 로그 1줄).
library;

import 'dart:io';

import 'app_paths.dart';
import 'atomic_file.dart';
import 'log.dart';

/// 비밀번호를 잊었을 때의 **복구용 기본 비밀번호** — 비밀번호를 바꿔도 늘 통한다(privaterecord와 같다).
/// 비밀정보가 아니다: 잠금의 목적은 보안이 아니라 요금이 걸린 키를 실수로 건드리지 않게 하는 데까지다.
const defaultSettingsPassword = '1111';

/// 프롬프트 최대 글자 수(F-111).
const maxPromptChars = 2000;

/// 기본 프롬프트(코드 상수 — 고치면 파일이 없는 사용자의 프롬프트가 바뀐다).
const defaultDayPrompt = '너는 습관 코치다. 아래는 사용자의 하루 계획 기록이다. 잘한 점 하나, 놓친 것에 대한 짧은 조언 하나, '
    '내일 해 볼 아주 작은 행동 하나를 한국어로 5문장 이내로 말해 줘. 다그치지 말고 따뜻하게.';
const defaultPeriodPrompt = '너는 습관 코치다. 아래는 사용자가 고른 기간의 계획 통계다. 꾸준했던 것, 흔들린 것, '
    '다음 기간에 하나만 바꿀 점을 한국어로 7문장 이내로 말해 줘. 숫자를 근거로 들어 줘.';

bool isSettingsPassword(String text) => RegExp(r'^\d{4}$').hasMatch(text);

/// 프롬프트 종류 — 하루(F-112)·기간(F-113).
enum AiPromptKind { day, period }

/// 값 하나를 담는 파일. 만들 때 한 번 읽는다.
class _ValueFile {
  _ValueFile(this.file, this.label) : value = _read(file, label);

  final File file;
  final String label;
  String? value;

  static String? _read(File file, String label) {
    if (!file.existsSync()) return null;
    try {
      final t = file.readAsStringSync().trim();
      return t.isEmpty ? null : t;
    } on Object catch (e) {
      // 조용히 "없음"으로 만들면 지워진 줄 안다 — 못 읽었다는 사실을 남기고 파일은 그대로 둔다.
      logError('설정: $label 파일을 읽지 못함(파일은 그대로 둠)', e);
      return null;
    }
  }

  /// 앞뒤 공백을 자르고, 비면 파일을 지운다. 쓰기 실패는 값을 되돌리고 다시 던진다.
  void set(String? v) {
    final t = v?.trim();
    final old = value;
    try {
      if (t == null || t.isEmpty) {
        value = null;
        if (file.existsSync()) file.deleteSync();
        return;
      }
      value = t;
      file.parent.createSync(recursive: true);
      writeAtomicSync(file, t);
    } on Object catch (e) {
      value = old;
      logError('설정: $label 저장 실패', e);
      rethrow;
    }
  }
}

class AiSettings {
  AiSettings(Directory dir)
      : _key = _ValueFile(File('${dir.path}/$apiKeyFileName'), 'Gemini API 키'),
        _password = _ValueFile(File('${dir.path}/$settingsPasswordFileName'), '설정 비밀번호'),
        _prompts = {
          AiPromptKind.day: _ValueFile(File('${dir.path}/$dayPromptFileName'), '하루 코멘트 프롬프트'),
          AiPromptKind.period: _ValueFile(File('${dir.path}/$periodPromptFileName'), '기간 코멘트 프롬프트'),
        };

  final _ValueFile _key;
  final _ValueFile _password;
  final Map<AiPromptKind, _ValueFile> _prompts;

  String? get apiKey => _key.value;
  bool get hasApiKey => _key.value != null;

  /// 빈 값이면 파일을 지운다(= 없음).
  void setApiKey(String? key) => _key.set(key);

  /// 화면 표시용 — 끝 4자리만(4자 이하면 `••••`). 없으면 null.
  String? get maskedKey {
    final k = apiKey;
    if (k == null) return null;
    return k.length <= 4 ? '••••' : '••••${k.substring(k.length - 4)}';
  }

  /// 저장한 비밀번호(없으면 기본) 또는 [defaultSettingsPassword]면 맞음.
  bool passwordMatches(String text) {
    final t = text.trim();
    return t == defaultSettingsPassword || t == (_password.value ?? defaultSettingsPassword);
  }

  /// 비밀번호 바꾸기 — 거부면 화면에 보일 이유, 바꿨으면 null. 거부면 파일 그대로.
  String? changePassword(String current, String next, String again) {
    if (!passwordMatches(current)) return '지금 비밀번호가 맞지 않습니다';
    final n = next.trim();
    if (!isSettingsPassword(n)) return '새 비밀번호는 숫자 네 자리입니다';
    if (n != again.trim()) return '새 비밀번호 두 번이 다릅니다';
    _password.set(n);
    logInfo('설정: 비밀번호를 바꿈');
    return null;
  }

  /// 지금 프롬프트 — 파일이 없으면 기본 프롬프트.
  String prompt(AiPromptKind kind) =>
      _prompts[kind]!.value ?? (kind == AiPromptKind.day ? defaultDayPrompt : defaultPeriodPrompt);

  /// 프롬프트 저장 — [maxPromptChars] 초과면 거부 이유(파일 그대로), 공백뿐·null이면 파일을 지워 기본으로.
  String? setPrompt(AiPromptKind kind, String? text) {
    if (text != null && text.trim().length > maxPromptChars) return '프롬프트는 $maxPromptChars자까지입니다';
    _prompts[kind]!.set(text);
    logInfo('설정: ${kind.name} 프롬프트 저장 ${text?.trim().length ?? 0}자');
    return null;
  }
}
