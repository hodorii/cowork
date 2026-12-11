#!/usr/bin/env bash
# agent-bus-watch: 24시간 넘은 옛 행은 장부만 정리하고 사건은 REPLAY 한 줄로 낸다. 재시작해도 다시 안 낸다
source "$(dirname "$0")/lib.sh"
source "$(dirname "$0")/watch-helpers.sh"
T_NOART_SEC=99999; T_NOART_GRACE=99999; T_STALL_SEC=99999; T_STALL_GRACE=99999; T_READ=0; T_REMIND=99999

setup impl-q:p1:idle
mkdir -p "$SB/out"; : > "$SB/out/old-done.md"
old=$((now - 3*86400))
{
  row r1 "$old" pm impl-q "$SB/o.md" "$SB/out/old-done.md" "$((old + 600))" open
  row r2 "$old" pm impl-q "$SB/o.md" "$SB/out/none.md" "$((old + 600))" open
  row r3 "$old" pm impl-q "$SB/o.md" "$SB/out/none2.md" "$((old + 600))" open
  row r4 "$((now - 100))" pm impl-q "$SB/o.md" "$SB/out/today.md" "$((now - 1))" open
} > "$LEDGER"
touch -d "@$((now - 86400*2))" "$SB/out/old-done.md"; touch "$SB/out/old-done.md"
start; sleep 4
check "옛 행의 DONE 은 행별로 안 나옴" 0 "$(count 'DONE\[pm\] r1 ')"
check "옛 행의 OVERDUE 는 행별로 안 나옴" 0 "$(count 'OVERDUE\[pm\] r[23] ')"
check "옛 행 정리는 REPLAY 한 줄" 1 "$(count ' REPLAY ')"
check "REPLAY 줄에 종류별 건수" 1 "$(count 'REPLAY .*DONE 1.*OVERDUE 2')"
check "옛 행 장부 상태는 정리됨(done)" done "$(state_of r1)"
check "옛 행 장부 상태는 정리됨(late)" late "$(state_of r2)"
check "오늘 행의 OVERDUE 는 그대로 행별로 남" 1 "$(count 'OVERDUE\[pm\] r4 ')"
stop; sleep 1; : > "$EV"; start; sleep 4
check "재시작해도 REPLAY 다시 없음" 0 "$(count ' REPLAY ')"
check "재시작해도 행별 DONE·OVERDUE 재방출 0" 0 "$(count 'DONE\[pm\] r1 |OVERDUE\[pm\] r[123] ')"
stop
finish
