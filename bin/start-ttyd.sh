#!/usr/bin/env bash
# 启动 ttyd 网页终端：绑定本机 loopback，带基础认证，允许输入(-W)
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$DIR/config.sh"

exec ttyd \
  -i 127.0.0.1 -p "$TTYD_PORT" \
  -c "${TTYD_USER}:${TTYD_PASS}" \
  -O \
  -W \
  -I "$DIR/index.html" \
  -t titleFixed="Claude Code 远程" \
  -t 'theme={"background":"#0b0e14"}' \
  -t 'rendererType=dom' \
  -t fontSize=15 \
  "$DIR/bin/claude-attach.sh"
