#!/usr/bin/env python3
"""외부 감시 통합: 설정의 소스(이슈 댓글·디스코드 채널)의 새 항목을 cowork 사건 파일(events.log)에 한 줄씩 적는다.

소스마다 owner(책임 총괄)를 두면 사건 줄이 `KIND[<owner>] <라벨> 본문` 이 되어 그 총괄의 agent-events 필터(`\\[<owner>\\]`)와 배달기가 받는다.
owner 가 없으면 `KIND[<라벨>] 본문`. 소스에는 reason·added·close_when 을 적어 인계 때 점검한다. `"enabled": false` 는 건너뛴다(권한·확정 대기 중인 것).

감시받는 에이전트는 `agent-events <이름> --merged` 하나만 걸면 된다. 소스 설정: 운영 설정의 event_watch_config.
마지막으로 본 id 는 상태 파일에 두어 재시작해도 중복·누락이 없다(첫 실행은 기준선만 잡는다).

사용: agent-event-watch [--once] [--dry-run] [--config 파일]
  --once     한 번 조회하고 끝난다(소스별 상태를 출력).
  --dry-run  사건 파일과 상태 파일에 쓰지 않고 적을 줄만 출력한다.
"""
from __future__ import annotations

import argparse
import datetime
import json
import os
import pathlib
import re
import subprocess
import sys
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from agent_ops_config import load_config, resolve_path  # noqa: E402
from event_log import append_event, sanitize_line  # noqa: E402

EVENT_TEXT_LIMIT = 260
DISCORD_PAGE_SIZE = 50
DISCORD_TOKEN_COMMAND: list[str] = []
DISCORD_TOKEN_CWD: str | None = None
KST = datetime.timezone(datetime.timedelta(hours=9))


def watch_state_path(watch_config: dict) -> pathlib.Path:
    state_dir = os.environ.get("AGENT_EVENT_WATCH_STATE_DIR") or watch_config.get("state_dir") or "~/.cache/agent-event-watch"
    return pathlib.Path(state_dir).expanduser() / "state.json"


def source_key(source: dict) -> str:
    if source["type"] == "github_issue_comments":
        return f"comments:{source['repo']}#{source['issue']}"
    if source["type"] == "forum_report":
        return f"forum:{source['label']}"
    return f"discord:{source['channel_id']}"


def one_line(text: str, limit: int = EVENT_TEXT_LIMIT) -> str:
    return sanitize_line(text or "").strip()[:limit]


def format_event_line(now: datetime.datetime, kind: str, label: str, text: str) -> str:
    return f"{now:%m-%d %H:%M:%S} {kind}[{label}] {one_line(text)}"


def select_new_items(items: list[dict], last_id: int) -> list[dict]:
    return sorted((item for item in items if int(item["id"]) > last_id), key=lambda item: int(item["id"]))


def describe_comment(comment: dict) -> str:
    created = datetime.datetime.fromisoformat(comment["created_at"].replace("Z", "+00:00")).astimezone(KST)
    return f"{comment['user']['login']} {created:%m-%d %H:%M}: {one_line(comment.get('body'), 200)} {comment.get('html_url', '')}"


def describe_message(message: dict) -> str:
    created = datetime.datetime.fromisoformat(message["timestamp"]).astimezone(KST)
    author = message["author"].get("global_name") or message["author"]["username"]
    attachment_note = f" [첨부 {len(message['attachments'])}]" if message.get("attachments") else ""
    return f"{created:%m-%d %H:%M} {author}: {one_line(message.get('content'), 220)}{attachment_note}"


def fetch_issue_comments(source: dict) -> list[dict]:
    workdir = str(pathlib.Path(source["workdir"]).expanduser())
    endpoint = f"repos/{source['repo']}/issues/{source['issue']}/comments?per_page=100"
    result = subprocess.run(
        ["direnv", "exec", workdir, "gh", "api", "--paginate", "--slurp", endpoint],
        capture_output=True, text=True, timeout=60, check=True,
    )
    return [comment for page in json.loads(result.stdout) for comment in page]


def discord_token() -> str:
    command = DISCORD_TOKEN_COMMAND
    if not command:
        raise RuntimeError("운영 설정에 discord_token_command 가 없다")
    result = subprocess.run(command, capture_output=True, text=True, timeout=30, check=True, cwd=DISCORD_TOKEN_CWD)
    return result.stdout.strip()


def fetch_channel_messages(source: dict, after_id: int | None) -> list[dict]:
    token = discord_token()
    collected: list[dict] = []
    cursor = after_id
    while True:
        query = f"?limit={DISCORD_PAGE_SIZE}" + (f"&after={cursor}" if cursor else "")
        request = urllib.request.Request(
            f"https://discord.com/api/v10/channels/{source['channel_id']}/messages{query}",
            headers={"Authorization": f"Bot {token}", "User-Agent": "DiscordBot (local, 1.0)"},
        )
        with urllib.request.urlopen(request, timeout=20) as response:
            page = json.load(response)
        collected += page
        if after_id is None or len(page) < DISCORD_PAGE_SIZE:
            return collected
        cursor = max(int(message["id"]) for message in page)


def forum_events(report: dict) -> list[tuple[str, str]]:
    """포럼 점검 보고(JSON)에서 새 글(NEWTHREAD)·새 댓글(NEWREPLY) 사건을 뽑는다."""
    events = []
    for kind, field in (("NEWTHREAD", "new_threads"), ("NEWREPLY", "updated_threads")):
        for thread in report.get(field, []):
            messages = thread.get("new_messages") or []
            latest = messages[-1] if kind == "NEWREPLY" and messages else (messages[0] if messages else {})
            tags = f" [{', '.join(thread['tags'])}]" if thread.get("tags") else ""
            body = f" — {latest.get('author', '?')}: {one_line(latest.get('content'), 160)}" if latest else ""
            events.append((kind, f"{thread.get('name', '?')}{tags}{body}"))
    return events


