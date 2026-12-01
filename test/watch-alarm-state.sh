#!/usr/bin/env bash
# agent-bus-watch alarm.tsv: 손상 내성, 재시작 STALL 폭주 방지, 재알림(STALL·24시간 상한·분산), 감시 사건은 신호가 아님, 기록 정리·쓰기 재시도
source "$(dirname "$0")/lib.sh"
source "$(dirname "$0")/watch-helpers.sh"
T_NOART_SEC=1000; T_NOART_GRACE=0; T_STALL_SEC=3; T_STALL_GRACE=6; T_READ=1; T_REMIND=99999
alarms() { cat "$COWORK_STATE_DIR/alarm.tsv" 2>/dev/null; }

# 손상된 alarm.tsv(비숫자·CRLF·공백·미래 값·탭 없는 줄)로 시작해도 감시가 죽지 않고 GONE·BLOCKED 를 낸다
setup impl-x:p7:idle impl-b:p8:idle
future=$((now + 100000))
printf '%s\n' $'bad1|PN\tabc' $'bad2|AL\t12 34' $'bad3|AS\t'"$future" 'no-tab-line' $'bad4|PN\t123\r' $'bad5|PS\t' $'|AL\t5' > "$COWORK_STATE_DIR/alarm.tsv"
printf '%s\n' $'ca1|PN\tabc' $'ca1|AL\t12 34' $'ca1|SG\t123\r' $'ca1|AS\t' $'ca1|PS\tx9' >> "$COWORK_STATE_DIR/alarm.tsv"
row ca1 "$now" pm impl-x "$SB/o.md" "$SB/out/ca1.md" "$((now+3600))" open > "$LEDGER"
start; sleep 2.5
touch "$COWORK_STATE_DIR/gone.impl-x"; echo blocked > "$COWORK_STATE_DIR/status.impl-b"; sleep 3
check "손상된 alarm.tsv 로 시작해도 GONE 을 낸다" 1 "$(count 'GONE impl-x')"
check "손상된 alarm.tsv 로 시작해도 BLOCKED 를 낸다" 1 "$(count 'BLOCKED impl-b')"
check "감시가 살아 있다" 1 "$(kill -0 "$WP" 2>/dev/null && echo 1 || echo 0)"
stop
# 미래 값은 now 로 낮춰 저장된다
setup impl-q:p1:idle
printf '%s\n' $'ca2|PS\t'"$((now + 100000))" $'ca2|SG\t'"$((now + 100000))" > "$COWORK_STATE_DIR/alarm.tsv"
row ca2 "$now" pm impl-q "$SB/o.md" "$SB/out/ca2.md" "$((now+3600))" open > "$LEDGER"
start; sleep 3; stop
check "미래 시각은 now 이하로 낮춘다" 0 "$(alarms | awk -F'\t' -v n="$(date +%s)" '($1=="ca2|PS" || $1=="ca2|SG") && $2>n' | wc -l)"

# 재시작·첫 배포: 마지막 신호를 모르는 행도 한 번의 유예를 준다(행 3개 ts=now-3600: 직전 보고 1, 화면이 바뀌는 working 2)
T_STALL_GRACE=6
setup impl-a:p1:idle impl-b:p2:working impl-c:p3:working
echo "- 09:59 impl-a: 직전 보고" > "$SB/lead/20261130-진행-한줄보고.md"
echo "화면 가" > "$COWORK_STATE_DIR/screen.impl-b"; echo "화면 하나" > "$COWORK_STATE_DIR/screen.impl-c"
row sa "$((now - 3600))" pm impl-a "$SB/o.md" "$SB/out/sa.md" "$((now+3600))" open > "$LEDGER"
row sb "$((now - 3600))" pm impl-b "$SB/o.md" "$SB/out/sb.md" "$((now+3600))" open >> "$LEDGER"
row sc "$((now - 3600))" pm impl-c "$SB/o.md" "$SB/out/sc.md" "$((now+3600))" open >> "$LEDGER"
start
( words=(가 나 다 라 마 바 사 아 자); i=0; while kill -0 $WP 2>/dev/null && [ $i -lt 30 ]; do echo "화면 ${words[$((i % 9))]}" > "$COWORK_STATE_DIR/screen.impl-b"; echo "다른 ${words[$(((i + 4) % 9))]}" > "$COWORK_STATE_DIR/screen.impl-c"; i=$((i+1)); sleep 0.5; done ) &
sleep 5
check "재시작 직후 유예 안에는 STALL 이 0건" 0 "$(count 'STALL\[pm\] s[abc] ')"
sleep 7
check "유예가 지나면 조용한 대상(impl-a)은 STALL 확정(영구 면제 아님)" 1 "$(count 'STALL\[pm\] sa ')"
stop; wait 2>/dev/null

