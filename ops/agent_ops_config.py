"""agent-* 운영 도구 공통 설정 로더. 설정 파일은 AGENT_OPS_CONFIG 환경변수로 지정한다(저장소마다 하나).

상대 경로는 설정의 repo_root(없으면 현재 디렉터리) 기준이다. 역할별 값은 roles.<이름> 아래에 둔다.
"""
from __future__ import annotations

import json
import os
import pathlib
import sys

CONFIG_ENV = "AGENT_OPS_CONFIG"


def load_config(path: str | os.PathLike | None = None) -> dict:
    config_path = path or os.environ.get(CONFIG_ENV)
    if not config_path:
        sys.exit(f"{CONFIG_ENV} 환경변수가 없다 — 운영 설정 파일 경로를 지정한다")
    config = json.loads(pathlib.Path(config_path).expanduser().read_text(encoding="utf-8"))
    config["repo_root"] = pathlib.Path(config.get("repo_root", ".")).expanduser().resolve()
    return config


def resolve_path(config: dict, value: str) -> pathlib.Path:
    path = pathlib.Path(value).expanduser()
    return path if path.is_absolute() else config["repo_root"] / path


def role_of(config: dict, name: str) -> dict:
    try:
        return config["roles"][name]
    except KeyError:
        sys.exit(f"설정 roles 에 '{name}' 이 없다")
