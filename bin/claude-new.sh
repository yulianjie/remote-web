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

command -v tmux >/dev/null 2>&1 || {
  echo "未安装 tmux。" >&2
  exit 1
}
command -v claude >/dev/null 2>&1 || {
  echo "未找到 claude 命令，请先安装并完成登录。" >&2
  exit 1
}
[ -d "$WORKDIR" ] || {
  echo "工作目录不存在或不是目录：$WORKDIR" >&2
  exit 1
}
[[ "$NAME" != *[$'\r\n:']* ]] || {
  echo "窗口名不能包含冒号或换行符。" >&2
  exit 1
}

if ! tmux has-session -t "$TMUX_SESSION" 2>/dev/null; then
  tmux -f "$TMUXCONF" new-session -d -s "$TMUX_SESSION" -n shell \
    || tmux has-session -t "$TMUX_SESSION" 2>/dev/null
fi

tmux new-window -t "$TMUX_SESSION" -n "$NAME" -c "$WORKDIR" \
  "claude; status=\$?; if [ \$status -ne 0 ]; then printf '\n[remote-web] Claude 退出，状态码：%s\n' \"\$status\"; fi; exec bash"
echo "已创建窗口 '$NAME' (目录: $WORKDIR)。浏览器里切到该窗口即可。"
