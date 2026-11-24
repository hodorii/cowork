// opencode V2 TUI 플러그인: 팬 단위 opencode 작업 상태를 tmux pane 옵션에 기록한다.
//
// 서버 플러그인이 아니라 TUI 플러그인인 이유:
//   opencode 2.x 는 사용자당 백그라운드 서비스를 하나 띄우고 여러 팬의 TUI 가
//   거기에 붙는다. 서버 프로세스의 TMUX_PANE 은 최초 기동 팬 하나로 고정되므로
//   서버 플러그인은 지금 어느 팬의 상태인지 알 수 없다. TUI 프로세스는 팬마다
//   하나이고 TMUX_PANE 도 자기 것이므로, 이 TUI 가 선택한 세션(라우트)을 그 팬의
//   세션으로 삼아 상태를 보고한다.
//
// 상태 규칙은 herdr 의 opencode TUI 통합(v13)과 같다.
//   권한·폼 대기 = waiting, 실행 중 = working, 그 외 = idle
// 실제 pane 옵션 기록은 hooks/tmux-agent-state.sh 가 한다 (claude·agy 와 같은 경로).

import { spawn } from "node:child_process"
import { existsSync } from "node:fs"
import { fileURLToPath } from "node:url"

const AGENT_NAME = "opencode"
const ROUTE_POLL_INTERVAL_MS = 250

// 이 파일 위치를 기준으로 저장소 안의 훅을 찾는다. 심볼릭 링크로 설치해도 Node 가
// 실경로로 해석하므로 그대로 동작한다. 다른 곳에 두었으면 환경변수로 덮는다.
function stateScript() {
  const candidates = [
    process.env.COWORK_STATE_SCRIPT,
    fileURLToPath(new URL("../../hooks/tmux-agent-state.sh", import.meta.url)),
    process.env.HOME ? `${process.env.HOME}/.agents/cowork/hooks/tmux-agent-state.sh` : undefined,
  ]
  return candidates.find((path) => path && existsSync(path))
}

