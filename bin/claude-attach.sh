#!/usr/bin/env bash
# 所有浏览器连接都直接接入同一个 base 会话（镜像模式）
# 刷新/新标签页/换设备 看到的内容完全相同并实时同步；不创建临时视图，不销毁会话
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$DIR/config.sh"
TMUXCONF="$DIR/tmux.conf"

# 确保 base 会话存在（承载所有 claude 窗口，持久存在）
if ! tmux has-session -t "$TMUX_SESSION" 2>/dev/null; then
  tmux -f "$TMUXCONF" new-session -d -s "$TMUX_SESSION" -n home \
    || tmux has-session -t "$TMUX_SESSION" 2>/dev/null
fi

# 直接接入 base 会话；多客户端会镜像同一画面
exec tmux -f "$TMUXCONF" attach-session -t "$TMUX_SESSION"
