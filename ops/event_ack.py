#!/usr/bin/env python3
"""열린 사건 목록(대상별 상태 파일 하나)과 끄기(ack).

배달한 사건은 열린 사건으로 등록하고, 받은 쪽이 처리 뒤 `agent-ack` 로 끈다. 꺼진 사건은 다시 배달·재알림하지 않고, 안 꺼진 사건만 간격마다 재알림한다.
사건 ID 는 사건 줄의 해시라 같은 줄은 언제나 같은 ID 다.
사용: agent-ack [--name <이름>] <ID...> | --all-before "[MM-DD ]HH:MM" | --all | --list
"""
from __future__ import annotations

import argparse
import datetime
import fcntl
import hashlib
import json
import os
import pathlib
import re
import sys
import time
from contextlib import contextmanager

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import herdr_io  # noqa: E402

ACKED_KEEP = 3000
EVENT_TIME = re.compile(r"^(\d\d-\d\d \d\d:\d\d)")


def event_id(line: str) -> str:
    return "E" + hashlib.sha1(line.encode()).hexdigest()[:6]


def store_path(name: str) -> pathlib.Path:
    return herdr_io.cowork_state_dir() / f"open-events.{name}.json"


@contextmanager
def locked_store(name: str):
    path = store_path(name)
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.with_suffix(".lock").open("w") as lock_file:
        fcntl.flock(lock_file, fcntl.LOCK_EX)
        try:
            store = json.loads(path.read_text(encoding="utf-8"))
        except (FileNotFoundError, json.JSONDecodeError):
            store = {}
        store.setdefault("open", {})
        store.setdefault("acked", [])
        yield store
        temporary = path.with_suffix(".tmp")
        temporary.write_text(json.dumps(store, ensure_ascii=False), encoding="utf-8")
        temporary.replace(path)


def is_acked(name: str, line: str) -> bool:
    with locked_store(name) as store:
        return event_id(line) in set(store["acked"])


def register(name: str, lines: list[str], now_seconds: float) -> None:
    with locked_store(name) as store:
        acked = set(store["acked"])
        for line in lines:
            identifier = event_id(line)
            if identifier not in acked and identifier not in store["open"]:
                store["open"][identifier] = {"line": line, "since": now_seconds, "last_alert": now_seconds}


def _close(store: dict, identifiers) -> int:
    closed = [identifier for identifier in identifiers if identifier in store["open"]]
    for identifier in closed:
        del store["open"][identifier]
    store["acked"] = (store["acked"] + [identifier for identifier in identifiers if identifier not in store["acked"]])[-ACKED_KEEP:]
    return len(closed)


def ack_ids(name: str, identifiers: list[str]) -> int:
    with locked_store(name) as store:
        return _close(store, list(identifiers))


def ack_before(name: str, cutoff: str) -> int:
    """cutoff = 'MM-DD HH:MM' 이거나 'HH:MM'(오늘). 그 시각보다 앞선 사건 줄을 끈다."""
    if re.fullmatch(r"\d\d:\d\d", cutoff):
        cutoff = f"{datetime.datetime.now():%m-%d} {cutoff}"
    with locked_store(name) as store:
        older = [identifier for identifier, item in store["open"].items()
                 if (EVENT_TIME.match(item["line"]) or [None, "99-99 99:99"])[1] < cutoff]
        return _close(store, older)


def ack_all(name: str) -> int:
    with locked_store(name) as store:
        return _close(store, list(store["open"]))


def close_by_ledger_id(name: str, ledger_id: str) -> int:
    """대장 id 의 DONE 이 오면 그 id 의 열린 경보(OVERDUE·NOART 등)를 끈다."""
    pattern = re.compile(rf"^\S+ \S+ [A-Z]+\[[^\]]*\] {re.escape(ledger_id)} ")
    with locked_store(name) as store:
        return _close(store, [identifier for identifier, item in store["open"].items() if pattern.match(item["line"])])


def open_lines(name: str) -> list[tuple[str, str]]:
    with locked_store(name) as store:
        return [(item["line"], identifier) for identifier, item in store["open"].items()]


def due_reminders(name: str, remind_seconds: float, now_seconds: float) -> list[tuple[str, str]]:
    with locked_store(name) as store:
        return [(item["line"], identifier) for identifier, item in store["open"].items() if now_seconds - item["last_alert"] >= remind_seconds]


def mark_reminded(name: str, identifiers: list[str], now_seconds: float) -> None:
    with locked_store(name) as store:
        for identifier in identifiers:
            if identifier in store["open"]:
                store["open"][identifier]["last_alert"] = now_seconds


def resolve_name(explicit: str | None) -> str:
    name = explicit or os.environ.get("COWORK_AGENT_NAME") or ""
    if not name and os.environ.get("HERDR_PANE_ID"):
        name = (herdr_io.agent_info(os.environ["HERDR_PANE_ID"]) or {}).get("name", "")
    if not name:
        sys.exit("이름을 알 수 없다 — --name <이름> 을 준다")
    return name


def main() -> int:
    parser = argparse.ArgumentParser(description="처리한 사건을 끈다(꺼진 사건은 재알림·재배달 없음)")
    parser.add_argument("ids", nargs="*", help="사건 ID(배달 묶음 맨 앞의 [E…])")
    parser.add_argument("--name")
    parser.add_argument("--all-before", metavar="시각")
    parser.add_argument("--all", action="store_true")
    parser.add_argument("--list", action="store_true")
    arguments = parser.parse_args()
    name = resolve_name(arguments.name)
    if arguments.list:
        for line, identifier in open_lines(name):
            print(f"[{identifier}] {line}")
        return 0
    if arguments.all:
        closed = ack_all(name)
    elif arguments.all_before:
        closed = ack_before(name, arguments.all_before)
    elif arguments.ids:
        closed = ack_ids(name, [identifier.strip("[]") for identifier in arguments.ids])
    else:
        parser.error("ID, --all-before, --all, --list 중 하나가 필요하다")
    print(f"{name}: {closed}건 끔")
    return 0


if __name__ == "__main__":
    sys.exit(main())
