#!/usr/bin/env bash
# 确保 base 会话常驻。由 systemd 服务调用，独立于 ttyd 与浏览器连接。
# base 会话在则不动，不在则创建；创建后进程常驻，保持 tmux server 存活。
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$DIR/config.sh"
TMUXCONF="$DIR/tmux.conf"

if ! tmux has-session -t "$TMUX_SESSION" 2>/dev/null; then
  tmux -f "$TMUXCONF" new-session -d -s "$TMUX_SESSION" -n home \
    || tmux has-session -t "$TMUX_SESSION" 2>/dev/null
fi

# 常驻：阻塞直到 base 会话消失，systemd 会据此判断服务存活
while tmux has-session -t "$TMUX_SESSION" 2>/dev/null; do
  sleep 10
done
