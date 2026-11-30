"""릴리스 APK를 빌드해 구글 드라이브에 두고, 옛 성공습관 APK를 지운다(2026-11-30 사용자 결정).

사용: python scripts/release.py   (먼저 app/pubspec.yaml·app/lib/app_version.dart의 버전을 올린다)

순서: 버전 확인 → 빌드 → `success_habits_ver<버전>.apk`로 복사 → SHA-256 대조 → **그 다음에만** 옛 APK 삭제.
지우는 것은 이름이 정확히 `success_habits_ver<숫자.숫자.숫자>.apk`이고 이번보다 낮은 버전인 파일뿐 — 다른 파일은 건드리지 않는다.
같거나 높은 버전이 이미 있으면 빌드하지 않고 멈춘다(버전을 안 올렸다는 뜻). 어느 단계든 실패하면 옛 APK는 그대로 남는다.
"""

from __future__ import annotations

import hashlib
import re
import shutil
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))

import app  # noqa: E402

DRIVE = Path("H:/내 드라이브/apps")
APK = app.APP / "build/app/outputs/flutter-apk/app-release.apk"
NAME = re.compile(r"success_habits_ver(\d+)\.(\d+)\.(\d+)\.apk")

Version = tuple[int, int, int]


def version_of(name: str) -> Version | None:
    """성공습관 릴리스 APK 이름이면 버전, 아니면 None."""
    m = NAME.fullmatch(name)
    return (int(m[1]), int(m[2]), int(m[3])) if m else None


def read_version(pubspec: Path) -> Version:
    m = re.search(r"^version:\s*(\d+)\.(\d+)\.(\d+)\+\d+\s*$", pubspec.read_text(encoding="utf-8"), re.M)
    if m is None:
        raise ValueError(f"{pubspec}에서 version(예: 1.2.3+4)을 찾지 못했다")
    return int(m[1]), int(m[2]), int(m[3])


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def publish(apk: Path, drive: Path, version: Version) -> int:
    """apk를 drive에 복사하고 대조가 맞으면 더 낮은 버전의 APK를 지운다. 종료 코드를 돌려준다."""
    target = drive / "success_habits_ver{}.{}.{}.apk".format(*version)
    shutil.copyfile(apk, target)
    if sha256(apk) != sha256(target):
        print(f"release.py: 복사본이 원본과 다르다 — 옛 APK를 지우지 않았다: {target}", file=sys.stderr)
        return 1
    print(f"복사: {target} (SHA-256 {sha256(target)})")
    code = 0
    for old in sorted(drive.iterdir()):
        v = version_of(old.name)
        if v is None or v >= version:
            continue
        try:
            old.unlink()
            print(f"옛 APK 지움: {old.name}")
        except OSError as e:
            print(f"release.py: 옛 APK를 지우지 못함: {old.name} — {e}", file=sys.stderr)
            code = 1
    return code


def main(drive: Path = DRIVE, apk: Path = APK, build=app.run) -> int:
    version = read_version(app.APP / "pubspec.yaml")
    if not drive.is_dir():
        print(f"release.py: 드라이브 폴더가 없다(구글 드라이브가 켜져 있는가): {drive}", file=sys.stderr)
        return 2
    newer = [p.name for p in drive.iterdir() if (version_of(p.name) or (0, 0, 0)) >= version]
    if newer:
        print(f"release.py: 같거나 높은 버전이 이미 있다 — 버전을 올릴 것: {newer}", file=sys.stderr)
        return 2
    started = time.time()
    code = build(["build", "apk", "--release"])
    if code != 0:
        print(f"release.py: 빌드 실패(종료 코드 {code}) — 드라이브는 그대로", file=sys.stderr)
        return code
    if not apk.exists() or apk.stat().st_mtime < started - 2:  # 2초: 파일 시각의 어림 오차
        print(f"release.py: 이번 빌드가 만든 APK가 아니다 — 드라이브는 그대로: {apk}", file=sys.stderr)
        return 1
    return publish(apk, drive, version)


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
    sys.exit(main())