# working 대상의 첫 화면 읽기는 비교 기준만 저장한다(증거 없음으로 쳐 바로 확정하지 않는다)
T_STALL_SEC=3; T_STALL_GRACE=0; T_READ=60; T_NOART_SEC=1000
setup impl-w:p9:working
echo "멈춘 화면" > "$COWORK_STATE_DIR/screen.impl-w"
row fr "$now" pm impl-w "$SB/o.md" "$SB/out/fr.md" "$((now+3600))" open > "$LEDGER"
start; sleep 8; stop
check "첫 화면 읽기는 기준만 저장해 STALL 을 서두르지 않는다" 0 "$(count 'STALL\[pm\] fr ')"
T_READ=1; T_STALL_GRACE=6

# 감시가 낸 사건(UNACCEPTED 등)은 같은 대상의 다른 열린 행의 신호가 아니다
T_STALL_GRACE=0
setup impl-q:p1:working
row ev1 "$now" pm impl-q "$SB/o.md" "$SB/out/ev1.md" "$((now+3600))" open > "$LEDGER"
start
( i=0; while kill -0 $WP 2>/dev/null && [ $i -lt 12 ]; do echo "11-30 10:00:0$((i % 10)) UNACCEPTED[pm] ux$i impl-q 지시가 접수되지 않음" >> "$EV"; echo "11-30 10:00:0$((i % 10)) NOART[pm] nx$i impl-q 산출물 없음" >> "$EV"; i=$((i+1)); sleep 0.5; done ) &
sleep 9
check "UNACCEPTED·NOART 사건이 있어도 같은 대상의 다른 행 STALL 이 난다" 1 "$(count 'STALL\[pm\] ev1 ')"
stop; wait 2>/dev/null

# STALL 재알림, 24시간 상한(첫 확정 경보 기준), 재알림 분산
T_STALL_GRACE=0; T_REMIND=4
setup impl-q:p1:idle
row rs "$now" pm impl-q "$SB/o.md" "$SB/out/rs.md" "$((now+3600))" open > "$LEDGER"
start; sleep 14; stop
check "STALL 은 한 번 확정되고" 1 "$(grep -E 'STALL\[pm\] rs ' "$EV" | grep -vc '재알림')"
check "REMIND 간격마다 재알림한다" 1 "$([ "$(count 'STALL\[pm\] rs .*재알림')" -ge 1 ] && echo 1 || echo 0)"

T_STALL_GRACE=0; T_REMIND=4
setup impl-q:p1:idle
row st25 "$((now - 90000))" pm impl-q "$SB/o.md" "$SB/out/st25.md" "$((now+3600))" open > "$LEDGER"
start; sleep 12; stop
check "25시간 전에 할당한 지시도 STALL 이 확정된 시점부터 재알림을 받는다" 1 "$([ "$(count 'STALL\[pm\] st25 .*재알림')" -ge 1 ] && echo 1 || echo 0)"

