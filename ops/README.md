# agent-ops — 점검·감시·인수·일지 도구

모든 에이전트(총괄·하위 팬)가 쓰는 운영 도구. 저장소·채널·경로 값은 없고 코드와 틀만 있다.
값은 저장소마다 하나인 운영 설정 JSON 에 두고 `AGENT_OPS_CONFIG` 환경변수로 가리킨다. 상대 경로는 설정의 `repo_root` 기준.

| 명령 | 하는 일 |
|---|---|
| `agent-token-check [--dry-run\|--table]` | 매시 문맥 토큰·메모리 점검(LLM 없음). 기준 초과 팬에 프롬프트 |
| `agent-event-watch [--once] [--dry-run]` | 외부 소스(이슈 댓글·디스코드 채널)의 새 글을 사건 파일에 한 줄씩 |
| `agent-event-deliver [--once] [--dry-run]` | 쉬는 대상(`roles.<이름>.event_delivery`)에게 쌓인 사건을 입력칸이 비었을 때 prompt 로 한 번에 배달(Monitor 불필요). 급한 사건 먼저, 최소 간격, 중복 없음 |
| `agent-ack <ID…> \| --all-before HH:MM \| --all \| --list` | 배달된 사건을 처리한 뒤 끈다. 꺼진 사건은 재배달·재알림 0, 안 꺼진 사건은 `event_delivery.remind_seconds`(기본 3600)마다 재알림. 급한 종류(urgent_kinds)는 최소 간격을 무시하고 즉시 배달, DONE 은 배달 없이 같은 대장 id 의 열린 경보를 끔 |
| 감시 소스 `kakao_mac_ax`(event-watch.json) | 맥 카카오톡 방 창을 AX 로 읽어 새 글만 `NEWMSG[owner]`. 맥 유휴 60초 미만이면 미룸, 30분 넘게 못 읽으면 `WATCHFAIL` 한 줄. 맥 쪽 동작은 `ops/kakao_ax_read.applescript` |
| `agent-handoff <이름> [--note "…"] [--dry-run]` | 인계 한 명령: 일지 블록 확인·덧붙임 → 인계서 → 새 팬 → 이름 이전 → 새 세션 → 첫 지시 |
| `agent-state <이름> [wait add\|done <번호\|글 일부>\|list]` | 인계 상태 파일(열린 지시·답 대기·오늘 끝난 일) 생성, 답 대기만 손으로 관리 |
| `agent-takeover [--dry-run] <내 이름> <옛 팬>` | 교체 인수: 서비스·이름 확인, 보고 기록, 알림, 일지 확인 뒤 옛 팬 닫기 |
| `agent-worklog-draft <이름> [날짜] [--since HH:MM]` | 그날 지시·완료·보고·결정을 시간순 일지 초안으로 stdout |

유닛 설치: `ops/install-units.sh <설정> <작업 디렉터리> <점검 유닛 이름> <감시 유닛 이름> [<배달 유닛 이름>]` (enable·restart 안 함).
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
                  "min_available_bytes": 2147483648, "max_swap_ratio": 0.9, "handover_tokens_by_agent": {"a": 200000}},
  "roles": {"a": {"title": "...", "report_path": "...", "decisions_file": "...", "required_services": ["..."],
                 "role_file": "...", "handoff_dir": "...", "waiting_file": "...", "state_file": "...", "launch_model": "opus",
                 "event_delivery": {"min_interval_seconds": 60, "filter": ".", "exclude_regex": "DISCORD\\[대기\\]", "urgent_kinds": ["BLOCKED", "GONE", "ATTN"], "inline_limit": 15}}}
}
```

`notify_command` 는 마지막 인자로 본문 파일 경로를 받는다. `token_check` 의 기준값은 생략하면 위 기본값.
감시 소스 설정(`event_watch_config`)은 `interval_seconds`·`failure_alert_after`·`state_dir`·`sources`(`github_issue_comments`, `discord_channel`, `report_files`). 소스마다 `owner`(사건을 받는 팬, 예: 접수 전담 intake)·`handoff_owner`(넘길 담당 총괄)·`reason`·`added`·`close_when`·`enabled`. `report_files` 는 폴더에 생기는 새 보고서의 **파일 이름만** 사건으로 낸다(NEWREPORT, 원문 미배달).

`agent-handoff` 는 새 세션을 기다리느라 1~2분 걸릴 수 있어 Bash 도구 timeout 을 늘려(300000) 실행한다. 인계 중에는 배달기가 그 이름에 배달하지 않는다(`state/handoff.<이름>`, 새 세션의 `agent-takeover` 가 지우고 15분이 지나면 무시).

시험: `python3 -m unittest discover -s test/ops -p 'test_*.py'`
