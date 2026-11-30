#!/usr/bin/env bash
# agent-dispatch: 지시를 보내기 전에 산출물 칸을 검증한다(거부되면 원장에 행이 없고 지시도 안 나간다)
source "$(dirname "$0")/lib.sh"
new_sandbox
mkdir -p "$SB/fakebin" "$SB/out"
cat > "$SB/fakebin/herdr" <<'F'
#!/usr/bin/env bash
case "$1 $2" in
  "agent get") echo '{"result":{"agent":{"agent_status":"working","state_change_seq":1}}}' ;;
  "agent prompt") [ -e "$COWORK_STATE_DIR/prompt-fail" ] && exit 1; echo prompt >> "$COWORK_STATE_DIR/prompts.log" ;;
esac
exit 0
F
chmod +x "$SB/fakebin/herdr"; export PATH="$SB/fakebin:$PATH" HERDR_ENV=1
LEDGER="$COWORK_STATE_DIR/ledger.tsv"; PROMPTS="$COWORK_STATE_DIR/prompts.log"
: > "$LEDGER"; : > "$PROMPTS"
order="$SB/order.md"; echo 지시 > "$order"
rep="$SB/out/20261130-진행-한줄보고.md"; echo "- 10:00 impl-q: 작업" > "$rep"

dispatch() { "$BIN/agent-dispatch" impl-q "$order" "$1" 30 요지 >/dev/null 2>&1; }
rejected() { # 설명 산출물
  rows0="$(wc -l < "$LEDGER")"; sent0="$(wc -l < "$PROMPTS")"
  dispatch "$2"; rc=$?
  check "$1: 비0 종료" 1 "$([ "$rc" -ne 0 ] && echo 1 || echo 0)"
  check "$1: 원장에 행 없음" "$rows0" "$(wc -l < "$LEDGER")"
  check "$1: 지시 안 나감" "$sent0" "$(wc -l < "$PROMPTS")"
}
accepted() {
  before="$(wc -l < "$LEDGER")"
  dispatch "$2"; rc=$?
  check "$1: 통과" 0 "$rc"
  check "$1: 원장에 1행" "$((before + 1))" "$(wc -l < "$LEDGER")"
  check "$1: 접수 뒤 상태는 open" open "$(tail -1 "$LEDGER" | cut -f8)"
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

# 검토 보완: 지시 전부터 있던 완료 줄, 괄호 그룹, 제어 문자, 상대 경로
echo "- 09:00 impl-q: 어제 정리 끝 보고" >> "$rep"
echo "- 09:30 lead: impl-q 가 곧 '복창만 된 문구 끝' 이라 쓸 것" >> "$rep"
rejected "지시 전부터 같은 줄이 있음" "fix:$rep:어제 정리 끝 보고"
rejected "줄 어디든 대상 이름이 있으면 지시 전 줄" "fix:$rep:복창만 된 문구 끝"
accepted "교대 괄호 1" "grep:$rep:굿어스 답글 전송 (결과|막힘)"
accepted "교대 괄호 2" "grep:$rep:impl-siren-rebase: .*(단계 2|빌드|시험).*(끝|완료|실패)"
accepted "교대 괄호 3" "grep:$rep:통합 스택 내림 (끝|보류)"
accepted "교대 괄호 4" "grep:$rep:프론트 검증 (끝|완료|막힘) 보고"
rejected "교대와 별개의 괄호 그룹" "grep:$rep:작업로그(impl-q)|막힘"
rejected "교대 옆의 괄호 그룹" "grep:$rep:(끝|완료) 보고(impl-q)"
rejected "산출물에 탭" "$(printf 'fix:%s:탭이\t들어간 문구 끝' "$rep")"
rejected "산출물에 줄바꿈" "$(printf 'fix:%s:줄이\n바뀐 문구 끝' "$rep")"
cd "$SB"; accepted "상대 경로 파일" "fix:out/20261130-진행-한줄보고.md:상대경로 문구 끝"
check "상대 경로는 절대 경로로 기록" 1 "$(grep -c "fix:$SB/out/20261130-진행-한줄보고.md:상대경로 문구 끝" "$LEDGER")"

# 잠금을 못 얻으면 지시를 보내지 않거나, 보냈다면 원장에 행이 있어야 한다
: > "$PROMPTS"; rows_before="$(wc -l < "$LEDGER")"
flock "$COWORK_STATE_DIR/ledger.lock" sleep 6 & holder=$!
sleep 0.5
COWORK_LOCK_WAIT_SEC=1 "$BIN/agent-dispatch" impl-q "$order" "$SB/out/lockfail.md" 30 요지 >/dev/null 2>&1; rc=$?
sent="$(wc -l < "$PROMPTS")"; rows_after="$(wc -l < "$LEDGER")"
check "잠금 실패: 비0 종료" 1 "$([ "$rc" -ne 0 ] && echo 1 || echo 0)"
check "잠금 실패: 지시 안 나가거나 행이 있다" 1 "$([ "$sent" -eq 0 ] || [ "$rows_after" -gt "$rows_before" ] && echo 1 || echo 0)"
wait "$holder" 2>/dev/null

# 검토 2차 보완
rejected "대괄호 문자 집합" "grep:$rep:[끝:미션자산]"
accepted "이스케이프한 리터럴 대괄호" "grep:$rep:\\[끝\\] 보고 완료"
accepted "범위 대괄호" "grep:$rep:단계 [0-9]+ 끝남"
accepted "한 글자 리터럴 괄호 집합" "grep:$rep:함수 [(] 호출 끝"
accepted "이스케이프한 리터럴 괄호" "grep:$rep:호출 \\(a\\) 끝남"
rejected "문구가 경로로 통과(점 포함)" "v1.2 작업 끝남"
accepted "알려진 확장자의 상대 경로" "report-result.md"
r0="$(wc -l < "$LEDGER")"
"$BIN/agent-dispatch" "$(printf 'impl-q\tx')" "$order" "$SB/out/t1.md" 30 요지 >/dev/null 2>&1; check "대상 이름에 탭: 거부" 1 "$([ $? -ne 0 ] && echo 1 || echo 0)"
"$BIN/agent-dispatch" impl-q "$order" "$SB/out/t2.md" 30 요지 --owner "$(printf 'a\tb')" >/dev/null 2>&1; check "owner 에 탭: 거부" 1 "$([ $? -ne 0 ] && echo 1 || echo 0)"
cp "$order" "$SB/order	tab.md"; "$BIN/agent-dispatch" impl-q "$SB/order	tab.md" "$SB/out/t3.md" 30 요지 >/dev/null 2>&1; check "지시서 경로에 탭: 거부" 1 "$([ $? -ne 0 ] && echo 1 || echo 0)"
check "탭 거부는 행 안 만듦" "$r0" "$(wc -l < "$LEDGER")"
# C2: 전송 실패면 예약 행을 지운다
touch "$COWORK_STATE_DIR/prompt-fail"
rows0="$(wc -l < "$LEDGER")"
"$BIN/agent-dispatch" impl-q "$order" "$SB/out/pf.md" 30 요지 >/dev/null 2>&1; rc=$?
check "전송 실패: 비0 종료" 1 "$([ "$rc" -ne 0 ] && echo 1 || echo 0)"
check "전송 실패: 예약 행이 남지 않음" "$rows0" "$(wc -l < "$LEDGER")"
rm -f "$COWORK_STATE_DIR/prompt-fail"
finish
