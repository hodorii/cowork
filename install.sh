#!/bin/sh
# cowork 설치 도우미.
# 파일을 고치지 않는다 — 심볼릭 링크 하나만 걸고 나머지는 붙여 넣을 설정을 출력한다.
set -eu

COWORK_HOME=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
BIN_DIR="${BIN_DIR:-$HOME/.local/bin}"

echo "cowork: $COWORK_HOME"
echo

# 1. CLI 를 PATH 에
mkdir -p "$BIN_DIR"
ln -sfn "$COWORK_HOME/bin/tmux-agent" "$BIN_DIR/tmux-agent"
echo "1) CLI 설치: $BIN_DIR/tmux-agent -> $COWORK_HOME/bin/tmux-agent"
case ":$PATH:" in
    *":$BIN_DIR:"*) ;;
    *) echo "   ⚠ $BIN_DIR 이 PATH 에 없다. 셸 설정에 추가할 것." ;;
esac
command -v jq >/dev/null 2>&1 || echo "   ⚠ jq 가 없다. 훅과 예시가 jq 를 쓴다."
echo

# 2. tmux 설정
echo "2) tmux 설정 — ~/.tmux.conf 에 붙여 넣는다"
echo "   sed 's|COWORK_HOME|$COWORK_HOME|g' $COWORK_HOME/tmux.conf.example >> ~/.tmux.conf"
echo "   tmux source-file ~/.tmux.conf"
echo

# 3. 에이전트별 통합
cat <<SNIP
3) 에이전트 통합 — 쓰는 것만 넣는다

   [claude]  ~/.claude/settings.json 의 hooks 에 다섯 개를 추가한다.
             matcher 는 "*", timeout 은 10 으로 둔다.

     SessionStart      bash '$COWORK_HOME/hooks/tmux-agent-state.sh' session claude
     UserPromptSubmit  bash '$COWORK_HOME/hooks/tmux-agent-state.sh' working claude
     PostToolUse       bash '$COWORK_HOME/hooks/tmux-agent-state.sh' resume  claude
     PermissionRequest bash '$COWORK_HOME/hooks/tmux-agent-state.sh' waiting claude
     Stop              bash '$COWORK_HOME/hooks/tmux-agent-state.sh' idle    claude

   [opencode]  TUI 플러그인을 자동 탐색 경로에 링크한다.
             (opencode 2.x 는 팬마다 TUI 프로세스가 하나이고 서버는 공유되므로
              상태는 TUI 플러그인이 보고한다. 서버 플러그인은 팬을 구분할 수 없다.)

     mkdir -p ~/.config/opencode/plugins/tmux-agent-state
     ln -sfn $COWORK_HOME/plugins/opencode/tui.js \\
             ~/.config/opencode/plugins/tmux-agent-state/tui.js

   [agy]  커스터마이즈 루트의 hooks.json 에 named hook 을 추가한다
          (Antigravity 는 ~/.gemini/config/hooks.json).

     "tmux-agent-state": {
       "PreInvocation": [
         { "type": "command", "timeout": 10,
           "command": "sh '$COWORK_HOME/hooks/tmux-agent-state.sh' working agy" }],
       "PostToolUse": [
         { "matcher": "*", "hooks": [
           { "type": "command", "timeout": 10,
             "command": "sh '$COWORK_HOME/hooks/tmux-agent-state.sh' resume agy" }]}],
       "Stop": [
         { "type": "command", "timeout": 10,
           "command": "sh '$COWORK_HOME/hooks/tmux-agent-state.sh' idle agy" }]
     }

4) 스킬 — 에이전트가 읽는 위치에 링크한다

     mkdir -p <프로젝트>/.claude/skills
     ln -sfn $COWORK_HOME/skill <프로젝트>/.claude/skills/cowork

확인:  tmux-agent --help  /  새 세션을 띄우고  tmux-agent list
SNIP
