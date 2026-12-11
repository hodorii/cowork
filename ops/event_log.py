"""cowork 사건 파일(events.log)에 한 줄을 덧붙이는 공용 함수. 위치는 COWORK_STATE_DIR."""
from __future__ import annotations

import fcntl
import os
import pathlib
import re

EXTERNAL_KINDS = ("NEWMSG", "NEWCOMMENT", "NEWTHREAD", "NEWREPLY")  # 바깥 사람이 쓴 글이 담기는 사건 종류
_LINE_BREAKERS = re.compile("[\x00-\x1f\x7f-\x9f\u2028\u2029]+")


def events_path() -> pathlib.Path:
    state_dir = os.environ.get("COWORK_STATE_DIR") or pathlib.Path.home() / ".agents/cowork/state"
    return pathlib.Path(state_dir) / "events.log"


def sanitize_line(text: str) -> str:
    """한 줄 사건에 줄 나눔·제어 문자(유니코드 줄 구분자 포함)가 남으면 읽는 쪽에서 가짜 사건 줄이 된다."""
    return _LINE_BREAKERS.sub(" ", text)


def append_event(line: str) -> None:
    line = sanitize_line(line)
    path = events_path()
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a", encoding="utf-8") as events_file:
        fcntl.flock(events_file, fcntl.LOCK_EX)
        events_file.write(line + "\n")
