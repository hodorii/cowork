#!/usr/bin/env python3
"""인계 상태 파일: 열린 지시·답 대기·오늘 끝난 일. 기존 기록(ledger.tsv·사건 파일·한줄보고·결정 문서)에서 만들고, 손으로 적는 것은 답 대기뿐이다.

사용: agent-state <이름>                      상태 파일을 새로 만들어(roles.<이름>.state_file) 출력
      agent-state <이름> wait add "<글>"       답 대기에 한 줄 추가
      agent-state <이름> wait done <번호>      답 대기에서 지움(번호는 wait list 의 것)
      agent-state <이름> wait list
"""
from __future__ import annotations

import argparse
import datetime
import os
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from agent_ops_config import load_config, resolve_path, role_of  # noqa: E402
import worklog_draft  # noqa: E402

OPEN_STATUSES = ("open", "late", "noart", "unaccepted")
OPEN_ORDER_LIMIT = 25
COWORK_STATE_DIR = pathlib.Path(os.environ.get("COWORK_STATE_DIR") or pathlib.Path.home() / ".agents/cowork/state")


def waiting_path(config: dict, role: dict) -> pathlib.Path:
    return resolve_path(config, role["waiting_file"])


def read_waiting(path: pathlib.Path) -> list[str]:
    try:
        return [line[2:].strip() for line in path.read_text(encoding="utf-8").splitlines() if line.startswith("- ")]
    except FileNotFoundError:
        return []


def write_waiting(path: pathlib.Path, items: list[str]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix(".tmp")
    temporary.write_text("".join(f"- {item}\n" for item in items), encoding="utf-8")
    temporary.replace(path)


def open_orders(ledger_lines: list[str], owner: str) -> tuple[list[str], int]:
    """(최근순 열린 지시 줄, 전체 열린 수). 줄 = '대상 ← 지시서 (상태)'."""
    rows = []
    for line in ledger_lines:
        columns = line.rstrip("\n").split("\t")
        if len(columns) >= 8 and columns[2] == owner and columns[7] in OPEN_STATUSES:
            rows.append((int(columns[1]), f"{columns[3]} ← {pathlib.Path(columns[4]).name} ({columns[7]})"))
    rows.sort(reverse=True)
    return [text for _, text in rows[:OPEN_ORDER_LIMIT]], len(rows)


def finished_today(config: dict, role: dict, owner: str, day: datetime.date) -> list[str]:
    events = worklog_draft.read_lines(COWORK_STATE_DIR / "events.log")
    progress = worklog_draft.read_lines(resolve_path(config, role["report_path"])) if "report_path" in role else []
    decisions = worklog_draft.read_lines(resolve_path(config, role["decisions_file"])) if "decisions_file" in role else []
    items = worklog_draft.parse_events(events, day, owner) + worklog_draft.parse_progress_report(progress, day) + worklog_draft.parse_decisions(decisions, day)
    return [f"{time} {kind}: {worklog_draft.clip(text)}" for time, kind, text in sorted(items)]


def build_sections(config: dict, name: str, now: datetime.datetime) -> dict[str, list[str]]:
    role = role_of(config, name)
    orders, total = open_orders(worklog_draft.read_lines(COWORK_STATE_DIR / "ledger.tsv"), name)
    if total > len(orders):
        orders.append(f"(그 밖에 열린 지시 {total - len(orders)}건 — ledger.tsv)")
    return {
        "open": orders,
        "waiting": read_waiting(waiting_path(config, role)) if "waiting_file" in role else [],
        "done": finished_today(config, role, name, now.date()),
    }


def render_state(name: str, sections: dict[str, list[str]], now: datetime.datetime) -> str:
    def block(title: str, lines: list[str]) -> list[str]:
        return [f"## {title}"] + [f"- {line}" for line in lines or ["없음"]] + [""]
    out = [f"# {name} 상태 ({now:%Y-%m-%d %H:%M} 생성 — 자동 생성, 손으로 고치지 않는다)", ""]
    return "\n".join(out + block("열린 지시(대장)", sections["open"]) + block("답 대기(손으로 관리: agent-state wait)", sections["waiting"]) + block("오늘 끝난 일", sections["done"]))


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("name")
    parser.add_argument("action", nargs="*")
    arguments = parser.parse_args()
    config = load_config()
    role = role_of(config, arguments.name)
    if arguments.action[:1] == ["wait"]:
        path, items = waiting_path(config, role), read_waiting(waiting_path(config, role))
        verb = arguments.action[1] if len(arguments.action) > 1 else "list"
        if verb == "add" and len(arguments.action) == 3:
            write_waiting(path, items + [arguments.action[2]])
        elif verb == "done" and len(arguments.action) == 3 and arguments.action[2].isdigit() and 1 <= int(arguments.action[2]) <= len(items):
            del items[int(arguments.action[2]) - 1]
            write_waiting(path, items)
        elif verb != "list":
            sys.exit("사용: wait add \"<글>\" | wait done <번호> | wait list")
        for number, item in enumerate(read_waiting(path), 1):
            print(f"{number}. {item}")
        return 0
    now = datetime.datetime.now()
    text = render_state(arguments.name, build_sections(config, arguments.name, now), now)
    if "state_file" in role:
        target = resolve_path(config, role["state_file"])
        target.parent.mkdir(parents=True, exist_ok=True)
        temporary = target.with_suffix(".tmp")
        temporary.write_text(text, encoding="utf-8")
        temporary.replace(target)
    sys.stdout.write(text)
    return 0


if __name__ == "__main__":
    sys.exit(main())
