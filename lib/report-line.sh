# report-line.sh — 한줄보고 줄 판정 (SSoT). agent-bus-watch 와 agent-dispatch 가 source 한다.

# 줄 머리의 작성자 자리: 목록 기호·날짜·시각 접두 뒤에 오는 대상 이름. 줄 중간의 언급(복창)은 아니다.
report_author_re() { printf '^[-* ]*([0-9][0-9:x.-]* +)*\\[?%s([^a-z0-9_-]|$)' "$1"; }

# 문구(고정 문자열)가 든 줄 가운데 대상이 작성자인 줄이 있으면 0
report_has_authored_phrase() { # 파일 문구 대상
  grep -F -e "$2" "$1" 2>/dev/null | grep -qE -e "$(report_author_re "$3")"
}

# 보고함은 날짜별 파일이 함께 쓰이므로 같은 폴더의 보고함 파일을 모두 본다
report_files_of() { # 지정 파일
  case "$1" in
    *-진행-한줄보고.md) local f; for f in "$(dirname "$1")"/*-진행-한줄보고.md; do [ -f "$f" ] && printf '%s\n' "$f"; done ;;
    *) printf '%s\n' "$1" ;;
  esac
}
