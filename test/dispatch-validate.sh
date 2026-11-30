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
echo "- 09:00 impl-q 어제 정리 끝 보고" >> "$rep"
echo "- 09:30 lead: 곧 'impl-q 복창 문구 끝' 이라 쓸 것" >> "$rep"
rejected "지시 전부터 같은 줄이 있음" "fix:$rep:impl-q 어제 정리 끝 보고"
rejected "줄 어디든 대상 이름이 있으면 지시 전 줄" "fix:$rep:impl-q 복창 문구 끝"
accepted "교대 괄호 1" "grep:$rep:굿어스 답글 전송 (결과|막힘)"
accepted "교대 괄호 2" "grep:$rep:impl-siren-rebase: .*(단계 2|빌드|시험).*(끝|완료|실패)"
accepted "교대 괄호 3" "grep:$rep:통합 스택 내림 (끝|보류)"
accepted "교대 괄호 4" "grep:$rep:프론트 검증 (끝|완료|막힘) 보고"
rejected "교대와 별개의 괄호 그룹" "grep:$rep:작업로그(impl-q)|막힘"
rejected "교대 옆의 괄호 그룹" "grep:$rep:(끝|완료) 보고(impl-q)"
rejected "산출물에 탭" "$(printf 'fix:%s:탭이\t들어간 문구 끝' "$rep")"
rejected "산출물에 줄바꿈" "$(printf 'fix:%s:줄이\n바뀐 문구 끝' "$rep")"
cd "$SB"; accepted "상대 경로 파일" "fix:out/20261130-진행-한줄보고.md:impl-q 상대경로 문구 끝"
check "상대 경로는 절대 경로로 기록" 1 "$(grep -c "fix:$SB/out/20261130-진행-한줄보고.md:impl-q 상대경로 문구 끝" "$LEDGER")"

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

# 3차 검토 보완
rejected "fix 문구에 대상 이름이 없음" "fix:$rep:이름 없는 문구 끝남"
accepted "fix 문구에 대상 이름이 있음" "fix:$rep:impl-q 이름 있는 문구 끝남"
rejected "이웃 이름(impl-qq)은 대상 이름이 아님" "fix:$rep:impl-qq 이웃 문구 끝남"
out="$("$BIN/agent-dispatch" impl-q "$order" "fix:$rep:이름 없는 문구 끝남" 30 요지 2>&1)"; rc=$?
check "이름 없는 문구는 종료 코드 5" 5 "$rc"
check "거부 메시지가 <대상> <문구> 꼴을 안내" 1 "$(grep -c 'fix:<파일>:<대상> <문구>' <<< "$out")"
echo "결과 문구 이름 없음 끝남" > "$SB/out/result-notes.md"
accepted "결과 파일은 대상 이름 면제" "fix:$SB/out/result-notes.md:이름 없는 결과 문구 끝남"
rows0="$(wc -l < "$LEDGER")"
"$BIN/agent-dispatch" w9:p60 "$order" "fix:$rep:팬 ID 대상 문구 끝남" 30 요지 >/dev/null 2>&1
check "팬 ID 대상은 이름 조건 면제" "$((rows0 + 1))" "$(wc -l < "$LEDGER")"
# 지시 전 줄이 같은 폴더의 다른 날짜 보고함에 있어도 거부
echo "- 09:00 impl-q 다른날 문구 끝남" > "$SB/out/20261129-진행-한줄보고.md"
rejected "다른 날짜 보고함의 지시 전 줄" "fix:$rep:impl-q 다른날 문구 끝남"
# 오늘 보고함이 아직 없어도(날짜 바뀐 직후) 보고함 꼴 경로는 거부하지 않는다
accepted "아직 없는 오늘 보고함(grep)" "grep:$SB/out/20261201-진행-한줄보고.md:내일 문구 끝남"
accepted "아직 없는 오늘 보고함(fix)" "fix:$SB/out/20261201-진행-한줄보고.md:impl-q 내일 문구 끝남"
rejected "폴더가 없는 보고함 꼴 경로" "fix:$SB/nodir/20261201-진행-한줄보고.md:impl-q 내일 문구 끝남"
# 백슬래시가 든 문구는 그대로 비교한다(awk -v 이스케이프 해석 없음)
echo '- 10:00 impl-q C:\temp\new 경로 끝남' >> "$rep"
rejected "백슬래시 문구가 지시 전 줄과 같음" 'fix:'"$rep"':impl-q C:\temp\new 경로 끝남'
accepted "백슬래시 문구가 지시 전 줄에 없음" 'fix:'"$rep"':impl-q C:\temp\other 경로 끝남'
# 원장 재기록이 실패해도 원장을 덮어쓰지 않는다
mkdir -p "$SB/awkfail"
cat > "$SB/awkfail/awk" <<'F'
#!/bin/sh
case "$*" in *'$1!=id'*) exit 1 ;; esac
exec /usr/bin/awk "$@"
F
chmod +x "$SB/awkfail/awk"
touch "$COWORK_STATE_DIR/prompt-fail"; rows0="$(wc -l < "$LEDGER")"; sum0="$(md5sum < "$LEDGER" | cut -d' ' -f1)"
PATH="$SB/awkfail:$PATH" "$BIN/agent-dispatch" impl-q "$order" "$SB/out/awkfail.md" 30 요지 >/dev/null 2>&1
check "awk 실패 때 원장 행이 사라지지 않음(예약 행만 남음)" "$((rows0 + 1))" "$(wc -l < "$LEDGER")"
rm -f "$COWORK_STATE_DIR/prompt-fail"

# 4차 검토: 이름 밖 문구, 제어 문자, 빈 owner
rejected "이름만 있는 fix 문구" "fix:$rep:impl-q"
rejected "이름 + 한 글자" "fix:$rep:impl-q 끝"
rejected "이름 + 공백 + 짧은 문구" "fix:$rep:impl-q   끝남 ok"
accepted "이름 + 충분한 문구" "fix:$rep:impl-q 충분히 긴 문구 끝남"
rejected "제어 문자(\\037)" "$(printf 'fix:%s:impl-q 제어\037문자 문구 끝남' "$rep")"
rejected "제어 문자(\\033)" "$(printf 'fix:%s:impl-q 제어\033문자 문구 끝남' "$rep")"
r0="$(wc -l < "$LEDGER")"
"$BIN/agent-dispatch" impl-q "$order" "$SB/out/o1.md" 30 요지 --owner "" >/dev/null 2>&1; check "빈 owner 거부" 5 "$?"
check "빈 owner 는 행 안 만듦" "$r0" "$(wc -l < "$LEDGER")"
finish
