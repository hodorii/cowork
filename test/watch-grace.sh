#!/usr/bin/env bash
# agent-bus-watch 3단계: 확인 중 유예(T5·T9), working 무변화 상한(T6), GONE 즉시(T8), 확정 경보 1회와 재알림
source "$(dirname "$0")/lib.sh"
fake_herdr() { # $SB 준비 뒤 호출
  mkdir -p "$SB/fakebin"
  cat > "$SB/fakebin/herdr" <<'F'
#!/usr/bin/env bash
D="$COWORK_STATE_DIR"
case "$1 $2" in
  "agent list")
    printf '{"result":{"agents":['; first=1
    while IFS=: read -r n p st; do
      [ -n "$n" ] || continue; [ -e "$D/gone.$n" ] && continue
      [ -s "$D/status.$n" ] && st="$(cat "$D/status.$n")"
      [ "$first" = 1 ] || printf ','; first=0
      printf '{"name":"%s","pane_id":"%s","agent_status":"%s"}' "$n" "$p" "$st"
    done < "$D/agents.conf"
    printf ']}}\n' ;;
  "agent read") echo "$3" >> "$D/reads.log"; cat "$D/screen.$3" 2>/dev/null ;;
esac
exit 0
F
  chmod +x "$SB/fakebin/herdr"; export PATH="$SB/fakebin:$PATH"
}
row() { printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$@"; }
count() { grep -cE "$1" "$EV"; }
setup() { new_sandbox; export COWORK_NOART_SEC="$T_NOART_SEC" COWORK_NOART_GRACE_SEC="$T_NOART_GRACE" COWORK_STALL_SEC="$T_STALL_SEC" COWORK_STALL_GRACE_SEC="$T_STALL_GRACE" COWORK_SCREEN_READ_SEC="$T_READ" COWORK_REMIND_SEC="$T_REMIND"; mkdir -p "$SB/lead"; EV="$COWORK_STATE_DIR/events.log"; LEDGER="$COWORK_STATE_DIR/ledger.tsv"; now="$(date +%s)"
  printf '%s\n' "$@" > "$COWORK_STATE_DIR/agents.conf"; fake_herdr; }
state_of() { awk -F'\t' -v i="$1" '$1==i{print $8}' "$LEDGER"; }
start() { export COWORK_NOART_SEC="$T_NOART_SEC" COWORK_NOART_GRACE_SEC="$T_NOART_GRACE" COWORK_STALL_SEC="$T_STALL_SEC" COWORK_STALL_GRACE_SEC="$T_STALL_GRACE" COWORK_SCREEN_READ_SEC="$T_READ" COWORK_REMIND_SEC="$T_REMIND"; "$BIN/agent-bus-watch" --lead lead="$SB/lead" --interval 1 & WP=$!; }
stop() { kill "$WP" 2>/dev/null; wait "$WP" 2>/dev/null; }
T_NOART_SEC=2; T_NOART_GRACE=4; T_STALL_SEC=3; T_STALL_GRACE=99999; T_READ=0; T_REMIND=99999

# T5: 대상 idle → 유예(4초) 동안은 조용하고, 지나면 확정 NOART 한 번. 이후 재알림은 REMIND 간격으로만
setup impl-q:p1:idle
T_REMIND=5
row n1 "$((now - 100))" pm impl-q "$SB/o.md" "$SB/out/n1.md" "$((now+3600))" open > "$LEDGER"
start; sleep 4.5
check "T5 유예 중에는 NOART 가 없다" 0 "$(count 'NOART\[pm\] n1 ')"
check "T5 유예 중 상태는 open" open "$(state_of n1)"
sleep 4.5
check "T5 유예가 지나면 확정 NOART 한 번" 1 "$(count 'NOART\[pm\] n1 .*산출물 없음')"
check "T5 확정되면 noart" noart "$(state_of n1)"
sleep 6
check "T5 확정 뒤에는 REMIND 간격마다 재알림" 1 "$(count 'NOART\[pm\] n1 .*재알림')"
check "T5 재알림 말고 같은 경보가 반복되지 않음" 1 "$(grep -E 'NOART\[pm\] n1 ' "$EV" | grep -vc '재알림')"
stop

# 확인 중에 신호(working 복귀)가 오면 감시중으로 돌아가 확정하지 않는다
setup impl-q:p1:idle
T_REMIND=99999
row n2 "$((now - 100))" pm impl-q "$SB/o.md" "$SB/out/n2.md" "$((now+3600))" open > "$LEDGER"
start; sleep 3.5; echo working > "$COWORK_STATE_DIR/status.impl-q"; sleep 8
check "복귀: working 이 되면 확정하지 않음" 0 "$(count 'NOART\[pm\] n2 ')"
check "복귀: 상태 open 유지" open "$(state_of n2)"
stop

# T9: 확인 중에 감시를 재시작해도 확정 시각이 늦춰지지 않는다
setup impl-q:p1:idle
T_NOART_GRACE=8
row n3 "$((now - 100))" pm impl-q "$SB/o.md" "$SB/out/n3.md" "$((now+3600))" open > "$LEDGER"
start; sleep 4; stop; sleep 1; start; sleep 7.5
check "T9 재시작해도 원래 시각(약 10초)에 확정" 1 "$(count 'NOART\[pm\] n3 ')"
stop
T_NOART_GRACE=4

# 확인 중에 보고함 신호(대상 이름이 든 새 줄)가 오면 확인 중을 버리고 처음부터 다시 센다(원래 시각에는 확정하지 않는다)
T_NOART_GRACE=8
setup impl-q:p1:idle
row n5 "$((now - 100))" pm impl-q "$SB/o.md" "$SB/out/n5.md" "$((now+3600))" open > "$LEDGER"
start; sleep 5; echo "- 10:00 impl-q: 진행 중" >> "$SB/lead/20261130-진행-한줄보고.md"; sleep 7
check "신호가 오면 원래 확정 시각에도 확정하지 않음" 0 "$(count 'NOART\[pm\] n5 ')"
sleep 6
check "신호 뒤에도 조용하면 새 유예가 끝나 확정(영구 면제가 아님)" 1 "$(count 'NOART\[pm\] n5 ')"
stop
T_NOART_GRACE=4

# 확정 시각에 기한도 지났으면 NOART 와 OVERDUE 를 따로 내지 않고 OVERDUE 하나만 낸다
setup impl-q:p1:idle
printf '%s\t%s\n' "o2|PN" "$((now - 10))" > "$COWORK_STATE_DIR/alarm.tsv"
row o2 "$((now - 100))" pm impl-q "$SB/o.md" "$SB/out/o2.md" "$((now - 1))" open > "$LEDGER"
start; sleep 5; stop
check "확정 시각에 기한이 지났으면 OVERDUE 하나" 1 "$(count 'OVERDUE\[pm\] o2 ')"
check "그때 NOART 가 따로 나지 않음" 0 "$(count 'NOART\[pm\] o2 ')"

# T8: GONE·BLOCKED 는 유예 없이 즉시
setup impl-x:p7:idle impl-b:p8:idle
start; sleep 2.5
touch "$COWORK_STATE_DIR/gone.impl-x"; echo blocked > "$COWORK_STATE_DIR/status.impl-b"
sleep 3
check "T8 GONE 즉시" 1 "$(count 'GONE impl-x')"
check "T8 BLOCKED 즉시" 1 "$(count 'BLOCKED impl-b')"
stop

# OVERDUE 는 유예 없이, 같은 지시가 NOART 와 연달아 두 번 울리지 않는다
setup impl-q:p1:idle
row o1 "$((now - 100))" pm impl-q "$SB/o.md" "$SB/out/o1.md" "$((now+1))" open > "$LEDGER"
start; sleep 9
check "OVERDUE 는 유예 없이 한 번" 1 "$(count 'OVERDUE\[pm\] o1 ')"
check "기한이 지난 지시에 NOART 가 따로 또 오지 않음" 0 "$(count 'NOART\[pm\] o1 ')"
stop

# T6: working 인데 화면·보고가 무변화 → STALL 확정(상한 3×STALL_SEC). 숫자·시간만 바뀌는 화면은 진행이 아니다
T_STALL_GRACE=3; T_READ=1
stall_case() { # 이름 화면 갱신 방식 기대(조용|확정)
  setup impl-w:p9:working
  echo "$2" > "$COWORK_STATE_DIR/screen.impl-w"
  row st "$(date +%s)" pm impl-w "$SB/o.md" "$SB/out/st.md" "$((now+3600))" open > "$LEDGER"
  start
  case "$3" in
    letters) ( words=(가 나 다 라 마 바 사 아 자 차 카 타 파 하 거 너 더 러); i=0; while kill -0 $WP 2>/dev/null && [ $i -lt 40 ]; do echo "진행 ${words[$((i % 18))]} 단계" > "$COWORK_STATE_DIR/screen.impl-w"; i=$((i+1)); sleep 0.6; done ) & ;;
    digits) ( i=0; while kill -0 $WP 2>/dev/null && [ $i -lt 60 ]; do echo "작업 중 (${i}m $((i % 60))s)" > "$COWORK_STATE_DIR/screen.impl-w"; i=$((i+1)); sleep 0.6; done ) & ;;
  esac
}
stall_case 무변화 "작업 중 멈춘 화면" none
sleep 5
check "T6 무변화 화면: 유예 중에는 조용" 0 "$(count 'STALL\[pm\] st ')"
sleep 4
check "T6 무변화 working: STALL 확정" 1 "$(count 'STALL\[pm\] st ')"
stop
stall_case 숫자만 "작업 중 (0m 0s)" digits
sleep 10
check "T6 숫자·시간만 바뀌는 화면은 진행이 아니라 STALL" 1 "$(count 'STALL\[pm\] st ')"
check "T6 숫자만 바뀌는 화면은 상한(장시간)이 아니라 유예 뒤 일반 STALL" 0 "$(count 'STALL\[pm\] st .*장시간')"
stop; wait 2>/dev/null
stall_case 글자변화 "진행 가 단계" letters
sleep 7.5
check "T6 화면이 실제로 바뀌는 동안은 상한까지 확인 중(조용)" 0 "$(count 'STALL\[pm\] st ')"
sleep 7
check "T6 상한(3×STALL_SEC)이 지나면 확정 STALL" 1 "$(count 'STALL\[pm\] st .*장시간 working, 진행 증거 화면뿐')"
stop; wait 2>/dev/null
stall_case 셸 "background 2 shells still running" none
sleep 7.5
check "T6 배경 셸이 살아 있으면 상한까지 확인 중(조용)" 0 "$(count 'STALL\[pm\] st ')"
sleep 7
check "T6 셸만 살아 있어도 상한이 지나면 확정" 1 "$(count 'STALL\[pm\] st .*장시간 working')"
stop

