# ledger.sh — 원장 행 상태 변경과 사건 한 줄 (SSoT). agent-dispatch 와 agent-report 가 source 한다.
# 쓰는 쪽이 STATE_DIR·LEDGER·LEDGER_LOCK·LOCK_WAIT_SEC 를 정해 둔다.

is_active_state() { case "$1" in open|late|noart|unaccepted) return 0 ;; *) return 1 ;; esac; }

# 원장에서 id 행(진행 중 상태)의 상태를 잠금 안에서 바꾼다. 같은 폴더 임시 파일을 mv 로 바꿔 넣는다.
# required_owner 가 있으면 행의 owner 와 같아야 한다. 성공하면 ROW_OWNER·ROW_TARGET 을 채운다.
# required_target 이 있으면 행의 대상과 같아야 한다(엉뚱한 ID 를 닫는 사고를 줄인다)
# 반환: 0 성공, 1 잠금 실패, 2 진행 중인 행이 없거나 재기록 실패, 3 owner 불일치, 4 대상 불일치
set_ledger_state() { # id 새상태 [required_owner] [required_target]
  local tmp info
  {
    flock -w "$LOCK_WAIT_SEC" 9 || return 1
    info="$(awk -F'\t' -v id="$1" '$1==id && $8 ~ /^(open|late|noart|unaccepted)$/ {print $3 "\t" $4; exit}' "$LEDGER" 2>/dev/null)"
    [ -n "$info" ] || return 2
    ROW_OWNER="${info%%$'\t'*}"; ROW_TARGET="${info#*$'\t'}"
    if [ -n "${3:-}" ] && [ "$ROW_OWNER" != "$3" ]; then return 3; fi
    if [ -n "${4:-}" ] && [ "$ROW_TARGET" != "$4" ]; then return 4; fi
    tmp="$(mktemp "$STATE_DIR/.ledger.XXXXXX")"
    if awk -F'\t' -v OFS='\t' -v id="$1" -v to="$2" '$1==id && $8 ~ /^(open|late|noart|unaccepted)$/ {$8=to} {print}' "$LEDGER" > "$tmp" && [ -s "$tmp" ]; then
      chmod --reference="$LEDGER" "$tmp"; mv -f "$tmp" "$LEDGER"
    else rm -f "$tmp"; return 2; fi
  } 9>"$LEDGER_LOCK"
}
emit_event() { printf '%s %s\n' "$(date '+%m-%d %H:%M:%S')" "$*" >> "$STATE_DIR/events.log"; }
