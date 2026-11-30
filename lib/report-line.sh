# report-line.sh — 한줄보고 줄 판정 (SSoT). agent-bus-watch 와 agent-dispatch 가 source 한다.

# 팬 ID(w1:p60 꼴)나 보고함이 아닌 결과 파일이면 대상 이름 조건을 면제한다
report_is_name_exempt() { # 파일 대상
  case "$1" in *-진행-한줄보고.md) ;; *) return 0 ;; esac
  [[ "$2" =~ ^(w[0-9A-Za-z]*:)?p[0-9]+$ ]]
}

# 고정 문자열 문구가 든 줄이 있고(대상 이름이 줄 어디든 있거나 면제) 있으면 0. 파이프 없이 awk 한 번(SIGPIPE 방지)
report_has_phrase_line() { # 파일 문구 대상
  local need_name=1; report_is_name_exempt "$1" "$3" && need_name=0
  awk -v p="$2" -v t="$3" -v need="$need_name" '
    function has_name(s,   off, i, pos, b, a) {
      off = 0
      while ((i = index(substr(s, off + 1), t)) > 0) {
        pos = off + i; b = (pos == 1) ? "" : substr(s, pos - 1, 1); a = substr(s, pos + length(t), 1)
        if ((b == "" || b !~ /[a-z0-9_-]/) && (a == "" || a !~ /[a-z0-9_-]/)) return 1
        off = pos
      }
      return 0
    }
    index($0, p) && (!need || has_name($0)) { f = 1; exit }
    END { exit !f }' "$1" 2>/dev/null
}

# 보고함은 날짜별 파일이 함께 쓰이므로 같은 폴더의 보고함 파일을 모두 본다
report_files_of() { # 지정 파일
  case "$1" in
    *-진행-한줄보고.md) local f; for f in "$(dirname "$1")"/*-진행-한줄보고.md; do [ -f "$f" ] && printf '%s\n' "$f"; done ;;
    *) printf '%s\n' "$1" ;;
  esac
}
