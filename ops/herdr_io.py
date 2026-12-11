"""herdr CLI 를 부르는 공용 함수와 프롬프트 배달 조건. 배달하는 모든 서비스가 같은 조건을 쓴다."""
from __future__ import annotations

import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import time

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import token_check_lib  # noqa: E402

HERDR_BIN = os.environ.get("HERDR_BIN") or shutil.which("herdr") or str(pathlib.Path.home() / ".local/bin/herdr")
DELIVERABLE_STATUSES = ("idle", "done")
HANDOFF_MARKER_MAX_SECONDS = 15 * 60
_ANSI = re.compile(r"\x1b\[[0-9;]*m")
_SEPARATOR = re.compile(r"^\s*─{5,}")
_MORE_MARKER = re.compile(r"↑\s*\d+\s*more|\d+\s*more\s*lines?", re.IGNORECASE)


def cowork_state_dir() -> pathlib.Path:
    return pathlib.Path(os.environ.get("COWORK_STATE_DIR") or pathlib.Path.home() / ".agents/cowork/state")


def handoff_marker_path(name: str) -> pathlib.Path:
    return cowork_state_dir() / f"handoff.{name}"


def run_herdr(arguments: list[str], timeout: int = 30) -> subprocess.CompletedProcess:
    environment = {key: value for key, value in os.environ.items() if not key.startswith("HERDR_")}
    try:
        return subprocess.run([HERDR_BIN, *arguments], capture_output=True, text=True, timeout=timeout, check=False, env=environment)
    except subprocess.TimeoutExpired:
        return subprocess.CompletedProcess(arguments, 124, "", "시간 초과")
    except (OSError, subprocess.SubprocessError) as error:
        return subprocess.CompletedProcess(arguments, 127, "", str(error))


def agent_info(name_or_id: str) -> dict | None:
    result = run_herdr(["agent", "get", name_or_id], timeout=20)
    if result.returncode != 0:
        return None
    try:
        return json.loads(result.stdout)["result"]["agent"]
    except (KeyError, json.JSONDecodeError):
        return None


def list_agents() -> list[dict]:
    result = run_herdr(["agent", "list"], timeout=30)
    try:
        return json.loads(result.stdout)["result"]["agents"]
    except (KeyError, json.JSONDecodeError):
        return []


def input_box_has_text(pane_ansi_text: str) -> bool:
    """입력칸에 사람이 친 글이 있거나 판정할 수 없으면 True(모르면 보류). 여러 줄 입력과 스크롤된 입력칸을 포함한다."""
    lines = pane_ansi_text.splitlines()
    prompt_indexes = [index for index, line in enumerate(lines) if "❯" in line]
    if not prompt_indexes:
        return True
    if token_check_lib.has_real_typed_input("\n".join(lines[prompt_indexes[-1]:prompt_indexes[-1] + 1])):
        return True
    for line in lines[prompt_indexes[-1] + 1:]:
        if _SEPARATOR.match(_ANSI.sub("", line)):
            break
        plain = _ANSI.sub("", line).replace("\xa0", " ").strip()
        if plain and not line.lstrip().startswith("\x1b[2m"):
            return True
    return any(_MORE_MARKER.search(_ANSI.sub("", line)) for line in lines[max(0, prompt_indexes[-1] - 3):prompt_indexes[-1] + 1])


def is_handoff_in_progress(name: str) -> bool:
    try:
        return time.time() - handoff_marker_path(name).stat().st_mtime < HANDOFF_MARKER_MAX_SECONDS
    except FileNotFoundError:
        return False


def delivery_blocker(agent: dict | None) -> str | None:
    """프롬프트를 넣어도 되면 None, 아니면 이유. 입력칸에 글이 있으면 끼어들지 않는다."""
    if agent is None:
        return "대상 없음"
    if is_handoff_in_progress(agent.get("name", "")):
        return "인계 중"
    status = agent.get("agent_status", "unknown")
    if status not in DELIVERABLE_STATUSES:
        return f"상태 {status}"
    if agent.get("agent") != "claude":
        return f"{agent.get('agent')} 는 입력칸 판정을 지원하지 않는다(claude 만 지원)"
    pane = run_herdr(["pane", "read", agent["pane_id"], "--ansi"], timeout=20)
    if pane.returncode != 0:
        return "입력칸 읽기 실패"
    if input_box_has_text(pane.stdout):
        return "입력칸에 입력 중(또는 판정 불가)"
    return None


def send_prompt(name_or_id: str, text: str) -> bool:
    """들어갔으면 True. 시간 초과는 들어갔을 수 있어 True 로 본다(중복 배달보다 낫다)."""
    result = run_herdr(["agent", "prompt", name_or_id, text])
    if result.returncode == 124:
        print(f"경고: prompt 시간 초과 — 배달된 것으로 본다({name_or_id})", file=sys.stderr, flush=True)
        return True
    return result.returncode == 0
