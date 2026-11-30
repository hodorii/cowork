# report-line.sh — 한줄보고 줄 판정 (SSoT). agent-bus-watch 와 agent-dispatch 가 source 한다.

# 대상 이름이 단어 경계(앞뒤가 이름 문자 [a-z0-9_-] 가 아님)로 들어 있는지 보는 awk 함수. 판정 awk 들이 공유한다
_REPORT_AWK_HAS_NAME='
function has_name(s, t,   off, i, pos, b, a) {
  off = 0
  while ((i = index(substr(s, off + 1), t)) > 0) {
    pos = off + i; b = (pos == 1) ? "" : substr(s, pos - 1, 1); a = substr(s, pos + length(t), 1)
    if ((b == "" || b !~ /[a-z0-9_-]/) && (a == "" || a !~ /[a-z0-9_-]/)) return 1
    off = pos
  }
  return 0
}'

# 문구에서 대상 이름과 공백을 뺀 나머지가 6자 이상이면 0(이름만 있거나 이름+한 글자는 다른 줄과 겹친다)
report_phrase_is_specific() { # 문구 대상
  local core="${1//"$2"/}"; core="${core//[[:space:]]/}"
  [ "${#core}" -ge 6 ]
}

# 대상이 팬 ID(w1:p60 꼴)면 0
report_is_pane_id() { [[ "$1" =~ ^(w[0-9A-Za-z]*:)?p[0-9]+$ ]]; }

# 팬 ID 대상이거나 보고함이 아닌 결과 파일이면 대상 이름 조건을 면제한다
report_is_name_exempt() { # 파일 대상
  case "$1" in *-진행-한줄보고.md) ;; *) return 0 ;; esac
  report_is_pane_id "$2"
}

# 문구(텍스트)에 대상 이름이 단어 경계로 들어 있으면 0
report_text_has_name() { # 텍스트 대상
  REPORT_S="$1" REPORT_T="$2" awk "$_REPORT_AWK_HAS_NAME"' BEGIN { exit !has_name(ENVIRON["REPORT_S"], ENVIRON["REPORT_T"]) }'
}

# 고정 문자열 문구가 든 줄이 있고(대상 이름이 줄 어디든 있거나 면제) 있으면 0. 파이프 없이 awk 한 번(SIGPIPE 방지).
# 문구는 ENVIRON 으로 넘겨 백슬래시를 해석하지 않는다
report_has_phrase_line() { # 파일 문구 대상
  local need_name=1; report_is_name_exempt "$1" "$3" && need_name=0
  REPORT_P="$2" REPORT_T="$3" awk -v need="$need_name" "$_REPORT_AWK_HAS_NAME"'
    BEGIN { p = ENVIRON["REPORT_P"]; t = ENVIRON["REPORT_T"] }
    index($0, p) && (!need || has_name($0, t)) { f = 1; exit }
    END { exit !f }' "$1" 2>/dev/null
}

# 보고함은 날짜별 파일이 함께 쓰이므로 같은 폴더의 보고함 파일을 모두 본다
report_files_of() { # 지정 파일
  case "$1" in
    *-진행-한줄보고.md) local f; for f in "$(dirname "$1")"/*-진행-한줄보고.md; do [ -f "$f" ] && printf '%s\n' "$f"; done ;;
    *) printf '%s\n' "$1" ;;
  esac
}

# 정규식 안에 여러 글자 문자 집합이나 | 없는 괄호 그룹이 있으면 0(문구를 그대로 찾으려던 것일 가능성이 높다).
# 이유를 표준 출력에 "set:<내용>" 또는 "group" 으로 낸다. 교대((끝|완료))·범위·클래스·한 글자 집합은 정상으로 본다
report_regex_ambiguity() { # 정규식
  local rest="${1//\\?/}" set inner set_re='\[\^?[^]]+\]' group_re='\([^|()]*\)' range_re='.-.'
  while [[ "$rest" =~ $set_re ]]; do
    set="${BASH_REMATCH[0]}"; inner="${set:1:${#set}-2}"; inner="${inner#^}"
    if [ "${#inner}" -ge 2 ] && [[ "$inner" != *"[:"* ]] && ! [[ "$inner" =~ $range_re ]]; then echo "set:$inner"; return 0; fi
    rest="${rest/"$set"/}"
  done
  if [[ "$rest" =~ $group_re ]]; then echo group; return 0; fi
  return 1
}

# 정규식이 보고함 줄(같은 폴더의 보고함 전부)이나 결과 파일에 이미 일치하면 0
report_regex_has_line() { # 파일 정규식
  local f
  while IFS= read -r f; do grep -qE -e "$2" "$f" 2>/dev/null && return 0; done < <(report_files_of "$1")
  return 1
}

# 대상이 낸 열린 하위 지시가 있으면(60분 안) 0. STALL·NOART 가 같은 유예를 쓴다. 상한을 넘기면 유예가 풀린다
report_has_open_delegation() { # 원장 대상 현재시각
  awk -F'\t' -v o="$2" -v now="$3" '$3==o && $8=="open" && (now - $2) < 3600 {f=1; exit} END{exit !f}' "$1"
}
