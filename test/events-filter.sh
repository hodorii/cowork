#!/usr/bin/env bash
# agent-events 기본 필터: 읽는 이의 [이름] 태그가 붙은 사건 + 태그 없는 사건. GONE·BLOCKED 는 언제나 보인다
source "$(dirname "$0")/lib.sh"
EV="$BIN/agent-events"
new_sandbox
LOG="$COWORK_STATE_DIR/events.log"
timeout 2 "$EV" pm --merged --next >/dev/null   # 읽은 자리 만들기
timeout 2 "$EV" review-ncp-lead --next >/dev/null; timeout 2 "$EV" review-adv-lead --next >/dev/null
{
  echo "11-30 10:00:00 NOART[pm] a1 impl-q 멈췄는데 산출물 없음"
  echo "11-30 10:00:01 NOART[review-ncp-lead] a2 impl-r 멈췄는데 산출물 없음"
  echo "11-30 10:00:02 OVERDUE[review-adv-lead] a3 impl-s 기한 초과"
  echo "11-30 10:00:03 BLOCKED impl-t 승인·질문 대기"
  echo "11-30 10:00:04 GONE impl-u (p9) 에이전트가 사라짐"
  echo "11-30 10:00:05 ERROR 원장 재기록 실패"
  echo "11-30 10:00:06 STALL review-ncp-lead 하위 보고 2줄을 읽지 않고 멈춰 있음"
  echo "11-30 10:00:07 GONE[review-ncp-lead] impl-v (p8) 태그가 붙어도 소멸은 보인다"
  echo "11-30 10:00:08 CANCEL[pm] a4 impl-q 사유"
  echo "11-30 10:00:10 NOART[nobody-reads] a5 impl-w 읽는 이 없는 태그"
  echo "11-30 10:00:11 NOART[w2:p79] a6 impl-w 이름 없는 팬이 낸 지시"
  echo "11-30 10:00:09 ATTN[review-ncp-lead] - 10:00 impl-r: 결정 필요"
} >> "$LOG"
out="$(timeout 5 "$EV" pm --merged --next)"
check "내 태그 사건은 보인다" 1 "$(grep -c 'NOART\[pm\] a1' <<< "$out")"
check "내 CANCEL 도 보인다" 1 "$(grep -c 'CANCEL\[pm\]' <<< "$out")"
check "남의 태그 NOART 는 안 보인다" 0 "$(grep -c 'NOART\[review-ncp-lead\]' <<< "$out")"
check "남의 태그 OVERDUE 는 안 보인다" 0 "$(grep -c 'OVERDUE\[review-adv-lead\]' <<< "$out")"
check "남의 ATTN 은 안 보인다(보고 줄은 --merged 가 따로 보여 준다)" 0 "$(grep -c 'ATTN\[review-ncp-lead\]' <<< "$out")"
check "읽는 이가 없는 태그(offset 파일 없음)는 모두에게 보인다" 1 "$(grep -c 'NOART\[nobody-reads\]' <<< "$out")"
check "팬 ID 태그(읽는 이가 없음)는 모두에게 보인다" 1 "$(grep -c 'NOART\[w2:p79\]' <<< "$out")"
check "BLOCKED 는 보인다" 1 "$(grep -c 'BLOCKED impl-t' <<< "$out")"
check "GONE 은 보인다" 1 "$(grep -c 'GONE impl-u' <<< "$out")"
check "태그가 붙은 GONE 도 보인다" 1 "$(grep -c 'GONE\[review-ncp-lead\]' <<< "$out")"
check "ERROR 는 보인다" 1 "$(grep -c 'ERROR 원장' <<< "$out")"
check "태그 없는 STALL 은 보인다" 1 "$(grep -c 'STALL review-ncp-lead' <<< "$out")"

# 총괄이 하위 팬 사건을 보려면 --filter 로 명시한다
timeout 2 "$EV" lead2 --next >/dev/null
echo "11-30 10:01:00 NOART[review-ncp-lead] b1 impl-r 산출물 없음" >> "$LOG"
echo "11-30 10:01:01 NOART[pm] b2 impl-q 산출물 없음" >> "$LOG"
out="$(timeout 5 "$EV" lead2 --filter 'NOART\[review-ncp-lead\]' --next)"
check "--filter 는 기본 필터를 대체한다" 1 "$(grep -c 'b1 impl-r' <<< "$out")"
check "--filter 밖은 안 나온다" 0 "$(grep -c 'b2 impl-q' <<< "$out")"
out="$(timeout 5 "$EV" lead3 --filter . --next 2>&1 || true)"
# 보고함 줄(--merged)은 읽는 이와 무관하게 보인다
timeout 2 "$EV" pm --merged --next >/dev/null
echo "- 10:10 impl-x: 작업 끝" >> "$SB/r1/20261130-진행-한줄보고.md"
out="$(timeout 5 "$EV" pm --merged --next)"
check "보고함 줄은 필터와 무관하게 보인다" 1 "$(grep -c 'impl-x: 작업 끝' <<< "$out")"

# 읽는 이 없는 태그의 판단: offset 파일이 있어도 1시간 넘게 안 바뀌었으면 읽는 이가 없는 것으로 본다
timeout 2 "$EV" ghost --next >/dev/null
echo "11-30 11:00:00 NOART[ghost] g1 impl-w 읽는 이가 있는 태그" >> "$LOG"
out="$(timeout 5 "$EV" pm --next)"
check "최근에 읽은 이(offset 1시간 안)의 태그는 남에게 안 보임" 0 "$(grep -c 'NOART\[ghost\]' <<< "$out")"
touch -d '2 hours ago' "$COWORK_STATE_DIR/offset.ghost"
echo "11-30 11:00:01 NOART[ghost] g2 impl-w 읽는 이가 사라진 태그" >> "$LOG"
out="$(timeout 5 "$EV" pm --next)"
check "1시간 넘게 안 읽은 이의 태그는 모두에게 보임" 1 "$(grep -c 'NOART\[ghost\] g2' <<< "$out")"

# 읽는 이 판단은 태그별로 한 번만 stat 한다(같은 태그 사건이 여러 줄이어도)
mkdir -p "$SB/fakestat"
cat > "$SB/fakestat/stat" <<'F'
#!/usr/bin/env bash
case "$*" in *offset.ghost2*) echo x >> "$COWORK_STATE_DIR/stat.log" ;; esac
exec /usr/bin/stat "$@"
F
chmod +x "$SB/fakestat/stat"
timeout 2 "$EV" pm --next >/dev/null
for i in 1 2 3 4 5; do echo "11-30 12:00:0$i NOART[ghost2] h$i impl-w 읽는 이 없는 태그" >> "$LOG"; done
out="$(PATH="$SB/fakestat:$PATH" timeout 5 "$EV" pm --next)"
check "읽는 이 없는 태그 사건이 모두 보인다" 5 "$(grep -c 'NOART\[ghost2\]' <<< "$out")"
check "태그별로 stat 한 번" 1 "$(wc -l < "$COWORK_STATE_DIR/stat.log")"
finish
