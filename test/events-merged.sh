#!/usr/bin/env bash
# agent-events --merged / --next 시험
source "$(dirname "$0")/lib.sh"
EV="$BIN/agent-events"
new_sandbox
echo "- 10:00 impl-a: 이전 보고" > "$SB/r1/20261124-진행-한줄보고.md"
echo "01-01 00:00:00 DONE[pm] x 예전 사건" >> "$COWORK_STATE_DIR/events.log"

# 처음 걸 때는 이미 있던 것을 읽은 것으로 친다 → 새 것이 없으면 끝나지 않는다
timeout 3 "$EV" pm --merged --next >/dev/null; check "새 사건 없으면 대기(시간 제한 없음)" 124 $?

# 같은 보고가 보고함과 감시 사건 양쪽에 오면 한 번만 나온다
line="- 10:05 impl-a: 결정 필요: 방법 A/B"
echo "$line" >> "$SB/r1/20261124-진행-한줄보고.md"
echo "11-24 10:05:30 ATTN[pm] $line" >> "$COWORK_STATE_DIR/events.log"
out="$(timeout 5 "$EV" pm --merged --next)"; check "--next 는 사건을 내고 끝난다" 0 $?
check "중복 한 번만" 1 "$(grep -c '결정 필요: 방법 A/B' <<< "$out")"

# 끝난 뒤 다시 걸면 이미 낸 것은 안 나오고, 사이에 쌓인 것은 놓치지 않는다
echo "11-24 10:06:00 BLOCKED impl-b 승인·질문 대기" >> "$COWORK_STATE_DIR/events.log"
echo "- 10:07 impl-c: 완료" > "$SB/r2/20261124-진행-한줄보고.md"
out="$(timeout 5 "$EV" pm --merged --next)"
check "놓친 사건 없음(감시 사건)" 1 "$(grep -c 'BLOCKED impl-b' <<< "$out")"
check "놓친 사건 없음(새 보고 파일)" 1 "$(grep -c 'impl-c: 완료' <<< "$out")"
check "이미 낸 것 재출력 없음" 0 "$(grep -c '방법 A/B' <<< "$out")"
timeout 3 "$EV" pm --merged --next >/dev/null; check "다 읽으면 다시 대기" 124 $?

# 감시 사건이 보고함 줄보다 먼저 와도 한 번만
line="- 10:20 impl-d: 막혔다"
echo "11-24 10:20:10 ATTN[pm] $line" >> "$COWORK_STATE_DIR/events.log"
echo "$line" >> "$SB/r1/20261124-진행-한줄보고.md"
out="$(timeout 5 "$EV" pm --merged --next)"; check "사건 먼저여도 한 번" 1 "$(grep -c 'impl-d: 막혔다' <<< "$out")"

# 읽는 이마다 커서가 따로다
out="$(timeout 5 "$EV" other --merged --next 2>&1)"; check "다른 읽는 이는 자기 커서(처음엔 대기)" 124 $?

# --merged 없는 기존 방식은 그대로: 끝나지 않고 사건만 읽는다
new_sandbox; "$EV" legacy --filter . >"$SB/out" & pid=$!
sleep 2; echo "11-24 11:00:00 DONE[pm] z 산출물" >> "$COWORK_STATE_DIR/events.log"; sleep 3
kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
check "기존 모드 동작" 1 "$(grep -c 'DONE\[pm\] z' "$SB/out")"

# 필터가 보고 줄을 숨겨도 같은 보고의 ATTN 사건은 나온다
new_sandbox
timeout 2 "$EV" pm --merged --next --filter 'ATTN' >/dev/null
line="- 10:05 impl-a: 결정 필요: 방법 A/B"
echo "$line" >> "$SB/r1/20261124-진행-한줄보고.md"
echo "11-24 10:05:30 ATTN[pm] $line" >> "$COWORK_STATE_DIR/events.log"
out="$(timeout 5 "$EV" pm --merged --next --filter 'ATTN')"; check "필터가 보고줄을 걸러도 ATTN 은 나옴" 1 "$(grep -c '방법 A/B' <<< "$out")"

# 앞부분이 같고 끝만 다른 긴 보고, 다른 보고함의 같은 문구는 각각 나온다
new_sandbox; timeout 2 "$EV" pm --merged --next >/dev/null
long="$(printf '가%.0s' $(seq 1 120))"
printf -- '- %s1\n- %s2\n' "$long" "$long" >> "$SB/r1/20261124-진행-한줄보고.md"
out="$(timeout 5 "$EV" pm --merged --next)"; check "긴 줄 뒷부분이 다르면 둘 다" 2 "$(grep -c '가가가' <<< "$out")"

# 같은 읽는 이를 동시에 걸어도 이중 출력이 없다
new_sandbox; timeout 2 "$EV" pm --merged --next >/dev/null
for k in 1 2 3; do echo "- 10:0$k impl-a: 보고$k" >> "$SB/r1/20261124-진행-한줄보고.md"; done
( timeout 8 "$EV" pm --merged --next > "$SB/o1" 2>&1 & timeout 8 "$EV" pm --merged --next > "$SB/o2" 2>&1 & wait )
check "동시 실행 합계 3줄" 3 "$(cat "$SB/o1" "$SB/o2" | grep -c '보고[123]')"

# --next 에서 감시가 죽었으면 그 사실이 사건이다
new_sandbox; export COWORK_WATCH_PATTERN='bash'  # 시험 셸이 존재 → 살아 있음
timeout 3 "$EV" pm --next >/dev/null; check "감시 살아 있으면 대기" 124 $?
export COWORK_WATCH_PATTERN='zzz-no-such-proc-zzz'
out="$(timeout 5 "$EV" pm --next)"; check "감시 죽으면 WATCHDOWN 내고 끝" 1 "$(grep -c WATCHDOWN <<< "$out")"
# --once 는 쌓인 것을 한 번 내고 기다리지 않고 끝난다
echo "11-24 11:00:00 BLOCKED once-test 승인 대기" >> "$COWORK_STATE_DIR/events.log"
out="$(timeout 5 "$EV" pm-once --merged --once)"; check "--once 는 기다리지 않고 끝난다" 0 $?
out="$(timeout 5 "$EV" pm --merged --once)"
check "--once 가 쌓인 사건을 낸다" 1 "$(grep -c 'once-test' <<< "$out")"
out="$(timeout 5 "$EV" pm --merged --once)"; check "--once 두 번째는 비어 있다" 0 "$(grep -c 'once-test' <<< "$out")"

finish
