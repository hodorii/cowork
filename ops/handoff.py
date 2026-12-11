#!/usr/bin/env python3
"""인계 한 명령: 일지 블록 확인·덧붙임 → 인계서 생성 → 새 팬 split → 이름 이전 → 새 세션 시작 → 첫 지시.

옛 세션이 하는 일은 이 명령과 판단 메모(--note) 한 줄이다. 옛 팬 종료는 새 세션의 agent-takeover 가 한다.
사용: agent-handoff <이름> [--note "<판단 메모>"] [--dry-run]   (이름 팬 안에서 실행)
설정 roles.<이름>: role_file, handoff_dir, waiting_file(선택), state_file(선택), launch_model(기본 opus), split_direction(기본 right)
"""
from __future__ import annotations

import argparse
import datetime
import json
import os
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from agent_ops_config import load_config, resolve_path, role_of  # noqa: E402
from event_log import append_event  # noqa: E402
import handoff_state  # noqa: E402
import herdr_io  # noqa: E402
import token_check_lib  # noqa: E402
import worklog_draft  # noqa: E402

COWORK_HOME = pathlib.Path(__file__).resolve().parent.parent
DEFAULT_TEMPLATE = COWORK_HOME / "ops/templates/HANDOFF-TEMPLATE.md"
SECTION_KEYS = (("열린 일", "open"), ("답 대기", "waiting"), ("끝난 일", "done"))
READY_TIMEOUT_MS = 40_000
FIRST_PROMPT_ATTEMPTS = 3


class HandoffError(Exception):
    pass


def session_context_k(agent: dict) -> str:
    session_id = (agent.get("agent_session") or {}).get("value")
    usage = token_check_lib.read_session_usage(session_id) if session_id else None
    tokens = usage["context_tokens"] if usage else None
    return f"{tokens // 1000}" if tokens else "?"


def has_worklog_block(worklog_text: str, pane_id: str) -> bool:
    """제목 끝 괄호 목록에 이 세션의 팬 id("wW:pJQ" 또는 "팬 wW:pJQ")가 있어야 한다. 이름은 인계마다 같아(<이름>-old) 앞 세션 블록과 구분되지 않는다."""
    headings = [line for line in worklog_text.splitlines() if line.startswith("## ")]
    pattern = re.compile(rf"\((?:[^()]*(?:, |팬 ))?{re.escape(pane_id)}(?:,[^()]*)?\)\s*$")
    return any(pattern.search(line) for line in headings)


def ensure_worklog_block(config: dict, name: str, agent: dict, now: datetime.datetime, is_dry_run: bool) -> str:
    """오늘 일지에 이 팬의 블록(제목 끝 괄호에 팬 id)이 없으면 일지 초안을 덧붙인다. agent-takeover 가 같은 기준으로 확인한다."""
    role = role_of(config, name)
    worklog = resolve_path(config, config["worklog_dir"]) / f"{now:%Y%m%d}.md"
    existing = worklog.read_text(encoding="utf-8") if worklog.exists() else ""
    if has_worklog_block(existing, agent["pane_id"]):
        return f"일지 블록 있음({worklog})"
    state_dir = herdr_io.cowork_state_dir()
    draft = worklog_draft.build_draft(
        now.date(), "00:00",
        worklog_draft.read_lines(state_dir / "ledger.tsv"), worklog_draft.read_lines(state_dir / "events.log"),
        worklog_draft.read_lines(resolve_path(config, role["report_path"])) if "report_path" in role else [],
        worklog_draft.read_lines(resolve_path(config, role["decisions_file"])) if "decisions_file" in role else [],
        name, role.get("title", ""), f"{name}-old, {agent['pane_id']}",
    )
    if draft.startswith("(작업일지 초안"):
        draft = f"## 00:00~{now:%H:%M} · {role.get('title', name)} — 인계 시점 기록된 사실 없음 ({name}-old, {agent['pane_id']})\n"
    if is_dry_run:
        return f"[dry-run] 일지에 덧붙일 초안:\n{draft}"
    worklog.parent.mkdir(parents=True, exist_ok=True)
    header = "" if worklog.exists() else f"# 작업일지 {now:%Y-%m-%d}\n\n"
    with worklog.open("a", encoding="utf-8") as worklog_file:
        worklog_file.write(header + draft + ("" if draft.endswith("\n") else "\n"))
    return f"일지 초안을 덧붙임({worklog})"


def next_handoff_path(handoff_dir: pathlib.Path, name: str, now: datetime.datetime) -> pathlib.Path:
    for suffix in "abcdefghijklmnopqrstuvwxyz":
        path = handoff_dir / f"SESSION-HANDOFF-{name}-{now:%y%m%d}{suffix}.md"
        if not path.exists():
            return path
    raise HandoffError("오늘 인계서 기호가 모두 찼다")


