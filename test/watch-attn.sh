#!/usr/bin/env bash
# agent-bus-watch: 보고 줄의 ATTN 판정 — 이상 표식은 잡고, 숫자 0 이 붙은 정상 문구(실패 0·막힘 0)는 잡지 않는다
source "$(dirname "$0")/lib.sh"
source "$(dirname "$0")/watch-helpers.sh"
T_NOART_SEC=99999; T_NOART_GRACE=99999; T_STALL_SEC=99999; T_STALL_GRACE=99999; T_READ=0; T_REMIND=99999

setup impl-q:p1:idle
: > "$LEDGER"
report="$SB/lead/20261130-진행-한줄보고.md"
: > "$report"
start; sleep 2.5
{
  echo "- 10:00 impl-q: 시험 66개 통과, 실패 0, 막힘 0건"
  echo "- 10:01 impl-q: 시험 실패 3건"
  echo "- 10:02 impl-q: 막힘 있음, 사용자 결정 필요"
  echo "- 10:03 impl-q: 실패 0 이지만 확인 필요"
  echo "- 10:04 impl-q: 실패 10건"
} >> "$report"
sleep 4; stop
check "실패 0·막힘 0 줄은 ATTN 이 아님" 0 "$(count 'ATTN\[lead\].*실패 0, 막힘 0건')"
check "실패 3건 은 ATTN" 1 "$(count 'ATTN\[lead\].*실패 3건')"
check "결정 필요는 ATTN" 1 "$(count 'ATTN\[lead\].*막힘 있음')"
check "0 이 붙어도 다른 표식이 있으면 ATTN" 1 "$(count 'ATTN\[lead\].*실패 0 이지만 확인 필요')"
check "실패 10건 은 0 으로 오인하지 않고 ATTN" 1 "$(count 'ATTN\[lead\].*실패 10건')"
finish
