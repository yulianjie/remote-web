#!/usr/bin/env bash
# 在 base 会话里新开一个窗口并启动一个 claude 会话
# 用法: claude-new.sh [窗口名] [工作目录]
#   claude-new.sh proj-a ~/code/proj-a
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$DIR/config.sh"
TMUXCONF="$DIR/tmux.conf"

NAME="${1:-claude-$RANDOM}"
WORKDIR="${2:-$HOME}"

if ! tmux has-session -t "$TMUX_SESSION" 2>/dev/null; then
  tmux -f "$TMUXCONF" new-session -d -s "$TMUX_SESSION" -n shell
fi

tmux new-window -t "$TMUX_SESSION" -n "$NAME" -c "$WORKDIR" "claude; exec bash"
echo "已创建窗口 '$NAME' (目录: $WORKDIR)。浏览器里切到该窗口即可。"
