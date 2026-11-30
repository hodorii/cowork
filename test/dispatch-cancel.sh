#!/usr/bin/env bash
# agent-dispatch: 완료 표식 [끝:ID] 안내, --cancel, --supersede(owner 일치, 잠금 안 변경, 사건), grep: 지시 전 줄 거부
source "$(dirname "$0")/lib.sh"
new_sandbox
mkdir -p "$SB/fakebin" "$SB/out"
cat > "$SB/fakebin/herdr" <<'F'
#!/usr/bin/env bash
case "$1 $2" in
  "agent get") nm=""; [ -s "$COWORK_STATE_DIR/fake-name" ] && nm="$(cat "$COWORK_STATE_DIR/fake-name")"
    echo '{"result":{"agent":{"agent_status":"working","state_change_seq":1'"${nm:+,\"name\":\"$nm\"}"'}}}' ;;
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
COWORK_OWNER=pm "$BIN/agent-dispatch" --cancel c1 "범위 변경으로 취소" --target impl-q >/dev/null 2>&1; check "owner 가 취소: 성공" 0 $?
check "취소된 행 상태" cancelled "$(state_of c1)"
check "CANCEL 사건 한 줄" 1 "$(grep -c 'CANCEL\[pm\] c1 impl-q 범위 변경으로 취소' "$EVL")"
COWORK_OWNER=pm "$BIN/agent-dispatch" --cancel c3 "남의 지시" --target impl-r >/dev/null 2>&1; check "owner 불일치: 거부" 1 "$([ $? -ne 0 ] && echo 1 || echo 0)"
check "거부되면 상태 그대로" open "$(state_of c3)"
env -u COWORK_OWNER "$BIN/agent-dispatch" --cancel c3 "신원 없음" --target impl-r >/dev/null 2>&1; check "신원(COWORK_OWNER·--as) 없으면 거부" 1 "$([ $? -ne 0 ] && echo 1 || echo 0)"
check "신원 없으면 상태 그대로" open "$(state_of c3)"
env -u COWORK_OWNER "$BIN/agent-dispatch" --cancel c3 "사람이 정리" --target impl-r --as review-ncp-lead >/dev/null 2>&1; check "--as 로 owner 를 명시하면 성공" 0 $?
check "--as 로 취소됨" cancelled "$(state_of c3)"
env -u COWORK_OWNER "$BIN/agent-dispatch" --cancel c2 "사람 직권" --target impl-q --as human >/dev/null 2>&1; check "TTY 가 없으면 --as human 거부" 1 "$([ $? -ne 0 ] && echo 1 || echo 0)"
check "거부되면 상태 그대로" noart "$(state_of c2)"
env -u COWORK_OWNER COWORK_HUMAN_CANCEL=1 "$BIN/agent-dispatch" --cancel c2 "사람 직권" --target impl-q --as human >/dev/null 2>&1; check "COWORK_HUMAN_CANCEL=1 이면 --as human 허용" 0 $?
check "human 취소 상태" cancelled "$(state_of c2)"
check "human 취소 사건에 취소한 쪽 표기" 1 "$(grep -c 'CANCEL\[pm\] c2 .*(human)' "$EVL")"
COWORK_OWNER=pm "$BIN/agent-dispatch" --cancel c4 "끝난 행" --target impl-q >/dev/null 2>&1; check "이미 끝난 행은 거부" 1 "$([ $? -ne 0 ] && echo 1 || echo 0)"
COWORK_OWNER=pm "$BIN/agent-dispatch" --cancel nope "없는 ID" >/dev/null 2>&1; check "없는 ID 는 거부" 1 "$([ $? -ne 0 ] && echo 1 || echo 0)"
COWORK_OWNER=pm "$BIN/agent-dispatch" --cancel c4 >/dev/null 2>&1; check "사유 없으면 거부" 1 "$([ $? -ne 0 ] && echo 1 || echo 0)"
# 잠금이 걸려 있으면 바꾸지 않고 실패한다
row c5 "$now" pm impl-q "$order" "$SB/out/c5.md" "$((now+3600))" open >> "$LEDGER"
flock "$COWORK_STATE_DIR/ledger.lock" sleep 4 & holder=$!; sleep 0.3
COWORK_LOCK_WAIT_SEC=1 COWORK_OWNER=pm "$BIN/agent-dispatch" --cancel c5 "잠금 중" --target impl-q >/dev/null 2>&1; check "잠금 중 취소는 실패" 1 "$([ $? -ne 0 ] && echo 1 || echo 0)"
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

