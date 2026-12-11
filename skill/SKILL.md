---
name: cowork
description: "Dispatch work to and read results from other coding agents running in terminal panes (다른 팬·에이전트에게 지시·확인, 팬 생성·분할, 병렬 에이전트 운용). Works in both tmux (via tmux-agent) and herdr — detects which and uses the right commands. Includes the mandatory dispatch checklist (clear → rename agent → rename pane → inbox file) and the agent-bus inbox convention. Do not use for background shell work in the current pane."
---

# cowork — 팬 간 에이전트 협업

여러 CLI 에이전트가 팬 단위로 동시에 살아있을 때 서로 일을 맡기고 결과를 받는 규약이다.
멀티플렉서는 **영속 세션 · 상태 인식 · 제어 채널**을 준다. 메시지 큐·스케줄러·충돌
방지는 주지 않는다 — 그 자리를 인박스 규약과 worktree 격리로 메운다.

규약의 정본은 `guide/멀티에이전트-협업.md` 다. 이 스킬은 그 실행판이다.

## 0. 용어

| 이 문서 | herdr | tmux | ID 예 |
|---|---|---|---|
| **팬** | pane | pane | `w1:p1` · `%12` |
| **탭** | tab | window | `w1:t1` · `@2` |
| **워크스페이스** | workspace | session | `w1` · `$2` |

**팬**은 터미널 하나이고 에이전트가 사는 최소 단위다. **에이전트**는 팬 안에서 도는
CLI(claude · opencode · agy)이고, 팬은 에이전트 없이도 존재한다.

🔴 **"세션" 은 수식어 없이 쓰지 않는다** — **대화 세션**(`/clear` 로 비우는 에이전트의 맥락) ·
**멀티플렉서 세션**(herdr `default` · tmux 세션) · **워크스페이스**가 서로 다른 것이다.

## 1. 어디에 있는지 먼저 확인한다

백엔드가 둘이다. 통합은 서로를 모르고 각자 자기 환경에서만 동작하므로 섞이지 않는다.

```bash
if   [ -n "${TMUX:-}" ];        then MUX=tmux    # 주력. 아래 본문이 이 기준이다
elif [ "${HERDR_ENV:-}" = 1 ];  then MUX=herdr   # 명령만 다르다 — 부록 A
else echo "멀티플렉서 밖이다. 다른 팬을 제어하지 않는다." >&2; exit 1
fi
```

멀티플렉서 밖이면 **아무것도 하지 않고 그렇게 말한다.** 밖에서 포커스된 세션을
들여다보거나 제어하지 않는다.

## 2. 상태

| 상태 | 뜻 |
|---|---|
| `working` | 턴 진행 중 |
| `waiting` | 승인·질문 대기. **프롬프트를 밀면 거부된다** |
| `done` | 끝났는데 **사람이 아직 보지 않았다** |
| `idle` | 입력 대기 (사람이 본 상태) |
| `settled` | `waiting` · `done` · `idle`. "턴이 멈췄다" 를 한 채널로 기다릴 때 |
| `unknown` | 분류 실패 또는 훅 없는 팬. **완료의 증거가 아니다** |

tmux 는 에이전트가 훅으로 직접 보고하므로 추측이 없다. herdr 은 화면을 파싱해
추측하므로 claude 에서 `unknown` 이 잦다 — 그때는 `read` 로 교차 확인한다.

**`done` 은 에이전트 상태가 아니라 읽음 표시다.** 끝나는 순간 그 팬이 화면에 보이지
않았으면 `done`, 보였으면 `idle` 이다. 사람이 그 팬으로 포커스를 옮기면 `done` → `idle`
로 내려간다. 표시 우선순위에서 `idle` 보다 위에 있는 것도 그래서다 — **놓친 완료**를
드러내는 것이 목적이다.

배경으로 돌린 일이 끝났는지 훑을 때 쓴다.

```bash
tmux-agent list | jq -r '.agents[] | select(.state=="done") | .label'
```

**agy 는 `waiting` 을 낼 수 없다.** 권한 요청 이벤트가 CLI 에 없다.

## 3. 대상 지정

```
%12          팬 ID
--current    이 팬 자신
reviewer     살아있는 에이전트 이름
```

이름은 `[a-z][a-z0-9_-]{0,31}` 이고 살아있는 에이전트 사이에서 유일해야 한다.
**이름이 정본이다** — 팬 ID 는 팬을 옮기면 바뀐다.

식별자는 JSON 응답에서 파싱한다. 사이드바 순서나 예시에서 유추하지 않는다.

## 4. 🔴 지시 체크리스트 — 네 단계, 순서대로, 매번

**네 단계를 다 하기 전에는 지시한 것이 아니다.**

