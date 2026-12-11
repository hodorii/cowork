#!/usr/bin/env bash
# agent-report done <ID> "<한 줄>": 보고함에 끝 표식 줄을 쓰고 원장을 닫는다 / agent-dispatch 산출물 인자 생략·완료 안내
source "$(dirname "$0")/lib.sh"
new_sandbox
mkdir -p "$SB/fakebin" "$SB/repo/ops/agent-bus/pm/inbox" "$SB/repo/ops/agent-bus/impl-q/inbox"
cat > "$SB/fakebin/herdr" <<'F'
#!/usr/bin/env bash
case "$1 $2" in
  "agent get") echo '{"result":{"agent":{"agent_status":"working","state_change_seq":1}}}' ;;
  "agent prompt") echo "$*" >> "$COWORK_STATE_DIR/prompts.log" ;;
esac
exit 0
F
chmod +x "$SB/fakebin/herdr"; export PATH="$SB/fakebin:$PATH" HERDR_ENV=1 COWORK_OWNER=pm
LEDGER="$COWORK_STATE_DIR/ledger.tsv"; PROMPTS="$COWORK_STATE_DIR/prompts.log"; EVENTS="$COWORK_STATE_DIR/events.log"
: > "$LEDGER"; : > "$PROMPTS"
order="$SB/repo/ops/agent-bus/impl-q/inbox/지시.md"; echo 지시 > "$order"
report="$SB/repo/ops/agent-bus/pm/inbox/20261130-진행-한줄보고.md"; echo "- 09:00 pm: 시작" > "$report"

# 산출물 인자 생략: 대상 지시서 기한 요지
"$BIN/agent-dispatch" impl-q "$order" 30 요지 >/dev/null 2>&1; check "산출물 생략 지시 통과" 0 $?
id="$(tail -1 "$LEDGER" | cut -f1)"
check "산출물 칸은 - 로 기록" "-" "$(tail -1 "$LEDGER" | cut -f6)"
check "프롬프트에 done 안내" 1 "$(grep -cF "agent-report done $id" "$PROMPTS")"
# 예전 5인자 형태도 그대로
"$BIN/agent-dispatch" impl-q "$order" "$SB/out.md" 30 요지 >/dev/null 2>&1; check "5인자 형태 유지" 0 $?
old_id="$(tail -1 "$LEDGER" | cut -f1)"

# done: 대상이 아닌 이름은 거부
COWORK_AGENT_NAME=other "$BIN/agent-report" done "$id" "끝냄" >/dev/null 2>&1; check "대상이 아니면 거부" 4 $?
check "거부하면 원장 그대로" open "$(awk -F'\t' -v i="$id" '$1==i{print $8}' "$LEDGER")"
# done: 정상
COWORK_AGENT_NAME=impl-q "$BIN/agent-report" done "$id" "시험 66개 통과 완료" >/dev/null 2>&1; check "done 성공" 0 $?
check "원장이 닫힘" done "$(awk -F'\t' -v i="$id" '$1==i{print $8}' "$LEDGER")"
check "보고함에 표식 줄" 1 "$(grep -cE "impl-q: 시험 66개 통과 완료 \[끝:$id\]$" "$report")"
check "DONE 사건" 1 "$(grep -c "DONE\[pm\] $id impl-q" "$EVENTS")"
COWORK_AGENT_NAME=impl-q "$BIN/agent-report" done "$id" "다시" >/dev/null 2>&1; check "이미 닫힌 ID 는 거부" 4 $?
check "다른 행은 그대로 open" open "$(awk -F'\t' -v i="$old_id" '$1==i{print $8}' "$LEDGER")"
# 제어 문자·빈 문구 거부
COWORK_AGENT_NAME=impl-q "$BIN/agent-report" done "$old_id" "" >/dev/null 2>&1; check "빈 문구 거부" 2 $?
finish