# I3: --target 일치, supersede 는 같은 대상, 사유 필수
row t1 "$now" pm impl-q "$order" "$SB/out/t1.md" "$((now+3600))" open >> "$LEDGER"
COWORK_OWNER=pm "$BIN/agent-dispatch" --cancel t1 "대상 틀림" --target impl-z >/dev/null 2>&1; check "--target 불일치는 거부" 1 "$([ $? -ne 0 ] && echo 1 || echo 0)"
check "--target 불일치면 상태 그대로" open "$(state_of t1)"
COWORK_OWNER=pm "$BIN/agent-dispatch" --cancel t1 "대상 없음" >/dev/null 2>&1; check "--target 없으면 거부" 1 "$([ $? -ne 0 ] && echo 1 || echo 0)"
env -u COWORK_OWNER COWORK_HUMAN_CANCEL=1 "$BIN/agent-dispatch" --cancel t1 "" --target impl-q --as human >/dev/null 2>&1; check "human 취소는 사유 필수" 1 "$([ $? -ne 0 ] && echo 1 || echo 0)"
row t2 "$now" pm impl-r "$order" "$SB/out/t2.md" "$((now+3600))" open >> "$LEDGER"
COWORK_OWNER=pm "$BIN/agent-dispatch" impl-q "$order" "$SB/out/t2b.md" 30 요지 --supersede t2 >/dev/null 2>&1; check "다른 대상의 supersede 는 거부" 1 "$([ $? -ne 0 ] && echo 1 || echo 0)"
check "다른 대상이면 옛 행 그대로" open "$(state_of t2)"
if command -v script >/dev/null; then
  env -u COWORK_OWNER script -qec "$BIN/agent-dispatch --cancel t1 '터미널에서 사람이' --target impl-q --as human" /dev/null >/dev/null 2>&1
  check "TTY 에서는 --as human 허용" cancelled "$(state_of t1)"
  check "TTY human 취소도 (human) 표시" 1 "$(grep -c 'CANCEL\[pm\] t1 .*(human)' "$EVL")"
fi

# C1: owner 기본값은 COWORK_OWNER → 호출 팬 이름 → pm
echo impl-me > "$COWORK_STATE_DIR/fake-name"
env -u COWORK_OWNER HERDR_PANE_ID=p7 "$BIN/agent-dispatch" impl-q "$order" "$SB/out/o1.md" 30 요지 >/dev/null 2>&1
check "owner 기본값이 호출 팬 이름" impl-me "$(tail -1 "$LEDGER" | cut -f3)"
COWORK_OWNER=pm HERDR_PANE_ID=p7 "$BIN/agent-dispatch" impl-q "$order" "$SB/out/o2.md" 30 요지 >/dev/null 2>&1
check "COWORK_OWNER 가 팬 이름보다 우선" pm "$(tail -1 "$LEDGER" | cut -f3)"
rm -f "$COWORK_STATE_DIR/fake-name"
env -u COWORK_OWNER HERDR_PANE_ID=p7 "$BIN/agent-dispatch" impl-q "$order" "$SB/out/o3.md" 30 요지 >/dev/null 2>&1
check "팬 이름을 못 얻으면 팬 ID" p7 "$(tail -1 "$LEDGER" | cut -f3)"
echo impl-me > "$COWORK_STATE_DIR/fake-name"; row o9 "$now" impl-me impl-q "$order" "$SB/out/o9.md" "$((now+3600))" open >> "$LEDGER"
env -u COWORK_OWNER HERDR_PANE_ID=p7 "$BIN/agent-dispatch" --cancel o9 "팬 이름이 신원" --target impl-q >/dev/null 2>&1
check "--cancel 신원도 팬 이름" cancelled "$(state_of o9)"
rm -f "$COWORK_STATE_DIR/fake-name"

