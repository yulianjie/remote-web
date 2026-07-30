#!/usr/bin/env bash
# chisel 客户端：经 HTTPS/WebSocket 建立反向隧道。
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$DIR/config.sh"

: "${CHISEL_DOMAIN:?config.sh 缺少 CHISEL_DOMAIN}"
: "${CHISEL_PATH:?config.sh 缺少 CHISEL_PATH}"
: "${CHISEL_AUTH:?config.sh 缺少 CHISEL_AUTH}"
: "${CHISEL_FINGERPRINT:?config.sh 缺少 CHISEL_FINGERPRINT}"
: "${TTYD_PORT:?config.sh 缺少 TTYD_PORT}"
: "${REMOTE_PORT:?config.sh 缺少 REMOTE_PORT}"

if [ "${REMOTE_BIND:-127.0.0.1}" != "127.0.0.1" ]; then
  echo "拒绝启动：REMOTE_BIND 必须是 127.0.0.1，避免把 Shell 直接暴露到公网。" >&2
  exit 1
fi
if [ "$CHISEL_DOMAIN" = "cc.example.com" ] \
  || [[ "$CHISEL_PATH" = *"change-me"* ]] \
  || [[ "$CHISEL_AUTH" = *"change-me"* || "$CHISEL_AUTH" = *"请替换"* ]] \
  || [[ "$CHISEL_FINGERPRINT" = *"请替换"* ]]; then
  echo "chisel 配置仍是模板值，请编辑 config.sh。" >&2
  exit 1
fi
if [ "${CHISEL_SERVER_LOCAL_PORT:-}" = "$REMOTE_PORT" ]; then
  echo "CHISEL_SERVER_LOCAL_PORT 不能与 REMOTE_PORT 相同。" >&2
  exit 1
fi

BIN="$(command -v chisel 2>/dev/null || true)"
if [ -z "$BIN" ] && [ -x /usr/local/bin/chisel ]; then
  BIN=/usr/local/bin/chisel
fi
if [ -z "$BIN" ]; then
  echo "未安装 chisel。" >&2
  exit 1
fi

# chisel 原生支持从 AUTH 环境变量读取凭据，避免口令出现在 ps 的命令行参数中。
export AUTH="$CHISEL_AUTH"
exec "$BIN" client \
  --fingerprint "$CHISEL_FINGERPRINT" \
  --keepalive 25s \
  --max-retry-interval 30s \
  "https://${CHISEL_DOMAIN}${CHISEL_PATH}" \
  "R:${REMOTE_BIND:-127.0.0.1}:${REMOTE_PORT}:127.0.0.1:${TTYD_PORT}"
