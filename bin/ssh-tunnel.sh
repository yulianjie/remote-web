#!/usr/bin/env bash
# SSH 反向隧道：公网机器 REMOTE_BIND:REMOTE_PORT -> 本机 ttyd。
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$DIR/config.sh"

: "${PUBLIC_IP:?config.sh 缺少 PUBLIC_IP}"
: "${SSH_USER:?config.sh 缺少 SSH_USER}"
: "${SSH_PORT:?config.sh 缺少 SSH_PORT}"
: "${SSH_KEY:?config.sh 缺少 SSH_KEY}"
: "${TTYD_PORT:?config.sh 缺少 TTYD_PORT}"
: "${REMOTE_PORT:?config.sh 缺少 REMOTE_PORT}"

if [ "${REMOTE_BIND:-127.0.0.1}" != "127.0.0.1" ]; then
  echo "拒绝启动：REMOTE_BIND 必须是 127.0.0.1，避免把 Shell 直接暴露到公网。" >&2
  exit 1
fi
if [ ! -f "$SSH_KEY" ]; then
  echo "SSH 私钥不存在：$SSH_KEY" >&2
  exit 1
fi
command -v autossh >/dev/null 2>&1 || {
  echo "未安装 autossh。" >&2
  exit 1
}

export AUTOSSH_GATETIME=0
exec autossh -M 0 -N \
  -i "$SSH_KEY" \
  -R "${REMOTE_BIND:-127.0.0.1}:${REMOTE_PORT}:127.0.0.1:${TTYD_PORT}" \
  -o "IdentitiesOnly=yes" \
  -o "ServerAliveInterval=30" \
  -o "ServerAliveCountMax=3" \
  -o "ExitOnForwardFailure=yes" \
  -o "StrictHostKeyChecking=accept-new" \
  -p "$SSH_PORT" \
  "${SSH_USER}@${PUBLIC_IP}"