def render_handoff(template: str, name: str, agent: dict, role_file: str, sections: dict[str, list[str]],
                   agent_lines: list[str], note: str, now: datetime.datetime, suffix_mark: str, watch_lines: list[str] | None = None) -> str:
    header, *parts = re.split(r"(?m)^(?=## )", template)
    replacements = {"<이름>": name, "<날짜+기호>": suffix_mark, "<시각>": f"{now:%H:%M}", "<N>k": f"{session_context_k(agent)}k",
                    "<ROLE 파일 경로>": role_file, "<팬 id>": agent["pane_id"], "<내 이름>": name}
    for placeholder, value in replacements.items():
        header = header.replace(placeholder, value)
    out = [header.rstrip("\n"), ""]
    for part in parts:
        title = part.splitlines()[0]
        key = next((value for prefix, value in SECTION_KEYS if title.startswith(f"## {prefix}")), None)
        if key:
            lines = sections[key] or ["없음"]
            out += [title] + [f"- {line}" for line in lines] + [""]
        elif title.startswith("## current 감시"):
            out += [title] + (watch_lines or ["- current 소스 없음"]) + [""]
        elif title.startswith("## 총괄 팬"):
            out += [title] + (agent_lines or ["없음"]) + [""]
        else:
            out.append(part.rstrip("\n") + "\n")
    if note:
        out += ["## 인계 판단 메모(옛 세션)", note, ""]
    return "\n".join(out)


def agent_lines_for(config: dict, name: str) -> list[str]:
    names = set(config.get("token_check", {}).get("targets", [])) - {name}
    return [f"- {agent['name']} {agent['pane_id']} ({agent.get('agent_status')})" for agent in herdr_io.list_agents() if agent.get("name") in names]


