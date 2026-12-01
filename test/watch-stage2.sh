#!/usr/bin/env bash
# agent-bus-watch 2단계: [끝:ID] 완료 표식(T11), 같은 팬 A·B(T4), 취소(T3), 위임 유예 공유(STALL·NOART, 상한 60분)
source "$(dirname "$0")/lib.sh"
new_sandbox
mkdir -p "$SB/fakebin" "$SB/lead" "$SB/out"
cat > "$SB/fakebin/herdr" <<'F'
#!/usr/bin/env bash
[ "$1 $2" = "agent list" ] && echo '{"result":{"agents":[{"name":"impl-q","pane_id":"p1","agent_status":"idle"},{"name":"lead-x","pane_id":"p2","agent_status":"idle"},{"name":"impl-w","pane_id":"p3","agent_status":"working"}]}}'
exit 0
F
chmod +x "$SB/fakebin/herdr"; export PATH="$SB/fakebin:$PATH"
EV="$COWORK_STATE_DIR/events.log"; LEDGER="$COWORK_STATE_DIR/ledger.tsv"
row() { printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$@"; }
state_of() { awk -F'\t' -v i="$1" '$1==i{print $8}' "$LEDGER"; }
rep="$SB/lead/20261130-진행-한줄보고.md"; : > "$rep"
now="$(date +%s)"

# T11: 지시 전부터 파일에 있던 [끝:ID] 는 인정하지 않고, 지시 뒤에 생긴 줄만 인정한다
"$BIN/agent-bus-watch" --lead lead="$SB/lead" --interval 1 & wp=$!
sleep 2
echo "- 10:00 impl-q: 미리 적힌 [끝:tk1] 표식" >> "$rep"; sleep 2
row tk1 "$(date +%s)" pm impl-q "$SB/o.md" "$SB/out/none1.md" "$((now+3600))" open >> "$LEDGER"
row tk2 "$(date +%s)" pm impl-q "$SB/o.md" "$SB/out/none2.md" "$((now+3600))" open >> "$LEDGER"
row tk3 "$(date +%s)" pm impl-q "$SB/o.md" "$SB/out/none3.md" "$((now+3600))" open >> "$LEDGER"
sleep 3
check "T11 지시 전부터 있던 표식은 인정 안 함" open "$(state_of tk1)"
echo "- 10:05 impl-q: 수신 tk2 확인, 끝:tk2 곧 보고" >> "$rep"
echo "- 10:06 impl-q: 수신 [끝:tk1] 복창 확인" >> "$rep"
echo "- 10:06 impl-z: 작업 완료 [끝:tk1]" >> "$rep"
echo "- 10:06 작업 완료 [끝:tk1]" >> "$rep"
echo "- 10:07 impl-q: 작업 완료 [끝: tk3 ] 공백이 든 표식" >> "$rep"
sleep 3
check "T11 줄 중간의 표식(복창)은 완료 아님" open "$(state_of tk1)"
check "T11 대상 이름이 없거나 다른 팬 줄은 완료 아님" open "$(state_of tk1)"
echo "- 10:08 impl-q: 작업 완료 [끝:tk1]  " >> "$rep"
echo "- 10:08 작업 완료 [끝:tp1]" >> "$rep"
row tp1 "$(date +%s)" pm w9:p60 "$SB/o.md" "$SB/out/nonep.md" "$((now+3600))" open >> "$LEDGER"
sleep 2; echo "- 10:09 이름 없는 팬 줄 [끝:tp1]" >> "$rep"; sleep 3
check "T11 줄 끝 표식 + 대상 이름은 완료" done "$(state_of tk1)"
check "T11 DONE 사건" 1 "$(grep -c 'DONE\[pm\] tk1 ' "$EV")"
check "I2 표식만 인정한 사건은 완료 표식이라 쓰고 파일 없음을 붙인다" 1 "$(grep -c 'DONE\[pm\] tk1 .*완료 표식.*산출물 파일 없음' "$EV")"
check "T11 팬 ID 대상은 이름 조건 면제" done "$(state_of tp1)"
check "T11 수신 줄의 ID(표식 형식이 아님)는 완료가 아님" open "$(state_of tk2)"
check "T11 형식이 다른 표식은 완료가 아님" open "$(state_of tk3)"
# T4: 같은 팬에 A·B, [끝:B] 만 → B 만 DONE, A 는 자동으로 닫히지 않는다
row ta "$(date +%s)" pm impl-q "$SB/o.md" "$SB/out/a.md" "$((now+3600))" open >> "$LEDGER"
row tb "$(date +%s)" pm impl-q "$SB/o.md" "$SB/out/b.md" "$((now+3600))" open >> "$LEDGER"
sleep 2; echo "- 10:10 impl-q: B 끝 [끝:tb]" >> "$rep"; sleep 3
check "T4 B 는 DONE" done "$(state_of tb)"
check "T4 A 는 자동으로 닫히지 않음" open "$(state_of ta)"
# T3: 취소한 지시는 대상이 idle 이어도 NOART·OVERDUE·STALL 이 없다
row tc "$(date +%s)" pm impl-q "$SB/o.md" "$SB/out/c.md" "$((now-10))" cancelled >> "$LEDGER"
row td "$(date +%s)" pm impl-q "$SB/o.md" "$SB/out/d.md" "$((now-10))" replaced >> "$LEDGER"
sleep 4
check "T3 취소·대체된 행은 경보가 없다" 0 "$(grep -cE '(NOART|OVERDUE|STALL)\[pm\] (tc|td) ' "$EV")"
kill "$wp" 2>/dev/null; wait "$wp" 2>/dev/null

# 위임 유예: 대상이 낸 열린 하위 지시가 있으면 STALL·NOART 를 유예하고, 하위 지시가 60분을 넘기면 풀린다
for case_ in young old; do
  new_sandbox; mkdir -p "$SB/lead" "$SB/out"
  EV="$COWORK_STATE_DIR/events.log"; LEDGER="$COWORK_STATE_DIR/ledger.tsv"
  export COWORK_STALL_SEC=2 COWORK_NOART_SEC=4
  now="$(date +%s)"; sub_ts="$now"; [ "$case_" = old ] && sub_ts=$((now - 4000))
  row dl1 "$((now - 10))" pm lead-x "$SB/o.md" "$SB/out/dl1.md" "$((now+3600))" open > "$LEDGER"
  row dl2 "$sub_ts" lead-x impl-w "$SB/o.md" "$SB/out/dl2.md" "$((now+3600))" open >> "$LEDGER"
  "$BIN/agent-bus-watch" --lead lead="$SB/lead" --interval 1 & wp=$!
  sleep 9
  kill "$wp" 2>/dev/null; wait "$wp" 2>/dev/null
  if [ "$case_" = young ]; then
    check "위임 유예: 하위 지시가 열려 있으면 STALL 유예" 0 "$(grep -c 'STALL\[pm\] dl1 ' "$EV")"
    check "위임 유예: 하위 지시가 열려 있으면 NOART 유예" 0 "$(grep -c 'NOART\[pm\] dl1 ' "$EV")"
  else
    check "위임 유예 상한: 하위 지시가 60분을 넘기면 STALL" 1 "$(grep -c 'STALL\[pm\] dl1 ' "$EV")"
    check "위임 유예 상한: 하위 지시가 60분을 넘기면 NOART" 1 "$(grep -c 'NOART\[pm\] dl1 ' "$EV")"
  fi
done
unset COWORK_STALL_SEC COWORK_NOART_SEC

# C2: longrun STALL 은 그 작업자가 대상인 진행 중 지시의 owner 태그로, 그런 지시가 없으면 태그 없이 낸다
new_sandbox; mkdir -p "$SB/lead" "$SB/fakebin"
cat > "$SB/fakebin/herdr" <<'F'
#!/usr/bin/env bash
[ "$1 $2" = "agent list" ] && echo '{"result":{"agents":[{"name":"impl-q","pane_id":"p1","agent_status":"working"},{"name":"impl-m","pane_id":"p2","agent_status":"working"},{"name":"impl-n","pane_id":"p4","agent_status":"working"},{"name":"impl-p","pane_id":"p5","agent_status":"working"}]}}'
exit 0
F
chmod +x "$SB/fakebin/herdr"; export PATH="$SB/fakebin:$PATH"
EV="$COWORK_STATE_DIR/events.log"; LEDGER="$COWORK_STATE_DIR/ledger.tsv"; now="$(date +%s)"
prog="$SB/p.log"; echo x > "$prog"; touch -d '@'"$((now - 100))" "$prog"
row lr1 "$now" review-ncp-lead impl-q "$SB/o.md" "$SB/out/lr1.md" "$((now+3600))" open > "$LEDGER"
row lr2 "$((now - 5000))" pm impl-n "$SB/o.md" "$SB/out/lr2.md" "$((now+3600))" late >> "$LEDGER"
row lr3 "$((now - 300))" review-ncp-lead impl-n "$SB/o.md" "$SB/out/lr3.md" "$((now+3600))" open >> "$LEDGER"
row lr5 "$((now - 900))" pm impl-p "$SB/o.md" "$SB/out/lr5.md" "$((now+3600))" open >> "$LEDGER"
row lr6 "$((now - 200))" review-adv-lead impl-p "$SB/o.md" "$SB/out/lr6.md" "$((now+3600))" open >> "$LEDGER"
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "impl-p/migP" "$((now - 100))" impl-p migP "$prog" 3 active > "$COWORK_STATE_DIR/longrun3.tmp"
row lr4 "$((now - 100))" pm impl-n "$SB/o.md" "$SB/out/lr4.md" "$((now+3600))" late >> "$LEDGER"
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "impl-n/migN" "$((now - 100))" impl-n migN "$prog" 3 active > "$COWORK_STATE_DIR/longrun2.tmp"
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "impl-q/mig" "$((now - 100))" impl-q mig "$prog" 3 active > "$COWORK_STATE_DIR/longrun.tsv"
cat "$COWORK_STATE_DIR/longrun2.tmp" "$COWORK_STATE_DIR/longrun3.tmp" >> "$COWORK_STATE_DIR/longrun.tsv"
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "impl-m/mig" "$((now - 100))" impl-m mig "$prog" 3 active >> "$COWORK_STATE_DIR/longrun.tsv"
"$BIN/agent-bus-watch" --lead lead="$SB/lead" --interval 1 & wp=$!
sleep 4
kill "$wp" 2>/dev/null; wait "$wp" 2>/dev/null
check "longrun STALL 은 지시자(owner) 태그" 1 "$(grep -c 'STALL\[review-ncp-lead\] longrun mig ' "$EV")"
check "지시 행이 없는 작업자의 longrun STALL 은 태그 없음" 1 "$(grep -cE '^[0-9-]+ [0-9:]+ STALL longrun mig ' "$EV")"
check "여러 행이면 open 우선(pm 의 late 가 더 최신이어도) 최신 open 행의 owner" 1 "$(grep -c 'STALL\[review-ncp-lead\] longrun migN ' "$EV")"
check "같은 open 끼리는 가장 최신(ts) 행의 owner" 1 "$(grep -c 'STALL\[review-adv-lead\] longrun migP ' "$EV")"
check "late 행의 owner 는 쓰지 않음" 0 "$(grep -c 'STALL\[pm\] longrun migN ' "$EV")"
check "작업자 이름 태그는 쓰지 않음" 0 "$(grep -cE 'STALL\[impl-(q|m)\] longrun' "$EV")"
timeout 2 "$BIN/agent-events" review-ncp-lead --next >/dev/null; timeout 2 "$BIN/agent-events" pm --next >/dev/null
echo "11-30 10:00:00 STALL[review-ncp-lead] longrun zz 5분째" >> "$EV"; echo "11-30 10:00:01 STALL longrun yy 5분째" >> "$EV"
out="$(timeout 5 "$BIN/agent-events" pm --next)"
check "태그 없는 longrun STALL 은 모든 읽는 이에게 닿음" 1 "$(grep -c 'longrun yy' <<< "$out")"
check "남의 태그 longrun STALL 은 안 보임" 0 "$(grep -c 'longrun zz' <<< "$out")"
finish
