#!/bin/sh
# 코딩 에이전트의 작업 상태를 tmux pane/window 옵션에 기록한다.
#
# 각 에이전트의 훅·플러그인이 이 스크립트를 부른다.
# herdr 서버는 PTY 출력을 직접 파싱해 상태를 스스로 알아내지만 tmux 서버에는
# 그 기능이 없으므로, 각 에이전트의 훅이 상태 전이를 직접 기록한다.
#
# 기록 위치
#   pane   @agent_status  waiting|working|done|idle   (단일 진실 공급원)
#          done = 끝났는데 사람이 아직 보지 않음. 포커스되면 idle 로 내려간다.
#          @agent_name @agent_pid @agent_session_id @agent_transcript
#          @agent_updated_at
#   window @agent_window_status  같은 window 내 pane 상태의 집계값 (표시 전용)
#
# 상태가 바뀌면 tmux 내장 신호 채널로 알린다. 감시자는 폴링 대신
#   tmux wait-for agent:%3:idle      (특정 pane 이 유휴가 될 때까지)
#   tmux wait-for agent:%3:settled   (idle 이든 waiting 이든 턴이 멈출 때까지)
#   tmux wait-for agent:any:waiting  (아무 pane 이나 승인 대기에 걸릴 때까지)
# 로 블로킹 대기할 수 있다. 브로커도 상주 프로세스도 필요 없다.
#
# 사용법: tmux-agent-state.sh <session|working|idle|waiting|resume> [에이전트이름]
#         tmux-agent-state.sh seen            (tmux 포커스 훅이 호출. TMUX_PANE 으로 대상 지정)
#   에이전트이름 기본값은 claude. 프로세스 comm 과 일치해야 조상 탐색이 된다.

set -u

readonly ACTION="${1:-}"
readonly AGENT_NAME="${2:-claude}"

# tmux 밖이거나 필요한 도구가 없으면 아무 일도 하지 않는다.
[ -n "${TMUX:-}" ] || exit 0
[ -n "${TMUX_PANE:-}" ] || [ "${1:-}" = "seen" ] || exit 0
command -v tmux >/dev/null 2>&1 || exit 0
command -v jq >/dev/null 2>&1 || exit 0

readonly AGENT_PANE="${TMUX_PANE:-}"


# window 집계값 갱신: waiting > working > done > idle 우선순위로 가장 급한 상태를 고른다.
# PID 가 기록되어 있고 그 프로세스가 사라졌다면 종료된 세션이 남긴 값이므로 지운다.
# PID 를 찾지 못한 pane 은 지우지 않는다 (잘못 지우는 것보다 남기는 편이 안전하다).
refresh_window_status() {
    target_pane="$1"
    most_urgent_status="$(
        tmux list-panes -t "$target_pane" -F '#{pane_id} #{@agent_status} #{@agent_pid}' 2>/dev/null |
        while read -r pane_id pane_status pane_pid; do
            [ -n "$pane_status" ] || continue
            if [ -n "$pane_pid" ] && ! kill -0 "$pane_pid" 2>/dev/null; then
                tmux set-option -pu -t "$pane_id" @agent_status 2>/dev/null || true
                continue
            fi
            case "$pane_status" in
                waiting) rank=1 ;;
                working) rank=2 ;;
                done) rank=3 ;;
                idle) rank=4 ;;
                *) continue ;;
            esac
            printf '%s %s\n' "$rank" "$pane_status"
        done | sort -n | head -1 | cut -d' ' -f2
    )"

    if [ -n "$most_urgent_status" ]; then
        tmux set-option -w -t "$target_pane" @agent_window_status "$most_urgent_status" 2>/dev/null || true
    else
        tmux set-option -wu -t "$target_pane" @agent_window_status 2>/dev/null || true
    fi
}

# 사람이 화면을 봤다. 지금 보이는 팬 중 done(완료·미확인)을 idle 로 내린다.
# tmux 의 포커스·부착 훅이 부른다. 활성 팬을 다시 고를 때는 after-select-pane 이
# 발화하지 않으므로 특정 팬을 받지 않고 보이는 팬 전체를 훑는다.
if [ "$ACTION" = "seen" ]; then
    tmux list-panes -a -F \
        '#{pane_id} #{@agent_status} #{&&:#{pane_active},#{&&:#{window_active},#{session_attached}}}' \
        2>/dev/null |
    while read -r seen_pane seen_status seen_visible; do
        [ "$seen_status" = "done" ] && [ "$seen_visible" = 1 ] || continue
        tmux set-option -p -t "$seen_pane" @agent_status idle 2>/dev/null || true
        tmux wait-for -S "agent:${seen_pane}:idle" 2>/dev/null || true
        refresh_window_status "$seen_pane"
    done
    exit 0
fi

# 상태 전이 감지용. seen 분기는 쓰지 않으므로 그 뒤에 둔다.
previous_status="$(tmux show-options -pqv -t "$AGENT_PANE" @agent_status 2>/dev/null)"