export default {
  id: "tmux.opencode.agent-state",
  setup(api) {
    // tmux 밖이면 팬이 없다. 아무 일도 하지 않는다.
    if (!process.env.TMUX || !process.env.TMUX_PANE) return

    const script = stateScript()
    if (!script) return

    let disposed = false
    let selected
    let state = "idle"
    let blockers = new Map()
    let reported
    let reportedSessionID
    const sessions = new Map()
    // 이벤트가 캐시 갱신보다 먼저 올 수 있다. 캐시가 따라잡을 때까지 각 변화를
    // 보관해 늦은 하이드레이션이 응답·질문을 되돌리지 않게 한다.
    const blockerChanges = new Map()

    function report(nextState, sessionID) {
      if (disposed || nextState === reported) return
      reported = nextState
      if (sessionID) reportedSessionID = sessionID
      try {
        const child = spawn("sh", [script, nextState, AGENT_NAME], {
          stdio: ["pipe", "ignore", "ignore"],
        })
        child.on("error", () => {})
        child.stdin.on("error", () => {})
        // 훅은 stdin 으로 JSON 을 읽는다. claude 훅과 같은 모양으로 준다.
        child.stdin.end(JSON.stringify({ session_id: sessionID ?? reportedSessionID ?? "" }))
      } catch {
        // 상태 표시는 부가 기능이다. 실패해도 세션에 영향을 주면 안 된다.
      }
    }

    function root(id) {
      const seen = new Set()
      while (typeof id === "string" && !seen.has(id)) {
        seen.add(id)
        const session = api.data.session.get(id) ?? sessions.get(id)
        if (!session) return
        if (!session.parentID) return id
        id = session.parentID
      }
    }

    function current() {
      const route = api.ui.router.current()
      return route?.type === "session" ? root(route.sessionID) : undefined
    }

    function changeBlocker(id, kind, requestID, present) {
      if (typeof requestID !== "string") return
      const key = `${kind}:${requestID}`
      blockerChanges.set(key, { id, kind, present })
      if (present) blockers.set(key, id)
      else blockers.delete(key)
    }

    // 이 팬의 세션 가족(루트 + 자식)에 걸린 권한·폼 요청을 모은다.
    function reconcileBlockers() {
      const next = new Map()
      const hydrated = new Set()
      let family = []
      try {
        family = selected ? api.data.session.family(selected) : []
      } catch {
        // 아직 캐시에 없는 세션이면 다음 이벤트·폴링에서 다시 시도한다.
      }
      const members = new Set([selected, ...family, ...blockers.values()])
      for (const member of members) {
        if (!member || root(member) !== selected) continue
        for (const kind of ["permission", "form"]) {
          let items
          try {
            items = api.data.session[kind].list(member)
          } catch {
            continue
          }
          if (items === undefined) {
            for (const [key, owner] of blockers) {
              if (owner === member && key.startsWith(`${kind}:`)) next.set(key, owner)
            }
            continue
          }
          hydrated.add(`${kind}:${member}`)
          for (const item of items) next.set(`${kind}:${item.id}`, member)
        }
      }
      for (const [key, change] of blockerChanges) {
        if (hydrated.has(`${change.kind}:${change.id}`) && next.has(key) === change.present) {
          blockerChanges.delete(key)
        } else if (change.present) {
          next.set(key, change.id)
        } else {
          next.delete(key)
        }
      }
      const changed = (blockers.size > 0) !== (next.size > 0)
      blockers = next
      return changed
    }

    function publish() {
      report(blockers.size ? "waiting" : state, selected)
    }

    // 상태 계산은 부가 기능이다. 여기서 난 예외가 TUI 이벤트 루프나 폴링을
    // 죽이면 안 되므로 경계에서 삼킨다.
    function syncSelection() {
      try {
        updateSelection()
      } catch {
        // 다음 이벤트·폴링에서 다시 시도한다.
      }
    }

    function updateSelection() {
      if (disposed) return
      const id = current()
      if (id !== selected) {
        selected = id
        blockers.clear()
        blockerChanges.clear()
        if (id) state = api.data.session.status(id) === "running" ? "working" : "idle"
      }
      if (!id) {
        // 홈 화면이어도 팬에는 opencode 가 살아 있다. 유휴로 표시한다.
        state = "idle"
        publish()
        return
      }
      reconcileBlockers()
      publish()
    }

    function receive({ details: event }) {
      if (disposed) return
      const data = event?.data
      if (data == null) return

      if (event.type === "session.created") {
        sessions.set(data.sessionID, { id: data.sessionID, parentID: data.parentID })
      }
      if (event.type === "session.deleted") {
        sessions.delete(data.sessionID)
        for (const [key, owner] of blockers) if (owner === data.sessionID) blockers.delete(key)
        for (const [key, change] of blockerChanges) {
          if (change.id === data.sessionID) blockerChanges.delete(key)
        }
        syncSelection()
        return
      }

      syncSelection()
      const id = event.type === "form.created" ? data.form?.sessionID : data.sessionID
      if (!selected || root(id) !== selected) return

      switch (event.type) {
        case "permission.asked":
          changeBlocker(id, "permission", data.id, true)
          break
        case "permission.replied":
          changeBlocker(id, "permission", data.requestID, false)
          break
        case "form.created":
          changeBlocker(id, "form", data.form?.id, true)
          break
        case "form.replied":
        case "form.cancelled":
          changeBlocker(id, "form", data.id, false)
          break
        case "session.execution.started":
          if (id !== selected) return
          state = "working"
          break
        case "session.execution.succeeded":
        case "session.execution.interrupted":
        case "session.execution.failed":
          if (id !== selected) return
          state = "idle"
          break
        default:
          return
      }
      publish()
    }

    // 세션이 바뀌면 바로 상태를 다시 계산하고, 탭 전환처럼 이벤트 없는 변화도
    // 폴링으로 따라간다. 시작 시에는 session 액션으로 팬에 opencode 가 떴음만
    // 표시한다 — 아직 아무 일도 안 했는데 done(미확인 완료)으로 보이면 안 된다.
    report("session")
    reported = "idle"
    syncSelection()
    const unsubscribe = api.data.listen(receive)
    const poll = setInterval(syncSelection, ROUTE_POLL_INTERVAL_MS)

    return () => {
      disposed = true
      clearInterval(poll)
      unsubscribe()
      sessions.clear()
      blockers.clear()
      blockerChanges.clear()
    }
  },
}