def poll_forum(source: dict, emit, is_dry_run: bool = False) -> str:
    """기존 포럼 점검 도구(command, 보고 JSON 을 stdout 으로)를 이 소스 전용 상태 폴더로 돌린다. 도구가 상태를 스스로 관리한다."""
    if is_dry_run:
        return "dry-run: 포럼 도구는 실행하면 상태를 바꿔 실제 사건을 잃게 하므로 건너뜀"
    state_dir = pathlib.Path(source.get("state_dir", f"~/.cache/agent-event-watch/forum-{source['label']}")).expanduser()
    state_dir.mkdir(parents=True, exist_ok=True)
    environment = {**os.environ, "CODYSSEY_FORUM_STATE_DIR": str(state_dir)}
    result = subprocess.run(source["command"], capture_output=True, text=True, timeout=120, check=True, env=environment)
    report = json.loads(result.stdout)
    if report.get("first_run"):
        return f"기준선(스레드 {len(report.get('all_threads', []))}개)"
    events = forum_events(report)
    for kind, text in events:
        if source.get("owner"):
            emit(kind, source["owner"], f"{source['label']} {text}")
        else:
            emit(kind, source["label"], text)
    return f"새 {len(events)}건" if events else "새 항목 없음"


def poll_source(source: dict, state: dict, emit, commit, is_dry_run: bool = False) -> str:
    """새 항목을 emit 하고 상태를 갱신한다. 상태 문자열(기준선·새 N건·없음)을 돌려준다."""
    if source["type"] == "forum_report":
        return poll_forum(source, emit, is_dry_run)
    key = source_key(source)
    last_id = state.get(key)
    if source["type"] == "github_issue_comments":
        items, kind, describe = fetch_issue_comments(source), "NEWCOMMENT", describe_comment
    else:
        items, kind, describe = fetch_channel_messages(source, last_id), "NEWMSG", describe_message
    if last_id is None:
        state[key] = max((int(item["id"]) for item in items), default=0)
        return f"기준선 {state[key]}"
    new_items = select_new_items(items, last_id)
    for item in new_items:
        if source.get("owner"):
            emit(kind, source["owner"], f"{source['label']} {describe(item)}")
        else:
            emit(kind, source["label"], describe(item))
        state[key] = int(item["id"])
        commit()
    return f"새 {len(new_items)}건" if new_items else "새 항목 없음"


def load_state(path: pathlib.Path) -> dict:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (FileNotFoundError, json.JSONDecodeError):
        return {}


def save_state(path: pathlib.Path, state: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix(".tmp")
    temporary.write_text(json.dumps(state, ensure_ascii=False, indent=1), encoding="utf-8")
    temporary.replace(path)


def poll_all(config: dict, state: dict, failure_streaks: dict, is_dry_run: bool, state_path: pathlib.Path) -> dict:
    statuses = {}
    enabled_keys = {source_key(source) for source in config["sources"] if source.get("enabled") is not False}
    for source in config["sources"]:
        if source.get("enabled") is False:
            if source_key(source) not in enabled_keys:  # 같은 대상을 켜 둔 다른 항목의 기준선은 지우지 않는다
                state.pop(source_key(source), None)  # 다시 켤 때 그동안의 글이 한꺼번에 사건이 되지 않게 기준선을 새로 잡는다
            continue
        key = source_key(source)

        def emit(kind: str, label: str, text: str) -> None:
            line = format_event_line(datetime.datetime.now(), kind, label, text)
            print(("[dry-run] " if is_dry_run else "") + line, flush=True)
            if not is_dry_run:
                append_event(line)

        def commit() -> None:
            if not is_dry_run:
                save_state(state_path, state)

        try:
            statuses[source["label"]] = poll_source(source, state, emit, commit, is_dry_run)
            failure_streaks[key] = 0
        except Exception as error:  # noqa: BLE001 - 한 소스의 실패가 나머지 감시를 막지 않는다
            failure_streaks[key] = failure_streaks.get(key, 0) + 1
            statuses[source["label"]] = f"조회 실패({type(error).__name__}) {failure_streaks[key]}회째"
            if failure_streaks[key] == config.get("failure_alert_after", 5) and not is_dry_run:
                append_event(format_event_line(datetime.datetime.now(), "WATCHFAIL", source["label"], f"감시 소스 조회가 연속 실패: {one_line(str(error), 120)}"))
        commit()
    return statuses


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--once", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--config", default=None, help="감시 소스 설정(기본: 운영 설정의 event_watch_config)")
    arguments = parser.parse_args()
    global DISCORD_TOKEN_COMMAND, DISCORD_TOKEN_CWD
    ops_config = load_config()
    DISCORD_TOKEN_COMMAND = ops_config.get("discord_token_command", [])
    DISCORD_TOKEN_CWD = str(ops_config["repo_root"])
    watch_config_path = pathlib.Path(arguments.config) if arguments.config else resolve_path(ops_config, ops_config["event_watch_config"])
    config = json.loads(watch_config_path.read_text(encoding="utf-8"))
    state_path = watch_state_path(config)
    state = load_state(state_path)
    failure_streaks: dict = {}
    while True:
        statuses = poll_all(config, state, failure_streaks, arguments.dry_run, state_path)
        if arguments.once:
            for label, status in statuses.items():
                print(f"{label}: {status}")
            return 0
        time.sleep(config.get("interval_seconds", 60))


if __name__ == "__main__":
    sys.exit(main())