```bash
# 1. 같은 산출물을 잇는 게 아니면 대화 세션을 비운다
tmux-agent prompt <이름> "/clear"                     # opencode 는 /new
tmux-agent read   <이름> --lines 12                   # 비워졌는지 눈으로 확인
# 2. 앞으로 할 일로 이름을 바꾼다  (접두: probe- / spec- / impl- / review- / pm)
tmux-agent rename <팬> <역할이름>
# 3. 업무를 제목에 드러낸다
tmux-agent title <팬> "<역할이름> · <한 줄 업무>"
# 4. 지시서는 파일로, 프롬프트에는 경로와 요지만
tmux-agent prompt <이름> "지시서대로 수행하라: .agents/bus/<이름>/inbox/<파일>.md — <요지 2~3줄>"
```

**`/clear` 는 상태 전이를 만들지 않는다.** `--wait` 를 붙이면 `agent_prompt_stalled` 가
난다 — 정상이다. 다만 그것만으로는 "즉시 처리됨" 인지 "입력칸에 남았음" 인지 구분되지
않으므로 `read` 로 확인한다. 남았으면 다음 프롬프트가 뒤에 붙어 **비우지 않은 채로 지시**가 간다.

**새 일인가?** "같은 산출물을 잇는가" 로 판단한다. 작성 중인 보고서에 절을 더하면 연속이고,
**다른 산출물이면 새 일이다** — 에이전트가 스스로 발견한 것이라도. 애매하면 비운다.

**이름은 지금 하는 일을 말한다.** 프롬프트와 같은 호흡에 바꾼다. **무명 팬에 일을 주지 않는다.**

| 역할 | 이름 |
|---|---|
| 설계 | `spec-<주제>` |
| 구현 | `impl-<주제>` |
| 검증 | `review-<주제>` · `adversary` |
| 조사 | `probe-<주제>` |
| 조정 | `pm` |

## 5. 자리 만들기 → 에이전트 기동

`start` 는 자리를 만들지 않는다. 먼저 셸 프롬프트에 있는 팬이 있어야 한다.

```bash
tmux-agent layout                       # suggest 필드가 right/down 을 알려준다
PANE=$(tmux-agent split --current --direction right --cwd "$PWD" --no-focus | jq -r .pane_id)
tmux-agent start reviewer --kind claude --pane "$PANE" -- <네이티브 인자>
```

넓은 팬은 오른쪽으로, 좁거나 세로로 긴 팬은 아래로 쪼갠다. 같은 방향으로 반복해서
쪼개면 쓸 수 없이 좁은 열이 된다. 에이전트 5~9 개면 **3열 ~3행**, 10~12 개면 4열 ~3행 —
세로 4행을 넘기면 팬 높이가 10행 밑으로 떨어진다. **열 구조는 만들 때 정한다.**

사용자의 포커스는 부르는 팬에 둔다(`--no-focus`). 사용자가 요청하지 않았으면
워크스페이스·탭·worktree·다른 cwd 를 만들지 않는다 — 기본은 **같은 탭의 형제 팬, 같은 cwd** 다.

**`start` 는 화면이 멎을 때까지 기다린다.** 상태 훅은 TUI 가 입력을 받기 전에 발생하므로
훅만 믿으면 아직 뜨는 중인 에이전트에 지시를 밀게 된다. 준비 안 되면 `agent_not_ready`.

## 6. 보내기 · 기다리기 · 읽기

```bash
tmux-agent prompt <이름> "<지시>" --wait --timeout 300   # 초 단위
tmux-agent wait   <이름> --until waiting --timeout 120
tmux-agent read   <이름> --source recent-unwrapped --lines 200
tmux-agent get    <이름>
tmux-agent send-keys <이름> Escape                      # tmux 키 이름: C-c, Escape, Enter

# 일반 명령 (에이전트가 아닌 프로세스)
tmux-agent run "$PANE" "<명령>"
tmux-agent wait-output "$PANE" --match "<문자열>" --timeout 300
```

`prompt --wait` 는 **턴이 시작됐다가 끝나기를** 기다린다. 5초 안에 상태 전이가 없으면
`agent_prompt_stalled`. 이미 `waiting` 인 에이전트에는 입력을 보내지 않고 거부한다 —
승인 UI 를 먼저 `read` 로 보고 **사람에게 물어라. 대신 승인하지 않는다.**

`--source` 는 `recent-unwrapped` 가 기본 선택(랩 합침). `visible`·`recent` 는 특수 용도.

## 7. 긴 응답은 화면이 아니라 transcript 에서

claude 는 alt-screen 이라 `read` 로 긴 응답을 되읽지 못한다. `--lines` 를 늘려도 안 나오면
회수 불가다. **transcript 를 읽어라.**

```bash
TRANSCRIPT=$(tmux-agent get <이름> | jq -r .transcript)
```

추출 스니펫은 `guide/인박스-규약.md`. 이 경로가 있으므로 결과 회수용으로 outbox 파일을
요구할 필요가 없다 — **산출물 자체가 보고서일 때만** 요구한다(조사·리뷰·비교분석, 여러
에이전트가 이어받는 산출물, 나중에 근거로 꺼낼 것).

