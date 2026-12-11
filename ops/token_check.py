#!/usr/bin/env python3
"""매시 토큰·메모리 점검(LLM 없음). 대상·기준값·알림 명령은 운영 설정의 token_check 절.

사용: agent-token-check [--dry-run | --table]   (--dry-run = 보내지 않고 판정만 출력, 로그도 쓰지 않음)
"""
from __future__ import annotations

import argparse
import datetime
import json
import os
import pathlib
import subprocess
import sys
import tempfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import herdr_io  # noqa: E402
import token_check_lib as lib  # noqa: E402
from agent_ops_config import load_config, resolve_path  # noqa: E402

CONFIG = load_config()
SETTINGS = CONFIG["token_check"]
lib.apply_thresholds(SETTINGS)
LOG_PATH = resolve_path(CONFIG, SETTINGS["log"])
NOTIFY_COMMAND = [str(resolve_path(CONFIG, part)) if part.endswith(".py") else part for part in CONFIG["notify_command"]]
TARGET_NAMES = tuple(SETTINGS["targets"])
ALERT_NAME = SETTINGS["alert_agent"]
HANDOVER_TOKENS_BY_AGENT = SETTINGS.get("handover_tokens_by_agent", {})


def run(command: list[str]) -> str:
    environment = {**os.environ, "LC_ALL": "C"}
    return subprocess.run(command, capture_output=True, text=True, timeout=60, check=False, env=environment).stdout


def list_agents() -> dict[str, dict]:
    agents = json.loads(run(["herdr", "agent", "list"]))["result"]["agents"]
    return {agent["name"]: agent for agent in agents if agent.get("name")}


def measure(agent: dict, now: datetime.datetime) -> dict:
    session_id = (agent.get("agent_session") or {}).get("value")
    usage = lib.read_session_usage(session_id) if session_id else None
    usage = usage or {"context_tokens": None, "last_usage_at": None, "last_user_text": None}
    usage["idle_minutes"] = lib.minutes_between(usage["last_usage_at"], now)
    usage["status"] = agent.get("agent_status", "unknown")
    return usage


def read_memory() -> dict:
    fields = {}
    for line in run(["free", "-b"]).splitlines():
        parts = line.split()
        if parts and parts[0].startswith("Mem"):
            fields["available"] = int(parts[-1])
        elif parts and parts[0].startswith("Swap"):
            fields["swap_total"], fields["swap_used"] = int(parts[1]), int(parts[2])
    return fields


def top_processes_by_rss(count: int = 5) -> list[str]:
    lines = run(["ps", "-eo", "user:12,rss,args", "--sort=-rss"]).splitlines()[1 : count + 1]
    rows = []
    for line in lines:
        user, rss_kib, command = line.split(None, 2)
        rows.append(f"{user} {int(rss_kib) // 1024}MiB {command[:80]}")
    return rows


def send_prompt(agent_name: str, message: str, is_dry_run: bool) -> str:
    if is_dry_run:
        return f"[dry-run] herdr agent prompt {agent_name} \"{message}\""
    if not herdr_io.send_prompt(agent_name, message):
        return f"전송 실패→{agent_name}"
    return f"보냄→{agent_name}"


def check_tokens(is_dry_run: bool, now: datetime.datetime) -> tuple[list[str], list[str]]:
    agents = list_agents()
    log_parts, actions = [], []
    for name in TARGET_NAMES:
        agent = agents.get(name)
        if agent is None:
            log_parts.append(f"{name} 없음")
            continue
        usage = measure(agent, now)
        context_k = "?" if usage["context_tokens"] is None else f"{usage['context_tokens'] // 1000}k"
        idle = "-" if usage["idle_minutes"] is None else f"{usage['idle_minutes']}m"
        pane_text = run(["herdr", "pane", "read", agent["pane_id"], "--ansi"])
        if name == ALERT_NAME:
            action = lib.judge_alert_agent(usage["context_tokens"], usage["status"], usage["idle_minutes"], HANDOVER_TOKENS_BY_AGENT.get(name))
        else:
            action = lib.judge_agent(
                usage["context_tokens"], usage["status"], usage["idle_minutes"],
                usage["last_user_text"], herdr_io.input_box_has_text(pane_text), HANDOVER_TOKENS_BY_AGENT.get(name),
            )
        if action and (herdr_io.is_handoff_in_progress(name) or (name == ALERT_NAME and herdr_io.input_box_has_text(pane_text))):
            action = None
        note = action or ("휴지·새 세션 필요(전송 안 함)" if lib.needs_fresh_session(
            usage["context_tokens"], usage["status"], usage["idle_minutes"]) else "정상")
        log_parts.append(f"{name} {context_k} {usage['status']} 휴지{idle} → {note}")
        if action:
            message = f"토큰 점검(자동): 문맥 {context_k}·{usage['status']} — 정본 기준대로 {action} (인계는 agent-handoff {name})"
            actions.append(send_prompt(name, message, is_dry_run))
    return log_parts, actions


def check_memory(is_dry_run: bool) -> tuple[str, list[str]]:
    memory = read_memory()
    gib = 1024**3
    swap_percent = 100 * memory["swap_used"] // memory["swap_total"] if memory["swap_total"] else 0
    summary = f"가용 {memory['available'] / gib:.1f}GiB 스왑 {swap_percent}%"
    if not lib.is_memory_low(memory["available"], memory["swap_total"], memory["swap_used"]):
        return summary, []
    body = "메모리 경보(자동): " + summary + "\n큰 프로세스 상위 5:\n" + "\n".join(top_processes_by_rss())
    if is_dry_run:
        return summary, [f"[dry-run] 알림 전송+{ALERT_NAME} 한 줄\n{body}"]
    with tempfile.NamedTemporaryFile("w", suffix=".txt", delete=False, encoding="utf-8") as body_file:
        body_file.write(body)
    run([*NOTIFY_COMMAND, body_file.name])
    pathlib.Path(body_file.name).unlink(missing_ok=True)
    herdr_io.send_prompt(ALERT_NAME, f"메모리 경보(자동): {summary} — 알림 전송함, 하위 팬 닫기는 판단 필요")
    return summary, [f"메모리 경보 전송(알림+{ALERT_NAME})"]


def print_table(now: datetime.datetime) -> None:
    for name, agent in list_agents().items():
        if name not in TARGET_NAMES:
            continue
        usage = measure(agent, now)
        user_idle = lib.minutes_between(usage.get("last_user_at"), now)
        print(agent["pane_id"], name, usage["status"], f"ctx={usage['context_tokens']}",
              f"usage={usage['idle_minutes']}m", f"user={user_idle}m")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--table", action="store_true", help="대상 팬의 문맥·마지막 활동 표만 출력하고 끝낸다")
    arguments = parser.parse_args()
    is_dry_run = arguments.dry_run
    now = datetime.datetime.now(datetime.timezone.utc)
    if arguments.table:
        print_table(now)
        return 0
    token_log, token_actions = check_tokens(is_dry_run, now)
    memory_summary, memory_actions = check_memory(is_dry_run)
    actions = token_actions + memory_actions
    line = f"{now.astimezone():%Y-%m-%d %H:%M} | {memory_summary} | " + "; ".join(token_log) + \
        " | 조치: " + (" / ".join(a.splitlines()[0] for a in actions) or "없음")
    print(line)
    for action in actions:
        print(action)
    if not is_dry_run:
        with LOG_PATH.open("a", encoding="utf-8") as log_file:
            log_file.write(line + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
