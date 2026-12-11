"""herdr CLI 를 부르는 공용 함수와 프롬프트 배달 조건. 배달하는 모든 서비스가 같은 조건을 쓴다."""
from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import pathlib

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import token_check_lib  # noqa: E402

HERDR_BIN = os.environ.get("HERDR_BIN") or shutil.which("herdr") or str(pathlib.Path.home() / ".local/bin/herdr")
DELIVERABLE_STATUSES = ("idle", "done")


def run_herdr(arguments: list[str], timeout: int = 30) -> subprocess.CompletedProcess:
    environment = {key: value for key, value in os.environ.items() if not key.startswith("HERDR_")}
    return subprocess.run([HERDR_BIN, *arguments], capture_output=True, text=True, timeout=timeout, check=False, env=environment)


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


def delivery_blocker(agent: dict | None) -> str | None:
    """프롬프트를 넣어도 되면 None, 아니면 이유. 입력칸에 사람이 친 글이 있으면 끼어들지 않는다."""
    if agent is None:
        return "대상 없음"
    status = agent.get("agent_status", "unknown")
    if status not in DELIVERABLE_STATUSES:
        return f"상태 {status}"
    pane_text = run_herdr(["pane", "read", agent["pane_id"], "--ansi"], timeout=20).stdout
    if token_check_lib.has_real_typed_input(pane_text):
        return "입력칸에 입력 중"
    return None


def send_prompt(name_or_id: str, text: str) -> bool:
    return run_herdr(["agent", "prompt", name_or_id, text]).returncode == 0
