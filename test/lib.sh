# 시험 공용: 격리된 상태 폴더와 통과·실패 집계
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="$ROOT/bin"
PASS=0; FAIL=0
new_sandbox() {
  SB="$(mktemp -d)"
  export COWORK_STATE_DIR="$SB/state" COWORK_POLL_SEC=1 COWORK_WATCH_PATTERN='.'
  export COWORK_REPORT_DIRS="$SB/r1:$SB/r2"
  # 확인 중 유예·화면 읽기 제한은 시험에서 기본 끈다(유예를 보는 시험이 따로 켠다)
  export COWORK_NOART_GRACE_SEC=0 COWORK_STALL_GRACE_SEC=0 COWORK_SCREEN_READ_SEC=0 COWORK_REMIND_SEC=99999
  mkdir -p "$SB/state" "$SB/r1" "$SB/r2"; : > "$SB/state/events.log"
}
check() { # 설명 기대 실제
  if [ "$2" = "$3" ]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); printf 'FAIL %s\n  기대: %s\n  실제: %s\n' "$1" "$2" "$3"; fi
}
finish() { echo "통과 $PASS 실패 $FAIL"; [ "$FAIL" -eq 0 ]; }
