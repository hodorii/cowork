# cowork

터미널 팬에서 도는 여러 CLI 코딩 에이전트(claude · opencode · agy)에게 일을 맡기고
결과를 받는 **규약**과, 그 규약을 에이전트에게 로드시키는 **스킬**.

멀티플렉서는 영속 세션 · 상태 인식 · 제어 채널을 준다. 메시지 큐 · 스케줄러 · 충돌
방지는 주지 않는다 — 그 자리를 인박스 규약과 worktree 격리로 메운다.

```
guide/멀티에이전트-협업.md          규약의 정본
skill/SKILL.md                      에이전트가 로드하는 실행판
bin/tmux-agent                      팬의 에이전트를 제어하는 CLI
hooks/tmux-agent-state.sh           에이전트 상태를 팬 옵션에 기록하는 훅
plugins/opencode/tmux-agent-state.js opencode 서버 플러그인
tmux.conf.example                   상태 표시·포커스 훅 설정
install.sh                          링크 하나 걸고 나머지 설정을 출력한다
```

## 무엇을 푸는가

여러 에이전트를 동시에 굴리면 매번 같은 데서 미끄러진다.

- 세션을 안 비우고 지시해서 앞 작업 맥락이 섞인다
- 이름 없는 팬에 일을 줘서 나중에 누가 뭘 하는지 모른다
- 긴 지시를 프롬프트로 밀어 깨진다
- 침묵을 완료로 읽는다
- 화면을 되읽으려다 alt-screen 에 막힌다

가이드는 이걸 **지시 프로토콜 4단계**(비우기 → 이름 → 제목 → 인박스 파일)와
**완료 판정은 상태가 아니라 산출물로** 라는 규칙으로 막는다.

## 두 백엔드

herdr 과 tmux 를 모두 다룬다. 스킬이 실행 시 어디에 있는지 판별한다.

|  | herdr | tmux |
|---|---|---|
| 상태 감지 | 화면 파싱 — 통합 없이 아무 CLI 나 | 에이전트별 훅 |
| 완료 푸시 | 없음 | `tmux wait-for` |
| 계층 | workspace > tab > pane | session > window > pane |

본문은 tmux 기준이고 herdr 명령은 스킬 부록 A 의 대조표에 있다.

## 상태

| 상태 | 뜻 |
|---|---|
| `working` | 턴 진행 중 |
| `waiting` | 승인·질문 대기 |
| `done` | 끝났는데 **사람이 아직 보지 않았다** |
| `idle` | 입력 대기 |

`done` 은 에이전트 상태가 아니라 읽음 표시다. 끝나는 순간 그 팬이 화면에 보이지
않았으면 `done`, 보였으면 `idle` 이고, 사람이 포커스를 옮기면 내려간다. 배경으로
돌린 일 중 **놓친 완료**를 드러내는 것이 목적이다.

## transcript 로 결과 회수하기

claude 는 alt-screen 이라 긴 응답을 화면에서 되읽지 못한다. 대신 transcript 를 읽는다.

```bash
TRANSCRIPT=$(tmux-agent get <이름> | jq -r .transcript)
python3 - "$TRANSCRIPT" <<'PY'
import json, sys
rows = [json.loads(l) for l in open(sys.argv[1]) if l.strip()]
last = [r for r in rows if r.get("type") == "assistant"][-1]
print("".join(b.get("text", "") for b in last["message"]["content"]
                                if b.get("type") == "text"))
PY
```

이 경로가 있으므로 결과 회수용으로 보고 파일을 요구할 필요가 없다 —
**산출물 자체가 보고서일 때만** 요구한다.

## 쓰려면

```bash
git clone https://github.com/hodorii/cowork.git
cd cowork && ./install.sh
```

`install.sh` 는 **설정 파일을 고치지 않는다.** `bin/tmux-agent` 를 `~/.local/bin` 에
링크하고, 나머지는 clone 위치가 채워진 설정 조각을 출력한다 — 필요한 것만 골라 넣으면 된다.

필요한 것: `tmux` 3.3+ · `jq` · 상태를 보고할 에이전트(claude · opencode · agy).

팀 규약에 맞게 인박스 경로와 이름 접두(`probe-` · `spec-` · `impl-` · `review-` · `pm`)를
조정한다.

## 동작 방식

```
에이전트 훅  ──▶  팬 옵션 @agent_status      ──▶  tmux 상태줄 아이콘
                        │
                        └─▶  tmux wait-for   ──▶  tmux-agent wait / prompt --wait
```

상주 프로세스가 없다. 이미 도는 tmux 서버가 상태 저장소이자 신호 채널이다.
에이전트가 훅으로 직접 보고하므로 화면을 파싱해 추측하지 않는다.

🔴 **`tmux wait-for` 는 엣지가 아니라 래치다.** 대기자 없이 보낸 신호는 저장됐다가 다음
대기자에게 즉시 전달된다. 직접 쓸 때는 기다리기 전에 묵은 신호를 비워라 — `tmux-agent` 는
이미 그렇게 한다.

```bash
while timeout 0.05 tmux wait-for <채널> 2>/dev/null; do :; done
```

## 에이전트별 지원 범위

| | working | waiting | done · idle |
|---|---|---|---|
| claude | ✓ | ✓ | ✓ |
| opencode | ✓ | ✓ | ✓ |
| agy | ✓ | — | ✓ |

`agy` 는 권한 요청 이벤트가 CLI 에 없어 `waiting` 을 낼 수 없다.
`done`·`idle` 은 tmux 가 판정하므로 에이전트 종류와 무관하다.

## 라이선스

MIT
