#!/usr/bin/env bash
# agent-bus-watch 오경보 1단계: fix: 고정 문자열 판정(T1), 원장 동시 변경 보존(T10)
source "$(dirname "$0")/lib.sh"
new_sandbox
mkdir -p "$SB/fakebin" "$SB/lead"
cat > "$SB/fakebin/herdr" <<'F'
#!/usr/bin/env bash
case "$1 $2" in
  "agent list") echo '{"result":{"agents":[{"name":"impl-q","pane_id":"p1","agent_status":"idle"},{"name":"lead","pane_id":"p2","agent_status":"idle"}]}}' ;;
  "agent get") echo '{"result":{"agent":{"agent_status":"working","state_change_seq":1}}}' ;;
  "agent read") [ -x "$COWORK_STATE_DIR/on-read.sh" ] && "$COWORK_STATE_DIR/on-read.sh" ;;
esac
exit 0
F
chmod +x "$SB/fakebin/herdr"; export PATH="$SB/fakebin:$PATH"
LOCKFILE_NOTE=ledger.lock
EV="$COWORK_STATE_DIR/events.log"; LEDGER="$COWORK_STATE_DIR/ledger.tsv"
row() { printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$@"; }
state_of() { awk -F'\t' -v i="$1" '$1==i{print $8}' "$LEDGER"; }

# T1: 문구 속 괄호는 fix: 로는 맞고 grep: 로는 안 맞는다
now="$(date +%s)"
rep="$SB/lead/20261130-진행-한줄보고.md"; : > "$rep"
phrase='백업 메일 재임시저장(수정판) 끝'
row f1 "$now" pm impl-q "$SB/o.md" "fix:$rep:$phrase" "$((now+3600))" open > "$LEDGER"
row f2 "$now" pm impl-q "$SB/o.md" "grep:$rep:$phrase" "$((now+3600))" open >> "$LEDGER"
row f3 "$now" pm impl-q "$SB/o.md" "fix:$rep:다른 문구 끝(수정판)" "$((now+3600))" open >> "$LEDGER"
row f4 "$now" pm impl-q "$SB/o.md" "fix:$rep:끝(a)" "$((now+3600))" open >> "$LEDGER"
row f5 "$now" pm impl-q "$SB/o.md" "fix:$rep:공통문구 완료 보고" "$((now+3600))" open >> "$LEDGER"
row f6 "$now" pm impl-q "$SB/o.md" "fix:$rep:복창 문구 끝났음" "$((now+3600))" open >> "$LEDGER"
row f7 "$now" pm impl-r "$SB/o.md" "fix:$rep:날짜 접두 문구 끝남" "$((now+3600))" open >> "$LEDGER"
res="$SB/lead/result-notes.md"; : > "$res"
row g1 "$now" pm impl-q "$SB/o.md" "fix:$res:결과 파일 문구 완료" "$((now+3600))" open >> "$LEDGER"
row g2 "$now" pm w9:p60 "$SB/o.md" "fix:$rep:팬 ID 대상 문구 완료" "$((now+3600))" open >> "$LEDGER"
row g3 "$now" pm impl-q "$SB/o.md" "fix:$SB/lead/big-진행-한줄보고.md:큰 파일 문구 끝남" "$((now+3600))" open >> "$LEDGER"
{ echo "- 10:00 impl-q: 큰 파일 문구 끝남"; seq 1 60000; } > "$SB/lead/big-진행-한줄보고.md"
row h1 "$now" pm impl-q "$SB/o.md" "fix:$rep:impl-q 끝" "$((now+3600))" open >> "$LEDGER"
row f8 "$((now+60))" pm impl-q "$SB/o.md" "fix:$rep:$phrase" "$((now+3600))" open >> "$LEDGER"
"$BIN/agent-bus-watch" --lead lead="$SB/lead" --interval 1 & wp=$!
sleep 2
{ echo "- 10:00 impl-q: $phrase"; echo "- 10:01 impl-z: 공통문구 완료 보고"; echo "- 10:02 impl-q: 끝(a)"; echo "- 10:03 lead: impl-q 에게 '복창 문구 끝났음' 이라 쓰라고 지시함"; echo "- 11-30 10:04 impl-r: 날짜 접두 문구 끝남"; } >> "$rep"
echo "결과 파일 문구 완료" >> "$res"; echo "- 10:05 x: 팬 ID 대상 문구 완료" >> "$rep"
echo "- 10:06 impl-q 끝" >> "$rep"
sleep 4
check "T1 결과 파일은 대상 이름 없이 문구+mtime 으로 인정" done "$(state_of g1)"
check "T1 팬 ID 대상은 이름 조건 면제" done "$(state_of g2)"
check "T1 큰 보고함에서도 인정(SIGPIPE 없음)" done "$(state_of g3)"
check "T1 fix: 문구 DONE" done "$(state_of f1)"
check "T1 DONE 사건 1회" 1 "$(grep -c 'DONE\[pm\] f1 ' "$EV")"
check "T1 같은 문구 grep: 는 정규식 그룹이라 안 맞음(기존 동작 유지)" open "$(state_of f2)"
check "T1 다른 문구는 안 맞음" open "$(state_of f3)"
check "T1 6자 미만 문구는 인정 안 함" open "$(state_of f4)"
check "T1 대상 이름 없는 줄은 인정 안 함" open "$(state_of f5)"
check "T1 대상 이름은 줄 어디든 인정" done "$(state_of f6)"
check "T1 날짜 접두가 붙은 줄도 인정" done "$(state_of f7)"
check "T1 지시(ts) 뒤에 바뀌지 않은 파일은 인정 안 함" open "$(state_of f8)"
check "T1 이름 밖 문구가 6자 미만이면 인정 안 함" open "$(state_of h1)"
check "T1 STALL·NOART 0" 0 "$(grep -cE 'STALL\[pm\] f1|NOART\[pm\] f1' "$EV")"
echo "- 10:03 impl-q: 공통문구 완료 보고" >> "$rep"; sleep 3
check "대상 이름이 있는 줄이면 인정" done "$(state_of f5)"
kill "$wp" 2>/dev/null; wait "$wp" 2>/dev/null

# T10: 감시가 원장을 다시 쓰는 동안 dispatch 덧붙임 200회와 손 편집 1건이 보존된다
new_sandbox; mkdir -p "$SB/lead" "$SB/out"
EV="$COWORK_STATE_DIR/events.log"; LEDGER="$COWORK_STATE_DIR/ledger.tsv"
export HERDR_ENV=1 COWORK_NOART_SEC=1
now="$(date +%s)"; old=$((now - 10))
: > "$LEDGER"
for i in 1 2 3 4 5 6 7 8; do row "d$i" "$old" pm impl-q "$SB/o.md" "$SB/out/a$i.md" "$((now+3600))" open >> "$LEDGER"; done
row hand "$old" pm impl-q "$SB/o.md" "$SB/out/never.md" "$((now+3600))" open >> "$LEDGER"
row noart "$old" pm impl-q "$SB/o.md" "$SB/out/never2.md" "$((now+3600))" open >> "$LEDGER"
# 감시가 대상 화면을 읽는 동안(원장을 읽은 뒤, 다시 쓰기 전) 사람이 hand 행을 손으로 고친다
cat > "$COWORK_STATE_DIR/on-read.sh" <<S
#!/usr/bin/env bash
flock "$COWORK_STATE_DIR/ledger.lock" sed -i 's/^\(hand\t.*\)\topen\$/\1\tclosed/' "$LEDGER"
S
chmod +x "$COWORK_STATE_DIR/on-read.sh"
order="$SB/order.md"; echo 지시 > "$order"
"$BIN/agent-bus-watch" --lead lead="$SB/lead" --interval 1 & wp=$!
( for i in 1 2 3 4 5 6 7 8; do sleep 1; touch "$SB/out/a$i.md"; done ) &
for w in $(seq 1 20); do
  ( for j in $(seq 1 10); do "$BIN/agent-dispatch" impl-q "$order" "$SB/out/r-$w-$j.md" 30 요지 >/dev/null 2>&1; done ) &
done
wait $! 2>/dev/null; sleep 1
for _ in $(seq 1 60); do pgrep -f "agent-dispatch impl-q $order" >/dev/null || break; sleep 1; done
sleep 4
kill "$wp" 2>/dev/null; wait "$wp" 2>/dev/null
check "T10 덧붙임 행 손실 0" 200 "$(grep -c "r-[0-9]*-[0-9]*\.md" "$LEDGER")"
check "T10 할당 ID 중복 없음" 0 "$(cut -f1 "$LEDGER" | sort | uniq -d | wc -l)"
check "T10 손 편집 보존" closed "$(state_of hand)"
check "T10 감시가 쓴 변경도 반영(DONE)" 8 "$(awk -F'\t' '$8=="done"' "$LEDGER" | wc -l)"
check "T10 모든 행이 8열" 0 "$(awk -F'\t' 'NF!=8' "$LEDGER" | wc -l)"

# 잠금이 걸려 있는 동안 감시는 원장을 다시 쓰지 않는다(풀리면 쓴다)
new_sandbox; mkdir -p "$SB/lead" "$SB/out"
EV="$COWORK_STATE_DIR/events.log"; LEDGER="$COWORK_STATE_DIR/ledger.tsv"
now="$(date +%s)"; row lk1 "$((now - 10))" pm impl-q "$SB/o.md" "$SB/out/lk.md" "$((now+3600))" open > "$LEDGER"
flock "$COWORK_STATE_DIR/ledger.lock" sleep 5 & holder=$!
sleep 0.5
"$BIN/agent-bus-watch" --lead lead="$SB/lead" --interval 1 & wp=$!
touch "$SB/out/lk.md"; sleep 3
check "잠금 중에는 원장이 안 바뀜" open "$(state_of lk1)"
check "잠금 중에는 사건도 안 냄" 0 "$(grep -c 'DONE\[pm\] lk1 ' "$EV")"
wait "$holder" 2>/dev/null; sleep 4
check "잠금이 풀리면 반영" done "$(state_of lk1)"
check "사건은 반영 뒤 한 번만" 1 "$(grep -c 'DONE\[pm\] lk1 ' "$EV")"
kill "$wp" 2>/dev/null; wait "$wp" 2>/dev/null

# C2: 예약만 되고 접수가 확인되지 않은 행
new_sandbox; mkdir -p "$SB/lead" "$SB/fakebin"
cat > "$SB/fakebin/herdr" <<'F'
#!/usr/bin/env bash
if [ "$1 $2" = "agent list" ]; then
  st=idle; [ -e "$COWORK_STATE_DIR/go-working" ] && st=working
  echo '{"result":{"agents":[{"name":"impl-q","pane_id":"p1","agent_status":"'$st'"},{"name":"impl-w","pane_id":"p3","agent_status":"working"}]}}'
fi
exit 0
F
chmod +x "$SB/fakebin/herdr"; export PATH="$SB/fakebin:$PATH"
EV="$COWORK_STATE_DIR/events.log"; LEDGER="$COWORK_STATE_DIR/ledger.tsv"
now="$(date +%s)"
row u1 "$now" pm impl-q "$SB/o.md" "$SB/out/u1.md" "$((now+3600))" unaccepted > "$LEDGER"
row u2 "$((now-700))" pm impl-w "$SB/o.md" "$SB/out/u2.md" "$((now+3600))" unaccepted >> "$LEDGER"
row u3 "$now" pm impl-w "$SB/o.md" "$SB/out/u3.md" "$((now+3600))" unaccepted >> "$LEDGER"
row u4 "$((now-700))" pm impl-q "$SB/o.md" "$SB/out/u4.md" "$((now+3600))" unaccepted >> "$LEDGER"
"$BIN/agent-bus-watch" --lead lead="$SB/lead" --interval 1 & wp=$!
sleep 3
check "C2 상태 전이를 못 봤으면 open 으로 안 올림" unaccepted "$(state_of u1)"
check "C2 10분 넘은 예약은 대상이 working 이어도 open 으로 안 올림" unaccepted "$(state_of u2)"
check "C2 10분 넘은 예약은 UNACCEPTED 경보" 1 "$(grep -c 'UNACCEPTED\[pm\] u2 ' "$EV")"
touch "$COWORK_STATE_DIR/go-working"; sleep 3
check "C2 지시 뒤 working 전이를 보면 open" open "$(state_of u1)"
check "C2 계속 working 이던 대상은 전이를 못 봤으니 open 으로 안 올림" unaccepted "$(state_of u3)"
check "C2 전이를 봐도 10분 넘은 예약은 open 으로 안 올림" unaccepted "$(state_of u4)"
kill "$wp" 2>/dev/null; wait "$wp" 2>/dev/null

# 3차 검토: 반영 못 한 변경의 사건은 내지 않는다(DONE 이 두 번 나던 재현)
new_sandbox; mkdir -p "$SB/lead" "$SB/out"
EV="$COWORK_STATE_DIR/events.log"; LEDGER="$COWORK_STATE_DIR/ledger.tsv"
now="$(date +%s)"; row x1 "$((now - 5))" pm impl-q "$SB/o.md" "$SB/out/x1.md" "$((now+3600))" unaccepted > "$LEDGER"
touch "$SB/out/x1.md"
flock "$COWORK_STATE_DIR/ledger.lock" bash -c "sleep 1; sed -i 's/unaccepted\$/open/' '$LEDGER'; sleep 3" & holder=$!
sleep 0.3
inode0="$(stat -c %i "$LEDGER")"
"$BIN/agent-bus-watch" --lead lead="$SB/lead" --interval 1 & wp=$!
sleep 8
check "원장은 임시 파일 교체(mv)로 다시 쓴다(잠금 파일은 별도라 유지)" 1 "$([ "$(stat -c %i "$LEDGER")" != "$inode0" ] && echo 1 || echo 0)"
check "반영 못 한 변경의 DONE 은 내지 않아 DONE 은 한 번" 1 "$(grep -c 'DONE\[pm\] x1 ' "$EV")"
check "결국 done" done "$(state_of x1)"
kill "$wp" 2>/dev/null; wait "$wp" 2>/dev/null; wait "$holder" 2>/dev/null

# 재기록은 같은 폴더의 임시 파일을 mv 로 바꿔 넣는다
new_sandbox; mkdir -p "$SB/lead" "$SB/out"
EV="$COWORK_STATE_DIR/events.log"; LEDGER="$COWORK_STATE_DIR/ledger.tsv"
now="$(date +%s)"; row z1 "$((now - 5))" pm impl-q "$SB/o.md" "$SB/out/z1.md" "$((now+3600))" open > "$LEDGER"; touch "$SB/out/z1.md"
inode0="$(stat -c %i "$LEDGER")"
"$BIN/agent-bus-watch" --lead lead="$SB/lead" --interval 1 & wp=$!
sleep 3
check "원장 재기록은 mv 교체" 1 "$([ "$(stat -c %i "$LEDGER")" != "$inode0" ] && echo 1 || echo 0)"
check "mv 교체 뒤에도 반영됨" done "$(state_of z1)"
kill "$wp" 2>/dev/null; wait "$wp" 2>/dev/null

# 재기록이 실패하면(awk 실패) 원장을 덮어쓰지 않고 사건도 안 낸다
new_sandbox; mkdir -p "$SB/lead" "$SB/out" "$SB/awkfail"
EV="$COWORK_STATE_DIR/events.log"; LEDGER="$COWORK_STATE_DIR/ledger.tsv"
printf '#!/bin/sh\ncase "$*" in *NR==FNR*) echo 깨진줄; exit 1 ;; esac\nexec /usr/bin/awk "$@"\n' > "$SB/awkfail/awk"; chmod +x "$SB/awkfail/awk"
now="$(date +%s)"; row y1 "$((now - 5))" pm impl-q "$SB/o.md" "$SB/out/y1.md" "$((now+3600))" open > "$LEDGER"; touch "$SB/out/y1.md"
sum0="$(md5sum < "$LEDGER" | cut -d' ' -f1)"
PATH="$SB/awkfail:$PATH" "$BIN/agent-bus-watch" --lead lead="$SB/lead" --interval 1 & wp=$!
sleep 4
check "awk 실패 때 원장이 그대로" "$sum0" "$(md5sum < "$LEDGER" | cut -d' ' -f1)"
check "awk 실패 때 DONE 사건 없음" 0 "$(grep -c 'DONE\[pm\] y1 ' "$EV")"
kill "$wp" 2>/dev/null; wait "$wp" 2>/dev/null

# 백슬래시가 든 문구, 이웃 이름 경계
unset COWORK_NOART_SEC
new_sandbox; mkdir -p "$SB/lead" "$SB/fakebin"
cat > "$SB/fakebin/herdr" <<'F'
#!/usr/bin/env bash
[ "$1 $2" = "agent list" ] && echo '{"result":{"agents":[{"name":"impl-q","pane_id":"p1","agent_status":"idle"}]}}'
exit 0
F
chmod +x "$SB/fakebin/herdr"; export PATH="$SB/fakebin:$PATH"
EV="$COWORK_STATE_DIR/events.log"; LEDGER="$COWORK_STATE_DIR/ledger.tsv"
rep="$SB/lead/20261130-진행-한줄보고.md"; : > "$rep"; now="$(date +%s)"
row b1 "$now" pm impl-q "$SB/o.md" "fix:$rep:C:\\temp\\new 경로 끝남" "$((now+3600))" open > "$LEDGER"
row b2 "$now" pm impl-q "$SB/o.md" "fix:$rep:이웃 이름 문구 끝남" "$((now+3600))" open >> "$LEDGER"
row b3 "$now" pm impl-q "$SB/o.md" "fix:$rep:앞 이웃 문구 끝남" "$((now+3600))" open >> "$LEDGER"
"$BIN/agent-bus-watch" --lead lead="$SB/lead" --interval 1 & wp=$!
sleep 2
{ echo '- 10:00 impl-q: C:\temp\new 경로 끝남'; echo "- 10:01 impl-qq: 이웃 이름 문구 끝남"; echo "- 10:02 ximpl-q: 앞 이웃 문구 끝남"; } >> "$rep"
sleep 3
check "백슬래시 문구는 그대로 일치" done "$(state_of b1)"
check "이웃 이름(impl-qq)의 줄은 인정 안 함" open "$(state_of b2)"
check "앞이 이어진 이름(ximpl-q)의 줄은 인정 안 함" open "$(state_of b3)"
echo "- 10:03 impl-q: 이웃 이름 문구 끝남" >> "$rep"; sleep 3
check "정확한 이름 줄이 오면 인정" done "$(state_of b2)"
kill "$wp" 2>/dev/null; wait "$wp" 2>/dev/null
finish
