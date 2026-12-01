r"""`flutter test`에 승인 창을 만드는 인자를 붙이면 막는다 — 맨몸·failures-only·테스트 파일 하나만 연다 (PreToolUse 훅).

**왜 훅인가**: 2026-08-20 `/approval-audit`에서 **사용자가 직접 짚어 준 관측**이 발단이다 —
*"커밋 직전에 8번 정도 허용 요청이 나왔고, 처음 2~3개 빼고 다 flutter test였다.
그중 내가 판단할 이유가 있는 건 하나도 없었다."* 기록과 시계가 정확히 그것을 뒷받침했다.

**무엇이 문제인가**: `PowerShell(flutter test)`는 있지만 `flutter test test/foo_test.dart`는
**다른 문자열이라 없다.** (~~와일드카드가 무효라 규칙으로 덮을 수 없다~~ → **2026-08-22 정정**:
와일드카드는 작동한다 — `docs/playbooks/노하우_승인_대기_최소화.md`.)

| 호출 | 규칙 | 벽시계 |
|---|---|---|
| `flutter test` (450건 전체) | 있음 | **23~27초** |
| `flutter test <파일> --plain-name "…"` | 없음 | **158~206초** |
| 같은 명령 재호출(승인이 기록된 뒤) | 생김 | 8초 |

차이는 전부 **사람이 클릭하기를 기다린 시간**이지 테스트 시간이 아니다. F-032에서만 개별 실행에
약 11분을 썼고, 맨몸으로 돌렸으면 4분이었다.
**그보다 큰 비용은 사용자가 8번 방해받은 것이고, 그중 판단할 것은 하나도 없었다.**

**이 저장소에서는 앱이 `app/`에 있어 루트에서 `python scripts/app.py test`로 부른다**(기존판 2026-10-29 결정을 2026-11-19에 그대로 이었다).
대행 스크립트 호출도 `flutter …`로 바꿔 읽어 같은 판정을 한다 — 대행으로 우회되면 안 된다.

**왜 파일 하나는 여는가**(2026-12-01 사용자 결정): 변이 확인·재현 테스트의 첫 실패는 테스트 하나의 실패를 보려는
실행인데, 파일 하나를 막아 둔 탓에 매번 전체를 돌렸다(F-105·F-106 26회 약 11분, F-108 23회 약 10분).
대행 호출은 허용 규칙 `python scripts/*`가 이미 덮어 창을 만들지 않는다. 2026-12-01 실측(벽시계, 앱 207건):
전체 21.8~25.8초(3회), 파일 하나 5.1~11.0초(파일 셋을 3회씩 9회).

**막지 않는 것**:
  - 맨몸 `flutter test`·`python scripts/app.py test` — 전체. CLAUDE.md '검증 강도' 표가 요구하는 자리에서 돌린다.
  - `python scripts/app.py test --reporter failures-only` — 전체, 실패 위주 출력.
  - `python scripts/app.py test test/foo_test.dart` — 테스트 파일 하나, 경로만(app/ 기준). 뒤에 무엇이든 붙으면 막는다.
  - `flutter analyze`·`flutter build apk …` 등 다른 하위 명령. 여기서 재지 않았으므로
    건드리지 않는다(YAGNI — 이 저장소 규칙).

**정말 인자가 필요하면** 사용자에게 말하고 승인을 받는다. 훅을 우회하지 않는다 —
확인 절차는 사용자가 이 에이전트를 통제하는 장치다(CLAUDE.md '작업 속도 규칙'의 우회 금지).

**훅이 고장 나면 막지 않고 통과시킨다** — 훅 결함이 도구 사용을 봉쇄하면 안 된다.

Flutter를 안 쓰는 프로젝트면 세 곳에서 지운다 — 이 훅, settings.json의 등록, `tests/test_no_targeted_flutter_test.py`.
"""

import re
import sys

from hook_io import deny, read_command

# `flutter test` 뒤에 **무언가 더 있는** 형태. 맨몸(뒤에 공백뿐)은 통과시킨다.
TARGETED = re.compile(r"^\s*flutter\s+test\s+\S")

# 대행 스크립트 호출(`python scripts/app.py …`, `.venv/Scripts/python.exe scripts\app.py …`)의 앞머리.
# 이것을 `flutter`로 바꿔 읽은 뒤 위 판정을 그대로 쓴다.
WRAPPER = re.compile(r"^\s*(?:\S*[/\\])?(?:python[0-9.]*|py)(?:\.exe)?\s+scripts[/\\]app\.py(?=\s|$)")

# **고정 문자열 예외** (2026-08-20 F-034 후속): 실패한 것만 출력하는 리포터.
#
# 전체 실행 출력이 68KB라 **어느 테스트가 실패했는지 읽기 어려웠다** — F-033·F-034의
# 변이 확인을 exit 코드와 "직전에 green이었다"로 판정해야 했다.
# 이 형태는 **문자열이 고정**이라 정확 일치 규칙으로 덮이고, 그래서 프롬프트를 새로
# 만들지 않는다. 파일명·`--plain-name`이 매번 달라지는 것과 정반대 성질이다.
#
# **리포터 예외를 늘리지 말 것.** 하나가 고정 문자열이라 안전한 것이지,
# `--reporter <아무거나>`를 열면 다시 매번 달라진다.
ALLOWED_EXACT = {"flutter test --reporter failures-only"}

# 테스트 파일 **하나**, 경로만. `scripts/app.py`가 app/ 안에서 돌므로 경로는 `test/…`로 시작한다
# (`app/test/…`는 app/app/test를 찾아 실패한다). 영문·숫자·`_`·`-`만 받는다 — 공백·따옴표·한글·옵션·`..`·`\`가 끼면 안 맞는다.
SINGLE_FILE = re.compile(r"^\s*flutter\s+test\s+test/(?:[A-Za-z0-9_\-]+/)*[A-Za-z0-9_\-]+_test\.dart\s*$")

REASON = (
    "`flutter test`에 이 인자를 붙이지 말 것 — 호출마다 문자열이 달라져 **새 확인 창**이 뜬다.\n"
    "  열려 있는 형태는 셋뿐이다:\n"
    "  - `python scripts/app.py test` — 전체(맨몸)\n"
    "  - `python scripts/app.py test --reporter failures-only` — 전체, 실패 위주 출력\n"
    "  - `python scripts/app.py test test/foo_test.dart` — 파일 하나, 경로만(app/ 기준. 변이 확인·재현 테스트용)\n"
    "  `--plain-name`·`--name`·다른 리포터·파일 여러 개·파일 뒤 옵션은 막힌다.\n"
    "  정말 다른 인자가 필요하면 **사용자에게 말하고 승인을 받는다.**"
)


def blocked(command: str) -> bool:
    """이 명령을 막아야 하는가. 테스트가 이 함수를 직접 부른다."""
    command = WRAPPER.sub("flutter", command or "", count=1)
    if command.strip() in ALLOWED_EXACT:
        return False
    if SINGLE_FILE.match(command):
        return False
    return bool(TARGETED.match(command))


def main() -> int:
    command = read_command("no_targeted_flutter_test")
    if command is None:
        return 0
    if blocked(command):
        deny(REASON)
    return 0


if __name__ == "__main__":
    sys.exit(main())
