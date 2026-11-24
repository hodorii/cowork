# common.sh — cowork CLI 래퍼들의 공통 유틸 (SSoT).
# tmux-agent 와 herdr wrapper 양쪽이 이 파일을 source 한다.

die() { printf '{"error":%s}\n' "$(json_string "$1")" >&2; exit "${2:-1}"; }

json_string() {
    printf '%s' "$1" | python3 -c 'import json,sys; print(json.dumps(sys.stdin.read()))'
}
