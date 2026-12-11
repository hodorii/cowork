"""토큰·메모리 점검 판정 로직. 기준값은 아래 기본값이며 운영 설정 token_check 로 바꾼다(apply_thresholds)."""
from __future__ import annotations

import datetime
import glob
import json
import os
import re

HANDOVER_TOKENS = 300_000
FRESH_SESSION_TOKENS = 150_000
RECENT_MINUTES = 60
MIN_AVAILABLE_BYTES = 2 * 1024**3
MAX_SWAP_RATIO = 0.90
AUTOMATED_PROMPT_PREFIXES = ("방송:", "토큰 점검(자동)", "메모리 경보(자동)")

ACTION_HANDOVER = "즉시 인계"
ACTION_FRESH_SESSION = "다음 지시는 새 세션"

_THRESHOLD_KEYS = {
    "handover_tokens": "HANDOVER_TOKENS",
    "fresh_session_tokens": "FRESH_SESSION_TOKENS",
    "recent_minutes": "RECENT_MINUTES",
    "min_available_bytes": "MIN_AVAILABLE_BYTES",
    "max_swap_ratio": "MAX_SWAP_RATIO",
}


def apply_thresholds(settings: dict) -> None:
    for key, name in _THRESHOLD_KEYS.items():
        if key in settings:
            globals()[name] = settings[key]


_ANSI = re.compile(r"\x1b\[[0-9;]*m")


def minutes_between(earlier_iso: str | None, now: datetime.datetime) -> int | None:
    if not earlier_iso:
        return None
    earlier = datetime.datetime.fromisoformat(earlier_iso.replace("Z", "+00:00"))
    return int((now - earlier).total_seconds() // 60)


def read_session_usage(session_id: str, projects_glob: str = "~/.claude/projects/*") -> dict | None:
    paths = glob.glob(os.path.expanduser(f"{projects_glob}/{session_id}.jsonl"))
    if not paths:
        return None
    context_tokens = last_usage_at = last_user_text = last_user_at = None
    with open(paths[0], encoding="utf-8", errors="replace") as session_file:
        for line in session_file:
            try:
                entry = json.loads(line)
            except ValueError:
                continue
            message = entry.get("message")
            if not isinstance(message, dict):
                continue
            if entry.get("type") == "assistant" and message.get("usage"):
                usage = message["usage"]
                context_tokens = sum(
                    usage.get(key, 0)
                    for key in ("input_tokens", "cache_read_input_tokens", "cache_creation_input_tokens")
                )
                last_usage_at = entry.get("timestamp")
            elif entry.get("type") == "user":
                text = _user_text(message.get("content"))
                if text and not text.lstrip().startswith("<"):
                    last_user_text = text
                    if not is_automated_prompt(text):
                        last_user_at = entry.get("timestamp")
    return {"context_tokens": context_tokens, "last_usage_at": last_usage_at, "last_user_text": last_user_text, "last_user_at": last_user_at}


def _user_text(content) -> str:
    if isinstance(content, str):
        return content
    return " ".join(
        part.get("text", "") for part in (content or []) if isinstance(part, dict) and part.get("type") == "text"
    )


def is_automated_prompt(user_text: str | None) -> bool:
    return bool(user_text) and user_text.lstrip().startswith(AUTOMATED_PROMPT_PREFIXES)


def has_real_typed_input(pane_ansi_text: str) -> bool:
    """마지막 ❯ 줄에서 흐린(\\x1b[2m) 글씨는 자동완성이므로 입력으로 보지 않는다."""
    prompt_lines = [line for line in pane_ansi_text.splitlines() if "❯" in line]
    if not prompt_lines:
        return False
    after_prompt = prompt_lines[-1].split("❯", 1)[1].replace("\xa0", " ")
    leading = re.match(r"(?:\s|\x1b\[0m)*", after_prompt).end()
    rest = after_prompt[leading:]
    if not _ANSI.sub("", rest).strip():
        return False
    return not rest.startswith("\x1b[2m")


def judge_agent(
    context_tokens: int | None,
    status: str,
    idle_minutes: int | None,
    last_user_text: str | None,
    has_typed_input: bool,
    handover_tokens: int | None = None,
) -> str | None:
    """보낼 조치(ACTION_*)를 돌려주고, 보내지 않을 때는 None."""
    if context_tokens is None or status in ("blocked", "waiting"):
        return None
    if has_typed_input or is_automated_prompt(last_user_text):
        return None
    is_recent = status == "working" or (idle_minutes is not None and idle_minutes <= RECENT_MINUTES)
    if is_recent:
        return ACTION_HANDOVER if context_tokens > (handover_tokens or HANDOVER_TOKENS) else None
    return None


def needs_fresh_session(context_tokens: int | None, status: str, idle_minutes: int | None) -> bool:
    """쉬는 팬은 프롬프트로 깨우지 않으므로 로그에만 남기는 상태."""
    if context_tokens is None or status == "working":
        return False
    return context_tokens >= FRESH_SESSION_TOKENS and (idle_minutes is None or idle_minutes > RECENT_MINUTES)


def judge_alert_agent(context_tokens: int | None, status: str, idle_minutes: int | None, handover_tokens: int | None = None) -> str | None:
    if context_tokens is None:
        return None
    if needs_fresh_session(context_tokens, status, idle_minutes):
        return ACTION_FRESH_SESSION
    is_recent = status == "working" or (idle_minutes is not None and idle_minutes <= RECENT_MINUTES)
    return ACTION_HANDOVER if is_recent and context_tokens > (handover_tokens or HANDOVER_TOKENS) else None


def is_memory_low(available_bytes: int, swap_total_bytes: int, swap_used_bytes: int) -> bool:
    swap_ratio = swap_used_bytes / swap_total_bytes if swap_total_bytes else 0
    return available_bytes < MIN_AVAILABLE_BYTES or swap_ratio >= MAX_SWAP_RATIO