지시는 항상 파일로 준다. `.agents/bus/<이름>/inbox/YYYYMMDD-HHMM-<주제>.md` 이고
**에이전트가 일하는 저장소** 기준 상대경로로 쓴다 — 어느 팬에서 떴는지가 기준이 아니다.
규약 정본은 `guide/인박스-규약.md`.

## 8. 완료 대기는 폴링하지 마라

상태가 바뀌면 훅이 tmux 신호 채널로 알린다.

```bash
tmux wait-for agent:%12:settled     # 그 팬이 멈출 때까지
tmux wait-for agent:any:waiting     # 아무 팬이나 승인 대기에 걸릴 때까지
```

🔴 **`wait-for` 는 엣지가 아니라 래치다.** 대기자 없이 보낸 신호는 저장됐다가 다음
대기자에게 즉시 전달된다. 직접 쓸 때는 기다리기 전에 묵은 신호를 비워라.

```bash
while timeout 0.05 tmux wait-for <채널> 2>/dev/null; do :; done
```

`tmux-agent wait` 와 `prompt --wait` 는 이미 배수한다. **herdr 에는 푸시가 없다** —
거기서는 배경 감시를 직접 건다.

## 9. 안전·조정 규칙

- **완료 판정은 상태가 아니라 산출물로 한다.** 상태는 "멈췄다" 를 말할 뿐 "끝났다" 와
  "중단됐다" 를 구분하지 못한다.
- 🔴 **침묵을 성공으로 읽지 마라.** 감시는 완료뿐 아니라 **승인 대기 · 산출물 없는 지속
  `idle` · 에이전트 소멸**도 이벤트로 내야 한다.
- 감시는 `agent-events <이름> --merged` 하나만 건다(외부 소스는 `agent-event-watch` 가 같은 사건 파일에 적는다). 교체 인수는 `agent-takeover <내 이름> <옛 팬>`, 일지 초안은 `agent-worklog-draft <이름>`(`ops/README.md`).
- 배경으로 장시간 작업을 시작하면 `agent-report longrun` 으로 등록한다(규칙은 `guide/멀티에이전트-협업.md` 의 "배경 장시간 작업은 등록한다").
- 배경 작업은 `--no-focus`. 사용자가 요청하지 않았으면 포커스를 뺏지 않는다.
- **내가 만들지 않은 세션·윈도·탭·팬은 닫지 않는다.**
- **멀티플렉서 세션 안에서 서버를 내리지 않는다** — `tmux kill-server` · `herdr server stop` 은
  모든 팬 프로세스를 죽인다. 실험은 별도 이름의 세션에서 한다.

---

## 부록 A — herdr 에서는

개념과 순서는 같고 명령과 응답 모양만 다르다. **설치된 바이너리가 문법의 정본이다**
(`herdr --help`, 그룹을 인자 없이 실행). 단, `herdr workspace create` 처럼 기본값으로
실행되는 변경 명령은 탐색용으로 부르지 않는다.

| tmux | herdr |
|---|---|
| `tmux-agent list` · `get` · `current` | `herdr agent list` · `agent get` · `pane current --current` |
| `tmux-agent rename <팬> <이름>` | `herdr agent rename <팬> <이름>` |
| `tmux-agent title <팬> "<제목>"` | `herdr pane rename <팬> "<제목>"` |
| `tmux-agent split --current --direction right --cwd "$PWD" --no-focus` | `herdr pane split --current --direction right --cwd "$PWD" --no-focus` |
| `tmux-agent start <이름> --kind claude --pane <팬>` | `herdr agent start <이름> --kind claude --pane <팬>` |
| `--timeout 300` (초) | `--timeout 300000` (**밀리초**) |
| `send-keys <이름> Escape` · `C-c` | `agent send-keys <이름> esc` · `ctrl+c` |
| `--until waiting` | `--until blocked` |
| `jq -r .pane_id` | `jq -r .result.pane.pane_id` |

herdr 고유 사항:

- 팬 ID 는 `w1:t1:p1` 꼴이고 워크스페이스로 한정된다. `pane move` 후에는
  `.result.move_result.pane.pane_id` 로 이어간다 — 옛 ID 를 타깃으로 쓰지 않는다.
- 호출자 컨텍스트가 환경변수로 들어온다: `$HERDR_WORKSPACE_ID` · `$HERDR_TAB_ID` · `$HERDR_PANE_ID`.
- 상태에 `done`(목격되지 않은 백그라운드 완료)이 있다. 탭 보기·focus 로 seen 처리되며
  CLI 읽기로는 처리되지 않는다.
- **서버 재기동 시 이름과 팬 제목이 지워진다.** 내리기 전에 `herdr agent list` 를 받아두고
  올린 뒤 재적용한다. tmux 는 팬 옵션이 서버 수명 동안 유지되어 이 문제가 거의 없다.
- `herdr pane move` 는 탭 간 이동만 된다(같은 탭이면 `reason: same_tab`).
- 통합 상태 점검: `herdr integration status [--outdated-only]` · `herdr integration install <cli>`.