# 이름 없는 팬: owner 는 팬 ID, 팬 ID 도 없으면 pm + 경고
rm -f "$COWORK_STATE_DIR/fake-name"
env -u COWORK_OWNER HERDR_PANE_ID=w2:p79 "$BIN/agent-dispatch" impl-q "$order" "$SB/out/nn1.md" 30 요지 >/dev/null 2>&1
check "이름 없는 팬의 owner 는 팬 ID" "w2:p79" "$(tail -1 "$LEDGER" | cut -f3)"
err="$(env -u COWORK_OWNER -u HERDR_PANE_ID "$BIN/agent-dispatch" impl-q "$order" "$SB/out/nn2.md" 30 요지 2>&1 >/dev/null)"
check "이름도 팬 ID 도 없으면 pm" pm "$(tail -1 "$LEDGER" | cut -f3)"
check "pm 폴백은 경고" 1 "$(grep -c 'owner=pm 으로 기록됨' <<< "$err")"
nn_id="$(env -u COWORK_OWNER HERDR_PANE_ID=w2:p79 "$BIN/agent-dispatch" impl-q "$order" "$SB/out/nn3.md" 30 요지 2>&1 | sed -n 's/.*(\(.*\)), 산출물.*/\1/p')"
env -u COWORK_OWNER HERDR_PANE_ID=w2:p79 "$BIN/agent-dispatch" --cancel "$nn_id" "팬 ID 신원" --target impl-q >/dev/null 2>&1
check "팬 ID 가 신원이면 자기 지시를 취소" cancelled "$(state_of "$nn_id")"

# CANCEL·SUPERSEDE 사건 끝에 (by <호출자>)
echo impl-me > "$COWORK_STATE_DIR/fake-name"
row b1 "$now" impl-me impl-q "$order" "$SB/out/b1.md" "$((now+3600))" open >> "$LEDGER"
env -u COWORK_OWNER HERDR_PANE_ID=p7 "$BIN/agent-dispatch" --cancel b1 "by 확인" --target impl-q >/dev/null 2>&1
check "CANCEL 사건 끝에 (by 이름)" 1 "$(grep -c 'CANCEL\[impl-me\] b1 .*(by impl-me)$' "$EVL")"
row b2 "$now" impl-me impl-q "$order" "$SB/out/b2.md" "$((now+3600))" open >> "$LEDGER"
env -u COWORK_OWNER HERDR_PANE_ID=p7 "$BIN/agent-dispatch" impl-q "$order" "$SB/out/b2n.md" 30 요지 --supersede b2 >/dev/null 2>&1
check "SUPERSEDE 사건 끝에 (by 이름)" 1 "$(grep -c 'SUPERSEDE\[impl-me\] b2 .*(by impl-me)$' "$EVL")"
rm -f "$COWORK_STATE_DIR/fake-name"
row b3 "$now" w2:p79 impl-q "$order" "$SB/out/b3.md" "$((now+3600))" open >> "$LEDGER"
env -u COWORK_OWNER HERDR_PANE_ID=w2:p79 "$BIN/agent-dispatch" --cancel b3 "이름 없음" --target impl-q >/dev/null 2>&1
check "이름이 없으면 (by 팬 ID)" 1 "$(grep -c 'CANCEL\[w2:p79\] b3 .*(by w2:p79)$' "$EVL")"
finish
