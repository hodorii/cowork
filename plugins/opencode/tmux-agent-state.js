// opencode 서버 플러그인: 에이전트 상태를 tmux pane 옵션에 기록한다.
//
// 같은 저장소의 hooks/tmux-agent-state.sh 를 호출한다. claude(훅)·agy(hooks.json)와
// 같은 스크립트를 쓰므로 상태 기록 방식은 한 곳에만 있다.
//
// tui 가 아니라 server 플러그인인 이유: plugin/ 디렉터리 자동 탐색은 서버
// 플러그인만 대상으로 한다. TUI 플러그인은 tui.json(c) 의 plugin 배열로만
// 등록된다. 서버 프로세스도 pane 의 환경변수를 물려받으므로 TMUX_PANE 은
// 여기서도 유효하다. (herdr 의 opencode 통합이 같은 구조다)

import { spawn } from "node:child_process"
import { fileURLToPath } from "node:url"

const AGENT_NAME = "opencode"
// 이 파일 위치를 기준으로 저장소 안의 훅을 찾는다. 심볼릭 링크로 설치해도
// Node 가 실경로로 해석하므로 그대로 동작한다. 다른 데 두었으면 환경변수로 덮는다.
const STATE_SCRIPT =
  process.env.COWORK_STATE_SCRIPT ||
  fileURLToPath(new URL("../../hooks/tmux-agent-state.sh", import.meta.url))

// 이벤트 타입 -> 상태. 실행 중인 opencode(1.18.x)가 실제로 발행하는 이름이다.
// permission.updated 는 구버전 타입 정의에만 있고 런타임에는 오지 않는다.
const STATE_BY_EVENT_TYPE = new Map([
  ["permission.asked", "waiting"],
  ["question.asked", "waiting"],
  ["session.error", "waiting"],
  ["permission.replied", "working"],
  ["question.replied", "working"],
  ["question.rejected", "working"],
  ["session.compacted", "working"],
  ["session.idle", "idle"],
])

const STATE_BY_SESSION_STATUS = new Map([
  ["idle", "idle"],
  ["busy", "working"],
  ["retry", "working"],
])

function runStateScript(state, sessionID) {
  try {
    const child = spawn("sh", [STATE_SCRIPT, state, AGENT_NAME], {
      stdio: ["pipe", "ignore", "ignore"],
    })
    child.on("error", () => {})
    child.stdin.on("error", () => {})
    // 훅 스크립트는 stdin 으로 JSON 을 읽는다. Claude Code 훅과 같은 모양으로 준다.
    child.stdin.end(JSON.stringify({ session_id: sessionID ?? "" }))
  } catch {
    // 상태 표시는 부가 기능이다. 실패해도 세션에 영향을 주면 안 된다.
  }
}

function sessionIDFrom(properties) {
  const sessionID = properties?.sessionID
  return typeof sessionID === "string" && sessionID ? sessionID : undefined
}

export default {
  id: "tmux.agent-state",
  server: async () => {
    if (!process.env.TMUX || !process.env.TMUX_PANE) {
      return {}
    }

    // 서브에이전트 세션의 이벤트가 pane 의 루트 세션 상태를 덮어쓰면 안 된다.
    const childSessionIDs = new Set()
    let reportedState
    let reportedSessionID

    const report = (state, sessionID) => {
      if (state === reportedState && (!sessionID || sessionID === reportedSessionID)) {
        return
      }
      reportedState = state
      if (sessionID) reportedSessionID = sessionID
      runStateScript(state, sessionID ?? reportedSessionID)
    }

    // 세션이 열리기 전에도 pane 이 opencode 것임을 표시한다.
    report("idle")

    return {
      "chat.message": async ({ sessionID }) => {
        if (sessionID && childSessionIDs.has(sessionID)) return
        report("working", sessionID)
      },
      event: async ({ event }) => {
        const properties = event?.properties ?? {}
        const sessionID = sessionIDFrom(properties)

        const info = properties.info
        if (info?.id && info.parentID) {
          childSessionIDs.add(info.id)
        }
        // 서브에이전트가 권한을 물으면 사람이 답해야 하므로 그것만 반영한다.
        if (sessionID && childSessionIDs.has(sessionID)) {
          const childState = STATE_BY_EVENT_TYPE.get(event.type)
          if (childState === "waiting") report("waiting", reportedSessionID)
          return
        }

        if (event.type === "session.status") {
          const state = STATE_BY_SESSION_STATUS.get(properties.status?.type)
          if (state) report(state, sessionID)
          return
        }

        const state = STATE_BY_EVENT_TYPE.get(event.type)
        if (state) report(state, sessionID)
      },
    }
  },
}