T_NOART_SEC=2; T_NOART_GRACE=4
setup impl-q:p1:idle impl-r:p2:idle impl-s:p3:idle
printf '%s\t%s\n' "lg|PN" "$((now - 10))" > "$COWORK_STATE_DIR/alarm.tsv"
row lg "$((now - 90000))" pm impl-q "$SB/o.md" "$SB/out/lg.md" "$((now + 3600))" open > "$LEDGER"
row old "$((now - 95000))" pm impl-r "$SB/o.md" "$SB/out/old.md" "$((now - 90000))" late >> "$LEDGER"
start; sleep 9; stop
check "25시간 전에 낸 긴 지시도 확정된 시점부터 재알림을 받는다" 1 "$([ "$(count 'NOART\[pm\] lg .*재알림')" -ge 1 ] && echo 1 || echo 0)"
check "하루 넘게 전에 확정된 옛 행은 재알림하지 않는다" 0 "$(count 'OVERDUE\[pm\] old .*재알림')"

T_NOART_SEC=2; T_NOART_GRACE=0; T_REMIND=4
setup impl-q:p1:idle
{ for i in 1 2 3 4; do row sp$i "$((now - 100))" pm impl-q "$SB/o.md" "$SB/out/sp$i.md" "$((now + 3600))" open; done; } > "$LEDGER"
start; sleep 30; stop
secs="$(grep -E 'NOART\[pm\] sp[0-9] .*재알림' "$EV" | awk '!seen[$4]++ {print $2}' | sort -u | wc -l)"
check "같은 바퀴에 확정된 행 4개의 첫 재알림이 서로 다른 초에 나뉜다" 1 "$([ "$secs" -ge 3 ] && echo 1 || echo 0)"

# 끝난 행·원장에서 사라진 행의 기록은 정리된다
T_NOART_GRACE=0; T_REMIND=99999
setup impl-q:p1:idle
printf '%s\t%s\n' "e1|AL" "$now" "e1|AS" "$now" "gone9|AL" "$now" "gone9|SG" "$now" > "$COWORK_STATE_DIR/alarm.tsv"
row e1 "$((now - 100))" pm impl-q "$SB/o.md" "$SB/out/e1.md" "$((now + 3600))" done > "$LEDGER"
row e2 "$now" pm impl-q "$SB/o.md" "$SB/out/e2.md" "$((now + 3600))" open >> "$LEDGER"
start; sleep 4; stop
check "끝난 행의 기록은 정리됨" 0 "$(alarms | grep -c '^e1|')"
check "원장에 없는 행의 기록은 정리됨" 0 "$(alarms | grep -c '^gone9|')"
check "열린 행의 기록은 남음" 1 "$([ "$(alarms | grep -c '^e2|')" -ge 1 ] && echo 1 || echo 0)"

# alarm.tsv 쓰기가 실패해도(mv 실패) 임시 파일이 남지 않고 다시 시도해 저장한다
T_STALL_SEC=1000; T_NOART_SEC=1000
setup impl-q:p1:idle
cat > "$SB/fakebin/mv" <<'F'
#!/usr/bin/env bash
case "$*" in *.alarm.*) if [ ! -e "$COWORK_STATE_DIR/mv-failed" ]; then touch "$COWORK_STATE_DIR/mv-failed"; exit 1; fi ;; esac
exec /bin/mv "$@"
F
chmod +x "$SB/fakebin/mv"
row w1 "$now" pm impl-q "$SB/o.md" "$SB/out/w1.md" "$((now + 3600))" open > "$LEDGER"
start; sleep 5; stop
check "쓰기가 한 번 실패해도 다시 시도해 저장함" 1 "$([ "$(alarms | grep -c '^w1|')" -ge 1 ] && echo 1 || echo 0)"
check "실패한 임시 파일이 남지 않음" 0 "$(ls -a "$COWORK_STATE_DIR" | grep -c '^\.alarm\.')"
finish
