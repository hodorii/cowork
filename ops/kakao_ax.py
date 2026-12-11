"""카톡 감시 소스(kakao_mac_ax): 맥 카카오톡 앱의 방 대화창을 AX 로 읽어 새 글만 사건으로 낸다.

맥을 쓰는 중(입력 유휴 < min_idle_seconds)이면 읽지 않고 다음 주기로 미룬다. stale_seconds 넘게 못 읽으면 WATCHFAIL 한 줄(회복 전까지 한 번).
읽는 맥 쪽 동작(창 열기·내가 연 창만 닫기·앞 앱 복원)은 kakao_ax_read.applescript 가 한다. 정본 경로 메모: katok 설치 금지, 맥 앱 AX 읽기.
"""
from __future__ import annotations

import collections
import pathlib
import subprocess

READ_SCRIPT = pathlib.Path(__file__).resolve().parent / "kakao_ax_read.applescript"
KEEP_LINES = 400
DEFAULT_INTERVAL_SECONDS = 300
DEFAULT_MIN_IDLE_SECONDS = 60
DEFAULT_STALE_SECONDS = 1800
SSH_TIMEOUT_SECONDS = 120


class MacClient:
    def __init__(self, host: str = "mac"):
        self.host = host

    def _run(self, arguments: list[str], stdin_text: str | None = None) -> str:
        result = subprocess.run(["ssh", "-o", "BatchMode=yes", self.host, *arguments], input=stdin_text, capture_output=True, text=True,
                                timeout=SSH_TIMEOUT_SECONDS, check=False)
        if result.returncode != 0:
            raise RuntimeError(f"ssh {self.host} 실패({result.returncode}): {result.stderr.strip()[:120]}")
        return result.stdout

    def read_idle_seconds(self) -> int:
        output = self._run(['ioreg -c IOHIDSystem | awk \'/HIDIdleTime/ {print int($NF/1000000000); exit}\''])
        return int(output.strip())

    def read_room_lines(self, room: str) -> list[str]:
        output = self._run(["osascript", "-", room], READ_SCRIPT.read_text(encoding="utf-8"))
        return [line.strip() for line in output.splitlines() if line.strip()]


def new_lines(previous: list[str], current: list[str]) -> list[str]:
    remaining = collections.Counter(previous)
    fresh = []
    for line in current:
        if remaining[line] > 0:
            remaining[line] -= 1
        else:
            fresh.append(line)
    return fresh


def poll_kakao(source: dict, state: dict, emit, commit, mac, now_seconds: float, key: str | None = None) -> str:
    key = key or f"kakao:{source['room']}"
    entry = state.setdefault(key, {})
    if "last_try" in entry and now_seconds - entry["last_try"] < source.get("interval_seconds", DEFAULT_INTERVAL_SECONDS):
        return "주기 전"
    entry["last_try"] = now_seconds
    entry.setdefault("last_ok", now_seconds)
    reason = ""
    try:
        idle = mac.read_idle_seconds()
        if idle < source.get("min_idle_seconds", DEFAULT_MIN_IDLE_SECONDS):
            reason = f"맥 사용 중(유휴 {idle}초) 다음 주기로 미룸"
        else:
            lines = mac.read_room_lines(source["room"])
            fresh = new_lines(entry["lines"], lines) if "lines" in entry else []
            baseline = "lines" not in entry
            for line in fresh:
                emit("NEWMSG", source["owner"], f"{_label(source)} {line}")
            entry.update(lines=lines[-KEEP_LINES:], last_ok=now_seconds, alerted=False)
            commit()
            return "기준선 " + str(len(lines)) + "줄" if baseline else (f"새 {len(fresh)}건" if fresh else "새 항목 없음")
    except Exception as error:  # noqa: BLE001 - 읽기 실패는 미읽음으로 세고 stale 경보로 알린다
        reason = f"읽기 실패 {type(error).__name__} {str(error)[:80]}"
    if now_seconds - entry["last_ok"] >= source.get("stale_seconds", DEFAULT_STALE_SECONDS) and not entry.get("alerted"):
        entry["alerted"] = True
        emit("WATCHFAIL", source["label"], f"카톡 방 '{source['room']}' 을 {int((now_seconds - entry['last_ok']) // 60)}분째 못 읽음({reason})")
    commit()
    return reason


def _label(source: dict) -> str:
    return f"{source['label']} (넘길 곳 {source['handoff_owner']})" if source.get("handoff_owner") else source["label"]
