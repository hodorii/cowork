# agent-name.sh — 호출한 에이전트의 이름 (SSoT). agent-report 와 agent-dispatch 가 source 한다.

# COWORK_AGENT_NAME, 없으면 herdr 팬(HERDR_PANE_ID)의 이름. 못 얻으면 빈 문자열
resolve_agent_name() {
  local found="${COWORK_AGENT_NAME:-}"
  if [ -z "$found" ] && [ -n "${HERDR_PANE_ID:-}" ]; then
    found="$(herdr agent get "$HERDR_PANE_ID" 2>/dev/null | jq -r '.result.agent.name // empty')"
  fi
  printf '%s' "$found"
}
