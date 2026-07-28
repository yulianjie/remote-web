#!/usr/bin/env bash
# 单一隧道入口：由 config.sh 的 TUNNEL_MODE 选择 ssh 或 chisel。
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [ ! -f "$DIR/config.sh" ]; then
  echo "缺少 $DIR/config.sh；请先复制 config.example.sh 并填写配置。" >&2
  exit 1
fi
source "$DIR/config.sh"

case "${TUNNEL_MODE:-ssh}" in
  ssh)
    exec "$DIR/bin/ssh-tunnel.sh"
    ;;
  chisel)
    exec "$DIR/bin/chisel-client.sh"
    ;;
  *)
    echo "不支持的 TUNNEL_MODE=${TUNNEL_MODE:-}；可选值：ssh、chisel。" >&2
    exit 1
    ;;
esac
