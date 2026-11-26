#!/usr/bin/env bash
# agent-report longrun / longrun-done 시험
source "$(dirname "$0")/lib.sh"
new_sandbox
TSV="$COWORK_STATE_DIR/longrun.tsv"
export COWORK_AGENT_NAME=impl-mig
"$BIN/agent-report" longrun migrate --file /tmp/mig.log --every 10; check "등록 성공" 0 $?
check "한 행" 1 "$(wc -l < "$TSV")"
check "열 7개" 7 "$(awk -F'\t' 'NR==1{print NF}' "$TSV")"
check "owner" impl-mig "$(cut -f3 "$TSV")"
check "라벨" migrate "$(cut -f4 "$TSV")"
check "파일" /tmp/mig.log "$(cut -f5 "$TSV")"
check "간격은 초" 600 "$(cut -f6 "$TSV")"
check "active" active "$(cut -f7 "$TSV")"
"$BIN/agent-report" longrun migrate --file /tmp/mig2.log --every 5 >/dev/null
check "같은 라벨은 갱신(행 수 그대로)" 1 "$(wc -l < "$TSV")"
check "갱신된 파일" /tmp/mig2.log "$(cut -f5 "$TSV")"
"$BIN/agent-report" longrun other --file /tmp/o.log --every 1 --name impl-b >/dev/null
check "다른 라벨은 추가" 2 "$(wc -l < "$TSV")"
check "--name 반영" impl-b "$(awk -F'\t' '$4=="other"{print $3}' "$TSV")"
"$BIN/agent-report" longrun-done migrate >/dev/null; check "해제 성공" 0 $?
check "해제는 done" done "$(awk -F'\t' '$4=="migrate"{print $7}' "$TSV")"
check "다른 행은 그대로" active "$(awk -F'\t' '$4=="other"{print $7}' "$TSV")"
"$BIN/agent-report" longrun migrate --file /tmp/m.log --every 3 >/dev/null
check "done 뒤 재등록은 다시 active" active "$(awk -F'\t' '$4=="migrate"{print $7}' "$TSV")"
"$BIN/agent-report" longrun x --every 5 >/dev/null 2>&1; check "--file 없으면 실패" 2 $?
"$BIN/agent-report" longrun x --file /tmp/x >/dev/null 2>&1; check "--every 없으면 실패" 2 $?
"$BIN/agent-report" longrun x --file /tmp/x --every 0 >/dev/null 2>&1; check "--every 0 실패" 2 $?
"$BIN/agent-report" longrun x --file /tmp/x --every abc >/dev/null 2>&1; check "--every 숫자 아님 실패" 2 $?
"$BIN/agent-report" longrun >/dev/null 2>&1; check "라벨 없으면 실패" 2 $?
"$BIN/agent-report" longrun-done >/dev/null 2>&1; check "해제 라벨 없으면 실패" 2 $?
"$BIN/agent-report" longrun-done nonexist >/dev/null 2>&1; check "없는 라벨 해제는 실패" 4 $?
unset COWORK_AGENT_NAME HERDR_PANE_ID HERDR_ENV
"$BIN/agent-report" longrun y --file /tmp/y --every 5 >/dev/null 2>&1; check "이름 모르면 실패" 3 $?
check "기존 blocked 사용법 유지" 0 "$("$BIN/agent-report" blocked z --name impl-z >/dev/null; echo $?)"
finish
