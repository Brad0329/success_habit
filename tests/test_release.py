"""`scripts/release.py` — 옛 APK 삭제가 새 파일 대조 뒤에만, 성공습관의 낮은 버전에만 일어나는가.

파일을 지우는 스크립트라 지우지 말아야 할 것을 함께 둔 실제 폴더로 본다.
"""

from __future__ import annotations

import importlib.util
import os
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
_spec = importlib.util.spec_from_file_location("scripts_release", ROOT / "scripts" / "release.py")
release = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(release)

KEEP = ["app-release.apk", "m_chaerok_ver1.0.0.apk", "success_habits_ver1.0.0.apk.bak", "success_habits_ver1.0.apk",
        "my_success_habits_ver1.0.0.apk", "메모.txt"]
OLD = ["success_habits_ver0.9.9.apk", "success_habits_ver1.2.9.apk"]


@pytest.fixture
def env(tmp_path, monkeypatch):
    appdir, drive = tmp_path / "app", tmp_path / "drive"
    appdir.mkdir()
    drive.mkdir()
    (appdir / "pubspec.yaml").write_text("name: x\nversion: 1.2.10+7\n", encoding="utf-8")
    monkeypatch.setattr(release.app, "APP", appdir)
    for n in KEEP + OLD:
        (drive / n).write_text("old", encoding="utf-8")
    apk = tmp_path / "app-release.apk"

    def build(args):
        assert args == ["build", "apk", "--release"]
        apk.write_bytes(b"new apk")
        return 0

    return drive, apk, build


def names(drive):
    return {p.name for p in drive.iterdir()}


def test_새_파일을_두고_낮은_버전만_지운다(env):
    drive, apk, build = env
    assert release.main(drive, apk, build) == 0
    # 1.2.9 < 1.2.10 — 글자 순서가 아니라 숫자로 비교한다.
    assert names(drive) == {*KEEP, "success_habits_ver1.2.10.apk"}
    assert (drive / "success_habits_ver1.2.10.apk").read_bytes() == b"new apk"


def test_빌드가_실패하면_아무것도_안_바뀐다(env):
    drive, apk, _ = env
    apk.write_bytes(b"stale")
    assert release.main(drive, apk, lambda a: 5) == 5
    assert names(drive) == {*KEEP, *OLD}


def test_이번_빌드가_만든_APK가_아니면_아무것도_안_바뀐다(env):
    drive, apk, _ = env
    apk.write_bytes(b"stale")
    os.utime(apk, (1_000_000, 1_000_000))
    assert release.main(drive, apk, lambda a: 0) == 1
    assert names(drive) == {*KEEP, *OLD}


@pytest.mark.parametrize("have", ["success_habits_ver1.2.10.apk", "success_habits_ver1.10.0.apk"])
def test_같거나_높은_버전이_있으면_빌드하지_않는다(env, have):
    drive, apk, _ = env
    (drive / have).write_text("there", encoding="utf-8")

    def build(args):
        raise AssertionError("빌드하면 안 된다")

    assert release.main(drive, apk, build) == 2
    assert names(drive) == {*KEEP, *OLD, have}
    assert (drive / have).read_text(encoding="utf-8") == "there"


def test_복사_단계도_높은_버전은_지우지_않는다(env):
    # main이 먼저 막지만, 지우는 쪽에도 같은 판정이 있어야 한다.
    drive, apk, build = env
    build(["build", "apk", "--release"])
    (drive / "success_habits_ver1.10.0.apk").write_text("newer", encoding="utf-8")
    assert release.publish(apk, drive, (1, 2, 10)) == 0
    assert names(drive) == {*KEEP, "success_habits_ver1.2.10.apk", "success_habits_ver1.10.0.apk"}


def test_복사본이_다르면_옛_APK를_지우지_않는다(env, monkeypatch):
    drive, apk, build = env
    monkeypatch.setattr(release.shutil, "copyfile", lambda a, b: Path(b).write_bytes(b"broken"))
    assert release.main(drive, apk, build) == 1
    assert set(OLD) <= names(drive)


def test_드라이브_폴더가_없으면_빌드하지_않는다(env):
    drive, apk, _ = env
    assert release.main(drive / "없음", apk, lambda a: pytest.fail("빌드하면 안 된다")) == 2


def test_못_지운_옛_APK가_있으면_실패로_알리고_나머지는_지운다(env, monkeypatch, capsys):
    drive, apk, build = env
    real = Path.unlink

    def unlink(self, *a, **k):
        if self.name == OLD[0]:
            raise PermissionError("잠김")
        return real(self, *a, **k)

    monkeypatch.setattr(Path, "unlink", unlink)
    assert release.main(drive, apk, build) == 1
    assert OLD[0] in capsys.readouterr().err
    assert OLD[0] in names(drive) and OLD[1] not in names(drive)


def test_실제_pubspec의_버전을_읽는다():
    assert len(release.read_version(ROOT / "app" / "pubspec.yaml")) == 3


def test_버전을_못_읽으면_실패한다(tmp_path):
    p = tmp_path / "pubspec.yaml"
    p.write_text("name: x\n", encoding="utf-8")
    with pytest.raises(ValueError):
        release.read_version(p)
