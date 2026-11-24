#!/usr/bin/env bash
# agent-report blocked 시험
source "$(dirname "$0")/lib.sh"
new_sandbox
export COWORK_AGENT_NAME=impl-siren
"$BIN/agent-report" blocked "결정 대기:\n옵션 A/B"; check "성공 종료" 0 $?
last="$(tail -1 "$COWORK_STATE_DIR/events.log")"
check "BLOCKED 사건 한 줄" 1 "$(grep -cE '^[0-9-]+ [0-9:]+ BLOCKED impl-siren 자진보고: ' <<< "$last")"
check "사유 포함" 1 "$(grep -c '결정 대기' <<< "$last")"
check "사건은 한 줄" 1 "$(wc -l < "$COWORK_STATE_DIR/events.log")"
"$BIN/agent-report" blocked >/dev/null 2>&1; check "사유 없으면 실패" 2 $?
"$BIN/agent-report" nope x >/dev/null 2>&1; check "모르는 하위명령 실패" 2 $?
unset COWORK_AGENT_NAME HERDR_PANE_ID HERDR_ENV
"$BIN/agent-report" blocked x >/dev/null 2>&1; check "이름 모르면 실패" 3 $?
"$BIN/agent-report" blocked x --name impl-z; check "--name 지정" 0 $?
check "--name 반영" 1 "$(tail -1 "$COWORK_STATE_DIR/events.log" | grep -c 'BLOCKED impl-z')"
# 합친 흐름에 바로 실린다
timeout 2 "$BIN/agent-events" pm --merged --next >/dev/null
"$BIN/agent-report" blocked "권한 거부" --name impl-w >/dev/null
out="$(timeout 5 "$BIN/agent-events" pm --merged --next 2>&1)"
check "agent-events 로 즉시 나옴" 1 "$(grep -c 'BLOCKED impl-w' <<< "$out")"
finish
