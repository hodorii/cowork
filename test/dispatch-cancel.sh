#!/usr/bin/env bash
# agent-dispatch: 완료 표식 [끝:ID] 안내, --cancel, --supersede(owner 일치, 잠금 안 변경, 사건), grep: 지시 전 줄 거부
source "$(dirname "$0")/lib.sh"
new_sandbox
mkdir -p "$SB/fakebin" "$SB/out"
cat > "$SB/fakebin/herdr" <<'F'
#!/usr/bin/env bash
case "$1 $2" in
  "agent get") echo '{"result":{"agent":{"agent_status":"working","state_change_seq":1}}}' ;;
  "agent prompt") echo "$4" >> "$COWORK_STATE_DIR/prompts.log" ;;
esac
exit 0
F
chmod +x "$SB/fakebin/herdr"; export PATH="$SB/fakebin:$PATH" HERDR_ENV=1
LEDGER="$COWORK_STATE_DIR/ledger.tsv"; EVL="$COWORK_STATE_DIR/events.log"; PROMPTS="$COWORK_STATE_DIR/prompts.log"
: > "$LEDGER"; : > "$PROMPTS"
order="$SB/order.md"; echo 지시 > "$order"
rep="$SB/out/20261130-진행-한줄보고.md"; echo "- 10:00 lead: 시작" > "$rep"
row() { printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$@"; }
state_of() { awk -F'\t' -v i="$1" '$1==i{print $8}' "$LEDGER"; }
now="$(date +%s)"

# B: 지시에 [끝:ID] 안내가 붙고 그 ID 가 원장의 ID 다
COWORK_OWNER=pm "$BIN/agent-dispatch" impl-q "$order" "$SB/out/r1.md" 30 요지 >/dev/null 2>&1
id1="$(tail -1 "$LEDGER" | cut -f1)"
check "프롬프트에 [끝:ID] 안내" 1 "$(grep -cF "[끝:$id1]" "$PROMPTS")"

# C: --cancel
row c1 "$now" pm impl-q "$order" "$SB/out/c1.md" "$((now+3600))" open >> "$LEDGER"
row c2 "$now" pm impl-q "$order" "$SB/out/c2.md" "$((now+3600))" noart >> "$LEDGER"
row c3 "$now" review-ncp-lead impl-r "$order" "$SB/out/c3.md" "$((now+3600))" open >> "$LEDGER"
row c4 "$now" pm impl-q "$order" "$SB/out/c4.md" "$((now+3600))" done >> "$LEDGER"
COWORK_OWNER=pm "$BIN/agent-dispatch" --cancel c1 "범위 변경으로 취소" >/dev/null 2>&1; check "owner 가 취소: 성공" 0 $?
check "취소된 행 상태" cancelled "$(state_of c1)"
check "CANCEL 사건 한 줄" 1 "$(grep -c 'CANCEL\[pm\] c1 impl-q 범위 변경으로 취소' "$EVL")"
COWORK_OWNER=pm "$BIN/agent-dispatch" --cancel c3 "남의 지시" >/dev/null 2>&1; check "owner 불일치: 거부" 1 "$([ $? -ne 0 ] && echo 1 || echo 0)"
check "거부되면 상태 그대로" open "$(state_of c3)"
env -u COWORK_OWNER "$BIN/agent-dispatch" --cancel c3 "신원 없음" >/dev/null 2>&1; check "신원(COWORK_OWNER·--as) 없으면 거부" 1 "$([ $? -ne 0 ] && echo 1 || echo 0)"
check "신원 없으면 상태 그대로" open "$(state_of c3)"
env -u COWORK_OWNER "$BIN/agent-dispatch" --cancel c3 "사람이 정리" --as review-ncp-lead >/dev/null 2>&1; check "--as 로 owner 를 명시하면 성공" 0 $?
check "--as 로 취소됨" cancelled "$(state_of c3)"
env -u COWORK_OWNER "$BIN/agent-dispatch" --cancel c2 "사람 직권" --as human >/dev/null 2>&1; check "--as human 은 어떤 행도 취소" 0 $?
check "human 취소 상태" cancelled "$(state_of c2)"
check "human 취소 사건에 취소한 쪽 표기" 1 "$(grep -c 'CANCEL\[pm\] c2 .*(human)' "$EVL")"
COWORK_OWNER=pm "$BIN/agent-dispatch" --cancel c4 "끝난 행" >/dev/null 2>&1; check "이미 끝난 행은 거부" 1 "$([ $? -ne 0 ] && echo 1 || echo 0)"
COWORK_OWNER=pm "$BIN/agent-dispatch" --cancel nope "없는 ID" >/dev/null 2>&1; check "없는 ID 는 거부" 1 "$([ $? -ne 0 ] && echo 1 || echo 0)"
COWORK_OWNER=pm "$BIN/agent-dispatch" --cancel c4 >/dev/null 2>&1; check "사유 없으면 거부" 1 "$([ $? -ne 0 ] && echo 1 || echo 0)"
# 잠금이 걸려 있으면 바꾸지 않고 실패한다
row c5 "$now" pm impl-q "$order" "$SB/out/c5.md" "$((now+3600))" open >> "$LEDGER"
flock "$COWORK_STATE_DIR/ledger.lock" sleep 4 & holder=$!; sleep 0.3
COWORK_LOCK_WAIT_SEC=1 COWORK_OWNER=pm "$BIN/agent-dispatch" --cancel c5 "잠금 중" >/dev/null 2>&1; check "잠금 중 취소는 실패" 1 "$([ $? -ne 0 ] && echo 1 || echo 0)"
check "잠금 실패면 상태 그대로" open "$(state_of c5)"
wait "$holder" 2>/dev/null

# C: --supersede (새 지시가 접수되면 옛 지시를 replaced 로 닫는다)
row s1 "$now" pm impl-q "$order" "$SB/out/s1.md" "$((now+3600))" open >> "$LEDGER"
row s2 "$now" review-ncp-lead impl-q "$order" "$SB/out/s2.md" "$((now+3600))" open >> "$LEDGER"
COWORK_OWNER=pm "$BIN/agent-dispatch" impl-q "$order" "$SB/out/s1b.md" 30 요지 --supersede s2 >/dev/null 2>&1; check "남의 행 supersede 는 거부" 1 "$([ $? -ne 0 ] && echo 1 || echo 0)"
check "거부되면 옛 행 그대로" open "$(state_of s2)"
rows0="$(wc -l < "$LEDGER")"
COWORK_OWNER=pm "$BIN/agent-dispatch" impl-q "$order" "$SB/out/s1b.md" 30 요지 --supersede s1 >/dev/null 2>&1; check "owner 일치 supersede 성공" 0 $?
check "옛 행은 replaced" replaced "$(state_of s1)"
check "새 행 추가" "$((rows0 + 1))" "$(wc -l < "$LEDGER")"
check "SUPERSEDE 사건" 1 "$(grep -c 'SUPERSEDE\[pm\] s1 ' "$EVL")"
check "새 행은 open" open "$(tail -1 "$LEDGER" | cut -f8)"

# D: grep: 에도 지시 전부터 문구가 든 줄이 있으면 거부
echo "- 09:00 impl-q 어제 정리 끝남 보고" >> "$rep"
rows0="$(wc -l < "$LEDGER")"
COWORK_OWNER=pm "$BIN/agent-dispatch" impl-q "$order" "grep:$rep:어제 정리 끝남" 30 요지 >/dev/null 2>&1
check "grep: 지시 전 줄 있으면 거부" 1 "$([ $? -ne 0 ] && echo 1 || echo 0)"
check "거부되면 행 안 만듦" "$rows0" "$(wc -l < "$LEDGER")"
COWORK_OWNER=pm "$BIN/agent-dispatch" impl-q "$order" "grep:$rep:오늘 새 문구 끝남" 30 요지 >/dev/null 2>&1; check "grep: 지시 전 줄 없으면 통과" 0 $?
finish