def current_watch_lines(config: dict, name: str = "") -> list[str]:
    """감시 설정에서 이 총괄이 owner 인 소스를 인계서에 옮긴다(owner 없는 소스는 pm 몫). 점검은 새 세션이 한다(닫는 조건 지난 것 빼기, 새 일 넣기)."""
    if "event_watch_config" not in config:
        return []
    try:
        watch_config = json.loads(resolve_path(config, config["event_watch_config"]).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return [f"- 감시 설정을 읽지 못함({config['event_watch_config']}) — 직접 확인한다"]
    lines = [f"- {source['label']} [{'받는 팬' if source.get('owner') == name else '넘김받는 곳'}] — {source.get('reason', '이유 없음')} (추가 {source.get('added', '?')}, 닫는 조건: {source.get('close_when', '없음')})"
             + ("" if source.get("enabled", True) else " [꺼짐]")
             for source in watch_config["sources"] if name in (source.get("owner", config.get("default_watch_owner", "pm")), source.get("handoff_owner"))]
    return lines + ["- 점검: 닫는 조건이 지난 것은 설정에서 빼고, 새 일에 맞는 것을 넣는다. owner 를 넘길 소스는 새 owner 로 바꾼다. pm 의 디스코드 소통(discord-pm-watch)은 상시라 건드리지 않는다."]


def pane_id_from(result) -> str:
    return json.loads(result.stdout)["result"]["pane"]["pane_id"]


def start_new_session(name: str, old_pane: str, cwd: str, role: dict) -> str:
    """새 팬을 만들고 세션을 시작한다. 실패하면 만든 팬을 닫고 예외. 이름 이전(옛 팬 → <이름>-old)은 호출한 쪽이 먼저 한다."""
    split = herdr_io.run_herdr(["pane", "split", old_pane, "--direction", role.get("split_direction", "right"), "--cwd", cwd, "--no-focus"])
    if split.returncode != 0:
        raise HandoffError(f"새 팬 만들기 실패: {split.stderr.strip()[:200]}")
    new_pane = pane_id_from(split)
    try:
        started = herdr_io.run_herdr(["agent", "start", name, "--kind", "claude", "--pane", new_pane, "--", "--model", role.get("launch_model", "opus")], timeout=40)
        if started.returncode != 0:
            raise HandoffError(f"새 세션 시작 실패: {started.stderr.strip()[:200]}")
        ready = herdr_io.run_herdr(["agent", "wait", name, "--until", "idle", "--timeout", str(READY_TIMEOUT_MS)], timeout=READY_TIMEOUT_MS // 1000 + 10)
        if ready.returncode != 0:
            raise HandoffError("새 세션이 입력 대기 상태가 되지 않았다")
    except Exception:
        herdr_io.run_herdr(["pane", "close", new_pane])
        raise
    return new_pane


def send_with_retry(name: str, text: str) -> None:
    """새 세션이 아직 준비 중이면 거절하므로 idle 을 기다렸다 다시 보낸다. 끝내 안 되면 알리고 중단한다."""
    for _ in range(FIRST_PROMPT_ATTEMPTS):
        if herdr_io.send_prompt(name, text):
            return
        herdr_io.run_herdr(["agent", "wait", name, "--until", "idle", "--timeout", "8000"], timeout=12)
    herdr_io.handoff_marker_path(name).unlink(missing_ok=True)
    raise HandoffError(f"새 세션({name})에 지시를 넣지 못했다 — 새 팬에서 인계서를 직접 읽게 하고, 끝나면 agent-takeover 를 실행한다")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("name")
    parser.add_argument("--note", default="", help="옛 세션의 판단 메모 한 줄")
    parser.add_argument("--dry-run", action="store_true")
    arguments = parser.parse_args()
    name, is_dry_run = arguments.name, arguments.dry_run
    config_path = os.environ.get("AGENT_OPS_CONFIG", "")
    config = load_config()
    role = role_of(config, name)
    now = datetime.datetime.now()

    me = herdr_io.agent_info(os.environ.get("HERDR_PANE_ID", ""))
    if me is None or me.get("name") != name:
        raise HandoffError(f"이 팬의 herdr 이름이 {name} 이 아니다(현재 '{(me or {}).get('name')}') — {name} 팬 안에서 실행한다")
    if herdr_io.agent_info(f"{name}-old") is not None:
        raise HandoffError(f"{name}-old 가 이미 있다 — 앞선 인계가 끝나지 않았다. 닫은 뒤 다시 실행한다")
    for key in ("role_file", "handoff_dir"):
        if key not in role:
            raise HandoffError(f"설정 roles.{name}.{key} 가 없다")

    print(ensure_worklog_block(config, name, me, now, is_dry_run))
    sections = handoff_state.build_sections(config, name, now)
    if not is_dry_run and "state_file" in role:
        state_target = resolve_path(config, role["state_file"])
        handoff_state.write_atomic(state_target, handoff_state.render_state(name, sections, now))
    template_path = pathlib.Path(role["handoff_template"]).expanduser() if "handoff_template" in role else DEFAULT_TEMPLATE
    handoff_path = next_handoff_path(resolve_path(config, role["handoff_dir"]), name, now)
    role_file = str(resolve_path(config, role["role_file"]))
    text = render_handoff(template_path.read_text(encoding="utf-8"), name, me, role_file, sections, agent_lines_for(config, name),
                          arguments.note, now, handoff_path.stem.rsplit("-", 1)[-1], current_watch_lines(config, name))
    takeover = f"AGENT_OPS_CONFIG={config_path} {COWORK_HOME}/bin/agent-takeover {name} {name}-old"
    first_instruction = f"{role_file} 를 읽고, 인계서 {handoff_path} 를 읽고, 그대로 이어받는다. 마지막 단계로 `{takeover}` 를 실행한다."
    if is_dry_run:
        print(f"[dry-run] 인계서 {handoff_path}:\n{text}\n[dry-run] 순서: pane split({role.get('split_direction', 'right')}, --no-focus) → "
              f"옛 팬 이름 {name}-old → agent start {name} (모델 {role.get('launch_model', 'opus')}) → 첫 지시: {first_instruction}")
        return 0

    handoff_path.parent.mkdir(parents=True, exist_ok=True)
    handoff_path.write_text(text, encoding="utf-8")
    marker = herdr_io.handoff_marker_path(name)
    marker.parent.mkdir(parents=True, exist_ok=True)
    marker.write_text(f"{now.isoformat()} {me['pane_id']}\n", encoding="utf-8")
    renamed = herdr_io.run_herdr(["agent", "rename", me["pane_id"], f"{name}-old"])
    if renamed.returncode != 0:
        marker.unlink(missing_ok=True)
        raise HandoffError(f"옛 팬 이름 변경 실패: {renamed.stderr.strip()[:200]}")
    try:
        new_pane = start_new_session(name, me["pane_id"], me.get("cwd") or os.getcwd(), role)
    except Exception:
        restored = herdr_io.run_herdr(["agent", "rename", me["pane_id"], name])
        marker.unlink(missing_ok=True)
        if restored.returncode != 0:
            append_event(f"{now:%m-%d %H:%M:%S} ATTN[{name}] 인계 실패 뒤 이름을 되돌리지 못했다 — herdr agent rename {me['pane_id']} {name} 로 직접 되돌릴 것")
            print(f"경고: 옛 팬 이름이 {name}-old 로 남았다. `herdr agent rename {me['pane_id']} {name}` 로 직접 되돌린다.", file=sys.stderr)
        raise
    herdr_io.run_herdr(["pane", "rename", new_pane, f"{name} · 인계 이어받기"])
    send_with_retry(name, f"/rename {name}")
    send_with_retry(name, first_instruction)
    print(f"인계 시작: 새 팬 {new_pane}, 인계서 {handoff_path}. 이 세션은 새 일을 받지 않는다 — 새 세션이 agent-takeover 로 이 팬을 닫는다.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except HandoffError as error:
        print(f"중단: {error}", file=sys.stderr)
        sys.exit(1)
