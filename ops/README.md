# agent-ops — 점검·감시·인수·일지 도구

모든 에이전트(총괄·하위 팬)가 쓰는 운영 도구. 저장소·채널·경로 값은 없고 코드와 틀만 있다.
값은 저장소마다 하나인 운영 설정 JSON 에 두고 `AGENT_OPS_CONFIG` 환경변수로 가리킨다. 상대 경로는 설정의 `repo_root` 기준.

| 명령 | 하는 일 |
|---|---|
| `agent-token-check [--dry-run\|--table]` | 매시 문맥 토큰·메모리 점검(LLM 없음). 기준 초과 팬에 프롬프트 |
| `agent-event-watch [--once] [--dry-run]` | 외부 소스(이슈 댓글·디스코드 채널)의 새 글을 사건 파일에 한 줄씩 |
| `agent-takeover [--dry-run] <내 이름> <옛 팬>` | 교체 인수: 서비스·이름 확인, 보고 기록, 알림, 일지 확인 뒤 옛 팬 닫기 |
| `agent-worklog-draft <이름> [날짜] [--since HH:MM]` | 그날 지시·완료·보고·결정을 시간순 일지 초안으로 stdout |

유닛 설치: `ops/install-units.sh <설정> <작업 디렉터리> <점검 유닛 이름> <감시 유닛 이름>` (enable·restart 안 함).
틀: `ops/templates/ROLE-TEMPLATE.md`(역할별), `ops/templates/HANDOFF-TEMPLATE.md`(인계서 공용).
사건 한 줄 쓰기: `ops/event_log.py` 의 `append_event`.

## 설정

```json
{
  "repo_root": "/path/to/repo",
  "worklog_dir": "ops/worklog",
  "notify_command": ["/usr/bin/python3", "scripts/send_notice.py"],
  "discord_token_command": ["..."],
  "event_watch_config": "ops/event-watch.json",
  "token_check": {"log": "...", "targets": ["a", "b"], "alert_agent": "a",
                  "handover_tokens": 300000, "fresh_session_tokens": 150000, "recent_minutes": 60,
                  "min_available_bytes": 2147483648, "max_swap_ratio": 0.9},
  "roles": {"a": {"title": "...", "report_path": "...", "decisions_file": "...", "required_services": ["..."]}}
}
```

`notify_command` 는 마지막 인자로 본문 파일 경로를 받는다. `token_check` 의 기준값은 생략하면 위 기본값.
감시 소스 설정(`event_watch_config`)은 `interval_seconds`·`failure_alert_after`·`state_dir`·`sources`(`github_issue_comments`, `discord_channel`).

시험: `python3 -m unittest discover -s test/ops -p 'test_*.py'`
