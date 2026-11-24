#!/usr/bin/env bash
# agent-bus-watch: 할당 뒤 일정 시간 한줄보고·사건이 없으면 STALL
source "$(dirname "$0")/lib.sh"
new_sandbox
mkdir -p "$SB/fakebin" "$SB/lead"
cat > "$SB/fakebin/herdr" <<'F'
#!/usr/bin/env bash
[ "$1 $2" = "agent list" ] && echo '{"result":{"agents":[{"name":"impl-q","pane_id":"p1","agent_status":"idle"},{"name":"lead","pane_id":"p2","agent_status":"idle"}]}}'
[ "$1 $2" = "agent read" ] && echo ""
exit 0
F
chmod +x "$SB/fakebin/herdr"; export PATH="$SB/fakebin:$PATH"
now="$(date +%s)"
rep="$SB/lead/20261124-진행-한줄보고.md"; : > "$rep"
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' id1 "$now" pm impl-q "$SB/o.md" "grep:$rep:ZZZZ" "$((now+3600))" open > "$COWORK_STATE_DIR/ledger.tsv"
export COWORK_STALL_SEC=4
"$BIN/agent-bus-watch" --lead lead="$SB/lead" --interval 1 & wp=$!
sleep 7
check "조용하면 STALL" 1 "$(grep -c 'STALL\[pm\].*impl-q' "$COWORK_STATE_DIR/events.log")"
# 신호가 오면 시계가 다시 시작한다
n1="$(grep -c 'STALL\[pm\].*impl-q' "$COWORK_STATE_DIR/events.log")"
sleep 3; echo "- 10:00 impl-q: 진행" >> "$rep"; sleep 2
echo "11-24 x BLOCKED impl-q 자진보고: y" >> "$COWORK_STATE_DIR/events.log"
sleep 2
n2="$(grep -c 'STALL\[pm\].*impl-q' "$COWORK_STATE_DIR/events.log")"
check "신호 직후엔 STALL 안 늘어남" "$n1" "$n2"
kill "$wp" 2>/dev/null; wait "$wp" 2>/dev/null

# 이름이 비슷한 다른 에이전트의 줄은 신호가 아니다(impl-qa 는 impl-q 가 아님)
new_sandbox; mkdir -p "$SB/lead"; rep="$SB/lead/20261124-진행-한줄보고.md"; : > "$rep"
now="$(date +%s)"
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' id2 "$now" pm impl-q "$SB/o.md" "grep:$rep:ZZZZ" "$((now+3600))" open > "$COWORK_STATE_DIR/ledger.tsv"
export COWORK_STALL_SEC=6
"$BIN/agent-bus-watch" --lead lead="$SB/lead" --interval 1 & wp=$!
sleep 3; echo "- 10:30 impl-qa: 진행" >> "$rep"; sleep 5
check "접두 이름은 신호 아님" 1 "$(grep -c 'STALL\[pm\].*impl-q ' "$COWORK_STATE_DIR/events.log")"
kill "$wp" 2>/dev/null; wait "$wp" 2>/dev/null
finish
