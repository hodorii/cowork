# 감시 시험 공용: 가짜 herdr(agents.conf·status.<이름>·gone.<이름>·screen.<이름>), 원장 행, 시작·정지
# 쓰는 시험이 source 한다. T_* 변수가 유예·간격을 정한다
fake_herdr() { # $SB 준비 뒤 호출
  mkdir -p "$SB/fakebin"
  cat > "$SB/fakebin/herdr" <<'F'
#!/usr/bin/env bash
D="$COWORK_STATE_DIR"
case "$1 $2" in
  "agent list")
    printf '{"result":{"agents":['; first=1
    while IFS=: read -r n p st; do
      [ -n "$n" ] || continue; [ -e "$D/gone.$n" ] && continue
      [ -s "$D/status.$n" ] && st="$(cat "$D/status.$n")"
      [ "$first" = 1 ] || printf ','; first=0
      printf '{"name":"%s","pane_id":"%s","agent_status":"%s"}' "$n" "$p" "$st"
    done < "$D/agents.conf"
    printf ']}}\n' ;;
  "agent read") echo "$3" >> "$D/reads.log"; cat "$D/screen.$3" 2>/dev/null ;;
esac
exit 0
F
  chmod +x "$SB/fakebin/herdr"; export PATH="$SB/fakebin:$PATH"
}
row() { printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$@"; }
count() { grep -cE "$1" "$EV"; }
setup() { new_sandbox; export COWORK_NOART_SEC="$T_NOART_SEC" COWORK_NOART_GRACE_SEC="$T_NOART_GRACE" COWORK_STALL_SEC="$T_STALL_SEC" COWORK_STALL_GRACE_SEC="$T_STALL_GRACE" COWORK_SCREEN_READ_SEC="$T_READ" COWORK_REMIND_SEC="$T_REMIND"; mkdir -p "$SB/lead"; EV="$COWORK_STATE_DIR/events.log"; LEDGER="$COWORK_STATE_DIR/ledger.tsv"; now="$(date +%s)"
  printf '%s\n' "$@" > "$COWORK_STATE_DIR/agents.conf"; fake_herdr; }
state_of() { awk -F'\t' -v i="$1" '$1==i{print $8}' "$LEDGER"; }
start() { export COWORK_SG_SAVE_SEC="${T_SG_SAVE:-60}" COWORK_NOART_SEC="$T_NOART_SEC" COWORK_NOART_GRACE_SEC="$T_NOART_GRACE" COWORK_STALL_SEC="$T_STALL_SEC" COWORK_STALL_GRACE_SEC="$T_STALL_GRACE" COWORK_SCREEN_READ_SEC="$T_READ" COWORK_REMIND_SEC="$T_REMIND"; "$BIN/agent-bus-watch" --lead lead="$SB/lead" --interval 1 & WP=$!; }
stop() { kill "$WP" 2>/dev/null; wait "$WP" 2>/dev/null; }
