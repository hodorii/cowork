#!/usr/bin/env bash
# agent-ledger-suspects: 정규식 문제로 일치하지 못하는 열린 grep: 행을 읽기 전용으로 뽑는다
source "$(dirname "$0")/lib.sh"
new_sandbox
LEDGER="$COWORK_STATE_DIR/ledger.tsv"
rep="$SB/r1/20261130-진행-한줄보고.md"; echo "- 10:00 impl-q: 작업로그 끝(impl-q) 보고" > "$rep"
now="$(date +%s)"
row() { printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$@"; }
{
  row s1 "$now" pm impl-q o "grep:$rep:작업로그 끝(impl-q)" "$((now+60))" open
  row s2 "$now" pm impl-q o "grep:$rep:(끝|완료)" "$((now+60))" open
  row s3 "$now" pm impl-q o "grep:$rep:작업로그 끝(impl-q)" "$((now+60))" done
  row s4 "$now" pm impl-q o "grep:$rep:[끝:미션]" "$((now+60))" late
  row s5 "$now" pm impl-q o "fix:$rep:작업로그 끝(impl-q)" "$((now+60))" open
  row s6 "$now" pm impl-q o "grep:$rep:없는 문구(impl-q)" "$((now+60))" noart
} > "$LEDGER"
sum0="$(md5sum < "$LEDGER" | cut -d' ' -f1)"
out="$("$BIN/agent-ledger-suspects" 2>&1)"
check "의심 행 s1" 1 "$(grep -c '^s1	' <<< "$out")"
check "의심 행 s4(대괄호 집합)" 1 "$(grep -c '^s4	' <<< "$out")"
check "의심 행 s6" 1 "$(grep -c '^s6	' <<< "$out")"
check "정상 교대 s2 는 제외" 0 "$(grep -c '^s2	' <<< "$out")"
check "끝난 행 s3 는 제외" 0 "$(grep -c '^s3	' <<< "$out")"
check "fix: 행 s5 는 제외" 0 "$(grep -c '^s5	' <<< "$out")"
check "fix: 로 바꾸면 일치하는 행 표시" 1 "$(grep '^s1	' <<< "$out" | grep -c 'fix일치')"
check "문구가 아직 없는 행은 일치 안 함 표시" 1 "$(grep '^s6	' <<< "$out" | grep -c 'fix불일치')"
check "원장은 바뀌지 않음" "$sum0" "$(md5sum < "$LEDGER" | cut -d' ' -f1)"
finish
