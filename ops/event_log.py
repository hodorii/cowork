"""cowork 사건 파일(events.log)에 한 줄을 덧붙이는 공용 함수. 위치는 COWORK_STATE_DIR."""
from __future__ import annotations

import fcntl
import os
import pathlib


def events_path() -> pathlib.Path:
    state_dir = os.environ.get("COWORK_STATE_DIR") or pathlib.Path.home() / ".agents/cowork/state"
    return pathlib.Path(state_dir) / "events.log"


def append_event(line: str) -> None:
    path = events_path()
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a", encoding="utf-8") as events_file:
        fcntl.flock(events_file, fcntl.LOCK_EX)
        events_file.write(line + "\n")
