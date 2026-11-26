#!/usr/bin/env bash
# agent-bus-watch: 등록된 진행 파일이 기대 간격 넘게 안 변하면 STALL[owner] longrun
source "$(dirname "$0")/lib.sh"
new_sandbox
mkdir -p "$SB/fakebin" "$SB/lead"
cat > "$SB/fakebin/herdr" <<'F'
#!/usr/bin/env bash
[ "$1 $2" = "agent list" ] && echo '{"result":{"agents":[{"name":"impl-q","pane_id":"p1","agent_status":"idle"}]}}'
exit 0
F
chmod +x "$SB/fakebin/herdr"; export PATH="$SB/fakebin:$PATH"
TSV="$COWORK_STATE_DIR/longrun.tsv"; EV="$COWORK_STATE_DIR/events.log"
now="$(date +%s)"
prog="$SB/progress.log"; echo start > "$prog"; touch -d '@'"$((now - 100))" "$prog"
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "impl-q/mig" "$((now - 100))" impl-q mig "$prog" 3 active > "$TSV"
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "impl-q/old" "$((now - 100))" impl-q old "$SB/none.log" 3 done >> "$TSV"
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "impl-q/fresh" "$now" impl-q fresh "$SB/nofile.log" 3600 active >> "$TSV"
"$BIN/agent-bus-watch" --lead lead="$SB/lead" --interval 1 & wp=$!
sleep 3
check "무변화면 STALL 한 번" 1 "$(grep -c 'STALL\[impl-q\] longrun mig ' "$EV")"
check "형식" 1 "$(grep -cE 'STALL\[impl-q\] longrun mig [0-9]+분째 진행 파일 무변화: '"$prog" "$EV")"
sleep 3
check "다시 안 냄" 1 "$(grep -c 'longrun mig ' "$EV")"
check "done 행은 안 냄" 0 "$(grep -c 'longrun old' "$EV")"
check "간격 안 지난 행은 안 냄" 0 "$(grep -c 'longrun fresh' "$EV")"
# 갱신되면 초기화되어 다시 멈출 때 또 낸다
echo more >> "$prog"; sleep 6
check "갱신 뒤 다시 멈추면 또 냄" 2 "$(grep -c 'longrun mig ' "$EV")"
# 감시 재시작 뒤에도 등록은 남아 계속 감시된다
kill "$wp" 2>/dev/null; wait "$wp" 2>/dev/null
: > "$EV"; echo again >> "$prog"
"$BIN/agent-bus-watch" --lead lead="$SB/lead" --interval 1 & wp=$!
sleep 6
check "재시작 뒤에도 감시" 1 "$(grep -c 'longrun mig ' "$EV")"
# 해제되면 더 안 낸다
: > "$EV"; "$BIN/agent-report" longrun-done mig --name impl-q >/dev/null; echo x >> "$prog"; sleep 6
check "해제 뒤 STALL 없음" 0 "$(grep -c 'longrun mig ' "$EV")"
# agent-events 가 그대로 내보낸다
timeout 2 "$BIN/agent-events" pm --merged --next >/dev/null
echo "11-26 10:00:00 STALL[pm] longrun zz 5분째 진행 파일 무변화: /x" >> "$EV"
out="$(timeout 5 "$BIN/agent-events" pm --merged --next 2>&1)"
check "agent-events 로 나옴" 1 "$(grep -c 'longrun zz' <<< "$out")"
kill "$wp" 2>/dev/null; wait "$wp" 2>/dev/null
finish
