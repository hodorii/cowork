#!/usr/bin/env bash
# agent-dispatch: 지시를 보내기 전에 산출물 칸을 검증한다(거부되면 원장에 행이 없고 지시도 안 나간다)
source "$(dirname "$0")/lib.sh"
new_sandbox
mkdir -p "$SB/fakebin" "$SB/out"
cat > "$SB/fakebin/herdr" <<'F'
#!/usr/bin/env bash
case "$1 $2" in
  "agent get") echo '{"result":{"agent":{"agent_status":"working","state_change_seq":1}}}' ;;
  "agent prompt") echo prompt >> "$COWORK_STATE_DIR/prompts.log" ;;
esac
exit 0
F
chmod +x "$SB/fakebin/herdr"; export PATH="$SB/fakebin:$PATH" HERDR_ENV=1
LEDGER="$COWORK_STATE_DIR/ledger.tsv"; PROMPTS="$COWORK_STATE_DIR/prompts.log"
order="$SB/order.md"; echo 지시 > "$order"
rep="$SB/out/20261130-진행-한줄보고.md"; echo "- 10:00 impl-q: 작업" > "$rep"

dispatch() { "$BIN/agent-dispatch" impl-q "$order" "$1" 30 요지 >/dev/null 2>&1; }
rejected() { # 설명 산출물
  dispatch "$2"; rc=$?
  check "$1: 비0 종료" 1 "$([ "$rc" -ne 0 ] && echo 1 || echo 0)"
  check "$1: 원장에 행 없음" 0 "$(lines=$(wc -l < "$LEDGER" 2>/dev/null || echo 0); echo "$lines")"
  check "$1: 지시 안 나감" 0 "$(wc -l < "$PROMPTS" 2>/dev/null || echo 0)"
}
accepted() {
  before="$(wc -l < "$LEDGER" 2>/dev/null || echo 0)"
  dispatch "$2"; rc=$?
  check "$1: 통과" 0 "$rc"
  check "$1: 원장에 1행" "$((before + 1))" "$(wc -l < "$LEDGER")"
}

# T1b: 문구가 산출물 칸에 들어간 지시(11-27 사례)
cd "$SB"
rejected "문구만 적음" "한줄보고"
rejected "부모 폴더 없음" "$SB/nodir/result.md"
rejected "확장자 없음" "$SB/out/result"
rejected "grep 대상 파일 없음" "grep:$SB/out/none.md:끝"
rejected "fix 대상 파일 없음" "fix:$SB/out/none.md:작업로그 끝(impl-q)"
rejected "grep 정규식 컴파일 실패" "grep:$rep:끝[("
rejected "grep 에 ( 만 있음(사례 3)" "grep:$rep:작업로그 끝(impl-q)"
out="$("$BIN/agent-dispatch" impl-q "$order" "grep:$rep:작업로그 끝(impl-q)" 30 요지 2>&1)"
check "거부 메시지가 fix: 를 안내" 1 "$(grep -c 'fix:' <<< "$out")"
rejected "fix 문구 6자 미만" "fix:$rep:끝(a)"

accepted "경로(부모 있고 확장자 있음)" "$SB/out/result.md"
accepted "grep 정규식" "grep:$rep:끝|완료"
accepted "grep 교대 괄호" "grep:$rep:(끝|완료)"
accepted "fix 고정 문자열" "fix:$rep:작업로그 끝(impl-q)"
check "fix 산출물이 원장에 그대로 적힘" 1 "$(grep -c "fix:$rep:작업로그 끝(impl-q)" "$LEDGER")"
finish
