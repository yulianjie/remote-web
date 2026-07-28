#!/usr/bin/env bash
# 静态检查配置、依赖与生成页面，不连接公网。
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ERRORS=0

fail() {
  echo "✗ $*" >&2
  ERRORS=$((ERRORS + 1))
}
ok() {
  echo "✓ $*"
}

if [ ! -f "$DIR/config.sh" ]; then
  fail "缺少 config.sh（从 config.example.sh 复制）"
  exit 1
fi
source "$DIR/config.sh"

for name in TTYD_PORT TTYD_USER TTYD_PASS TMUX_SESSION REMOTE_PORT; do
  [ -n "${!name:-}" ] || fail "缺少配置：$name"
done
[[ "${TTYD_PASS:-}" != *"请替换"* ]] || fail "TTYD_PASS 仍是模板值"
[ "${REMOTE_BIND:-127.0.0.1}" = "127.0.0.1" ] \
  || fail "REMOTE_BIND 必须是 127.0.0.1，避免把 Shell 直接暴露到公网"
[[ "${TTYD_PORT:-}" =~ ^[0-9]+$ ]] || fail "TTYD_PORT 必须是数字端口"
[[ "${REMOTE_PORT:-}" =~ ^[0-9]+$ ]] || fail "REMOTE_PORT 必须是数字端口"

case "${TUNNEL_MODE:-ssh}" in
  ssh)
    for name in PUBLIC_IP SSH_USER SSH_PORT SSH_KEY; do
      [ -n "${!name:-}" ] || fail "SSH 模式缺少配置：$name"
    done
    [ "${PUBLIC_IP:-}" != "203.0.113.10" ] || fail "PUBLIC_IP 仍是模板值"
    [[ "${SSH_PORT:-}" =~ ^[0-9]+$ ]] || fail "SSH_PORT 必须是数字端口"
    command -v autossh >/dev/null 2>&1 || fail "未安装 autossh"
    [ -f "${SSH_KEY:-/nonexistent}" ] || fail "SSH 私钥不存在：${SSH_KEY:-未配置}"
    ;;
  chisel)
    for name in CHISEL_DOMAIN CHISEL_PATH CHISEL_AUTH CHISEL_SERVER_LOCAL_PORT; do
      [ -n "${!name:-}" ] || fail "chisel 模式缺少配置：$name"
    done
    [ "${CHISEL_DOMAIN:-}" != "cc.example.com" ] || fail "CHISEL_DOMAIN 仍是模板值"
    [[ "${CHISEL_PATH:-}" != *"change-me"* ]] || fail "CHISEL_PATH 仍是模板值"
    [[ "${CHISEL_AUTH:-}" != *"change-me"* && "${CHISEL_AUTH:-}" != *"请替换"* ]] \
      || fail "CHISEL_AUTH 仍是模板值"
    [[ "${CHISEL_PATH:-}" = /* ]] || fail "CHISEL_PATH 必须以 / 开头"
    [[ "${CHISEL_SERVER_LOCAL_PORT:-}" =~ ^[0-9]+$ ]] \
      || fail "CHISEL_SERVER_LOCAL_PORT 必须是数字端口"
    [ "${CHISEL_SERVER_LOCAL_PORT:-}" != "${REMOTE_PORT:-}" ] \
      || fail "chisel 控制端口与反向数据端口不能相同"
    command -v chisel >/dev/null 2>&1 || [ -x /usr/local/bin/chisel ] \
      || fail "未安装 chisel"
    ;;
  *)
    fail "TUNNEL_MODE 只能是 ssh 或 chisel"
    ;;
esac

for cmd in tmux ttyd; do
  command -v "$cmd" >/dev/null 2>&1 || fail "未安装 $cmd"
done

[ -s "$DIR/index.html" ] || fail "index.html 不存在或为空"
grep -q 'id="cc-mobile-toolbar"' "$DIR/index.html" \
  || fail "index.html 未注入移动工具栏"
grep -q 'name="viewport"' "$DIR/index.html" \
  || fail "index.html 未注入移动 viewport"

if [ "$ERRORS" -gt 0 ]; then
  echo "检查失败：$ERRORS 项。" >&2
  exit 1
fi
ok "配置和页面检查通过（${TUNNEL_MODE:-ssh} 模式）"
