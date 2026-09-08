# cowork

터미널 팬에서 도는 여러 CLI 코딩 에이전트(claude · opencode · agy)에게 일을 맡기고
결과를 받는 **규약**과, 그 규약을 에이전트에게 로드시키는 **스킬**.

멀티플렉서는 영속 세션 · 상태 인식 · 제어 채널을 준다. 메시지 큐 · 스케줄러 · 충돌
방지는 주지 않는다 — 그 자리를 인박스 규약과 worktree 격리로 메운다.

```
guide/멀티에이전트-협업.md   규약의 정본
skill/SKILL.md               에이전트가 로드하는 실행판 (Claude Code · opencode 스킬 형식)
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

스킬을 에이전트가 읽는 위치에 둔다.

```bash
git clone https://github.com/hodorii/cowork.git
mkdir -p <프로젝트>/.claude/skills/cowork
cp cowork/skill/SKILL.md <프로젝트>/.claude/skills/cowork/
```

가이드의 `<저장소루트>` 를 실제 경로로 바꾸고, 팀 규약에 맞게 인박스 경로와
이름 접두(`probe-` · `spec-` · `impl-` · `review-` · `pm`)를 조정한다.

스킬 본문이 부르는 `tmux-agent` 는 별도 도구다. 이 저장소에는 규약과 스킬만 있다.

## 라이선스

MIT