# longrun: 등록돼 있고 진행 파일이 every 안에 바뀌는 동안만 미룬다(상한 뒤에도). 오래된 등록은 미루지 못한다
setup impl-w:p9:working impl-v:p10:working
echo "멈춘 화면" > "$COWORK_STATE_DIR/screen.impl-w"; echo "멈춘 화면" > "$COWORK_STATE_DIR/screen.impl-v"
prog_fresh="$SB/fresh.log"; prog_stale="$SB/stale.log"; echo x > "$prog_fresh"; echo x > "$prog_stale"; touch -d '@'"$((now - 500))" "$prog_stale"
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "impl-w/m" "$now" impl-w m "$prog_fresh" 4 active > "$COWORK_STATE_DIR/longrun.tsv"
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "impl-v/m" "$now" impl-v m "$prog_stale" 4 active >> "$COWORK_STATE_DIR/longrun.tsv"
row lw "$now" pm impl-w "$SB/o.md" "$SB/out/lw.md" "$((now+3600))" open > "$LEDGER"
row lv "$now" pm impl-v "$SB/o.md" "$SB/out/lv.md" "$((now+3600))" open >> "$LEDGER"
start
( while kill -0 $WP 2>/dev/null; do touch "$prog_fresh"; sleep 1; done ) &
sleep 14
check "longrun 이 신선하면 상한 뒤에도 STALL 을 미룬다" 0 "$(count 'STALL\[pm\] lw ')"
check "오래된 longrun 등록은 미루지 못한다" 1 "$(count 'STALL\[pm\] lv ')"
stop; wait 2>/dev/null

# 화면 읽기는 후보일 때만, 대상당 1회/분 이하
setup impl-w:p9:working
T_READ=60
echo "멈춘 화면" > "$COWORK_STATE_DIR/screen.impl-w"
row rr "$(date +%s)" pm impl-w "$SB/o.md" "$SB/out/rr.md" "$((now+3600))" open > "$LEDGER"
start; sleep 9; stop
check "화면 읽기는 분당 1회 이하" 1 "$([ "$(wc -l < "$COWORK_STATE_DIR/reads.log" 2>/dev/null || echo 0)" -le 1 ] && echo 1 || echo 0)"
setup impl-w:p9:working
echo "멈춘 화면" > "$COWORK_STATE_DIR/screen.impl-w"
start; sleep 5; stop
check "후보가 없으면 화면을 읽지 않는다" 0 "$(wc -l < "$COWORK_STATE_DIR/reads.log" 2>/dev/null || echo 0)"
finish
