#!/usr/bin/env python3
"""작업일지 초안: 그날의 지시 대장·사건 파일·그 팬의 보고함 파일·결정 문서에서 사실을 모아 시간순 md 로 stdout 에 낸다.

쓰기는 하지 않는다. 사람(에이전트)이 worklog 스킬 규칙대로 오늘 일지에 덧붙인다.
사용: agent-worklog-draft <이름> [날짜 YYYY-MM-DD|YYYYMMDD] [--since HH:MM]
이름의 보고 파일(report_path)과 결정 문서(decisions_file)는 운영 설정 roles.<이름> 에서 읽는다(없으면 건너뜀).
"""
from __future__ import annotations

import argparse
import datetime
import os
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from agent_ops_config import load_config, resolve_path, role_of  # noqa: E402

COWORK_STATE_DIR = pathlib.Path(os.environ.get("COWORK_STATE_DIR") or pathlib.Path.home() / ".agents/cowork/state")
TEXT_LIMIT = 170


def clip(text: str) -> str:
    text = re.sub(r"\s+", " ", text).strip()
    return text if len(text) <= TEXT_LIMIT else text[: TEXT_LIMIT - 1] + "…"


def parse_ledger(lines: list[str], day: datetime.date, owner: str) -> tuple[list[tuple], list[tuple]]:
    """(그날 pm 이 낸 지시 항목, 그중 아직 닫히지 않은 것) 를 돌려준다. 항목 = (HH:MM, 종류, 글)."""
    orders, open_orders = [], []
    for line in lines:
        columns = line.rstrip("\n").split("\t")
        if len(columns) < 8 or columns[2] != owner:
            continue
        issued = datetime.datetime.fromtimestamp(int(columns[1]))
        item = (f"{issued:%H:%M}", "지시", f"{columns[3]} ← {pathlib.Path(columns[4]).name}")
        if issued.date() == day:
            orders.append(item)
        if issued.date() == day and columns[7] in ("open", "late", "noart", "unaccepted"):
            open_orders.append(item[:2] + (f"{columns[3]} — {pathlib.Path(columns[4]).name} ({columns[7]})",))
    return orders, open_orders


def parse_events(lines: list[str], day: datetime.date, owner: str) -> list[tuple]:
    prefix = f"{day:%m-%d} "
    pattern = re.compile(rf"^{re.escape(prefix)}(\d\d:\d\d):\d\d DONE\[{re.escape(owner)}\] \S+ (\S+) 산출물 도착: (.+)$")
    items = []
    for line in lines:
        match = pattern.match(line.strip())
        if match:
            items.append((match.group(1), "완료", f"{match.group(2)} → {pathlib.Path(match.group(3)).name}"))
    return items


def parse_progress_report(lines: list[str], day: datetime.date) -> list[tuple]:
    pattern = re.compile(rf"^- {re.escape(f'{day:%m-%d}')} (\d\d:\d\d) (.+)$")
    return [(m.group(1), "보고", m.group(2)) for m in map(pattern.match, lines) if m]


def parse_decisions(lines: list[str], day: datetime.date) -> list[tuple]:
    full_date = re.compile(rf"{day:%Y-%m-%d} (\d\d:\d\d)")
    short_date = re.compile(rf"^(?:- )?{day:%m-%d} (\d\d:\d\d) (.+)$")
    items = []
    for line in lines:
        head = line[:120]
        short = short_date.match(line)
        full = full_date.search(head)
        if short:
            items.append((short.group(1), "결정", short.group(2)))
        elif full:
            items.append((full.group(1), "결정", line.lstrip("- ")))
    return items


def read_lines(path: pathlib.Path) -> list[str]:
    try:
        return path.read_text(encoding="utf-8").splitlines()
    except FileNotFoundError:
        return []


def render_draft(items: list[tuple], open_orders: list[tuple], day: datetime.date, owner: str, title: str, label: str = "") -> str:
    if not items:
        return f"(작업일지 초안 {day}: 사실 없음)\n"
    items = sorted(items, key=lambda item: item[0])
    out = [f"## {items[0][0]}~{items[-1][0]} · {title} — 초안 ({label or owner})", "### 확인된 것(시간순)"]
    out += [f"- {time} {kind}: {clip(text)}" for time, kind, text in items]
    out += ["### 미결(그날 낸 지시 중 대장에 열린 것)"]
    out += [f"- {clip(text)}" for _, _, text in open_orders] or ["- 없음"]
    return "\n".join(out) + "\n"


def build_draft(day: datetime.date, since: str, ledger, events, progress, decisions, owner: str, title: str = "", label: str = "") -> str:
    orders, open_orders = parse_ledger(ledger, day, owner)
    items = orders + parse_events(events, day, owner) + parse_progress_report(progress, day) + parse_decisions(decisions, day)
    return render_draft([item for item in items if item[0] >= since], open_orders, day, owner, title or owner, label)


def parse_day(text: str) -> datetime.date:
    return datetime.datetime.strptime(text.replace("-", ""), "%Y%m%d").date()


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("name", help="herdr 에이전트 이름(운영 설정 roles 의 키)")
    parser.add_argument("date", nargs="?", default=None)
    parser.add_argument("--since", default="00:00")
    arguments = parser.parse_args()
    config = load_config()
    role = role_of(config, arguments.name)
    optional_lines = lambda key: read_lines(resolve_path(config, role[key])) if key in role else []  # noqa: E731
    day = parse_day(arguments.date) if arguments.date else datetime.date.today()
    sys.stdout.write(build_draft(
        day, arguments.since,
        read_lines(COWORK_STATE_DIR / "ledger.tsv"), read_lines(COWORK_STATE_DIR / "events.log"),
        optional_lines("report_path"), optional_lines("decisions_file"), arguments.name, role.get("title", ""),
    ))
    return 0


if __name__ == "__main__":
    sys.exit(main())