# 이 팬이 지금 사람 눈에 보이는가. 안 보이는 채로 끝났으면 done 이다.
is_pane_visible() {
    [ "$(tmux display-message -p -t "$AGENT_PANE" \
         '#{&&:#{pane_active},#{&&:#{window_active},#{session_attached}}}' 2>/dev/null)" = 1 ]
}

case "$ACTION" in
    session) status="idle" ;;
    idle) if is_pane_visible; then status="idle"; else status="done"; fi ;;
    working|resume) status="working" ;;
    waiting) status="waiting" ;;
    *) exit 0 ;;
esac

# 이 훅을 띄운 에이전트 프로세스의 PID.
# $PPID 는 훅을 실행한 일회성 셸이라 즉시 사라지므로 쓸 수 없고,
# pane_current_command 는 실행 방식에 따라 bash 로 보고되어 신뢰할 수 없다.
# 조상을 거슬러 올라가 에이전트를 직접 찾는다. /proc 을 읽어 fork 를 피한다.
read_process_name() {
    if [ -r "/proc/$1/comm" ]; then
        read -r process_name < "/proc/$1/comm" && printf '%s' "$process_name"
    else
        ps -o comm= -p "$1" 2>/dev/null | tr -d ' '
    fi
}

read_parent_pid() {
    if [ -r "/proc/$1/status" ]; then
        while read -r status_key status_value _; do
            [ "$status_key" = "PPid:" ] || continue
            printf '%s' "$status_value"
            return 0
        done < "/proc/$1/status"
    else
        ps -o ppid= -p "$1" 2>/dev/null | tr -d ' '
    fi
}

find_agent_pid() {
    candidate_pid="$PPID"
    hop=0
    while [ "$candidate_pid" -gt 1 ] && [ "$hop" -lt 12 ]; do
        [ "$(read_process_name "$candidate_pid")" != "$AGENT_NAME" ] || {
            printf '%s' "$candidate_pid"
            return 0
        }
        candidate_pid="$(read_parent_pid "$candidate_pid")"
        [ -n "$candidate_pid" ] || return 0
        hop=$((hop + 1))
    done
}

set_pane_option() {
    option_name="$1"
    option_value="$2"
    [ -n "$option_value" ] || return 0
    tmux set-option -p -t "$AGENT_PANE" "$option_name" "$option_value" 2>/dev/null || true
}

set_pane_option @agent_status "$status"
set_pane_option @agent_pid "$(find_agent_pid)"
set_pane_option @agent_updated_at "$(date +%s)"

# 상태 전이를 기다리는 감시자를 깨운다.
# wait-for -S 는 대기자가 없으면 즉시 반환하므로 비용이 사실상 없다.
signal_state_change() {
    tmux wait-for -S "agent:${AGENT_PANE}:$1" 2>/dev/null || true
    tmux wait-for -S "agent:any:$1" 2>/dev/null || true
    # idle 과 waiting 은 둘 다 "턴이 멈췄다" 는 뜻이다. 어느 쪽이든 기다리는
    # 감시자가 채널 하나만 보면 되도록 settled 로도 보낸다.
    case "$1" in
        idle|done|waiting)
            tmux wait-for -S "agent:${AGENT_PANE}:settled" 2>/dev/null || true
            tmux wait-for -S "agent:any:settled" 2>/dev/null || true
            ;;
    esac
}

if [ "$status" != "$previous_status" ]; then
    signal_state_change "$status"
fi

# 세션 메타데이터는 세션당 한 번만 바뀐다. 매 턴 다시 쓸 이유가 없다.
# 다만 훅 설치 전부터 돌던 세션이나 SessionStart 이벤트가 없는 에이전트(agy)는
# 비어 있으므로, 그때는 아무 이벤트에서나 채운다.
# 값은 훅 프로토콜의 stdin JSON(Claude Code·opencode 플러그인이 같은 모양으로 준다)에서
# 읽는다. stdin 이 터미널이거나 비어 있으면(수동 실행) 빈 값으로 둔다 — set -u 에서
# 미설정 변수로 스크립트가 죽지 않게 하기 위함이다.
if [ "$ACTION" = "session" ] || [ -z "$(tmux show-options -pqv -t "$AGENT_PANE" @agent_name 2>/dev/null)" ]; then
    hook_session_id=""
    hook_transcript_path=""
    if [ ! -t 0 ]; then
        hook_stdin="$(cat 2>/dev/null)"
        if [ -n "$hook_stdin" ]; then
            hook_session_id="$(printf '%s' "$hook_stdin" | jq -r '.session_id // empty' 2>/dev/null)"
            hook_transcript_path="$(printf '%s' "$hook_stdin" | jq -r '.transcript_path // empty' 2>/dev/null)"
        fi
    fi
    set_pane_option @agent_name "$AGENT_NAME"
    set_pane_option @agent_session_id "$hook_session_id"
    set_pane_option @agent_transcript "$hook_transcript_path"
fi


refresh_window_status "$AGENT_PANE"

exit 0
