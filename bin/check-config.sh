#!/usr/bin/env bash
# 静态检查配置、依赖与生成页面，不连接公网。
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ERRORS=0
WARNINGS=0

fail() {
  echo "✗ $*" >&2
  ERRORS=$((ERRORS + 1))
}
warn() {
  echo "! $*" >&2
  WARNINGS=$((WARNINGS + 1))
}
ok() {
  echo "✓ $*"
}
valid_port() {
  [[ "${1:-}" =~ ^[0-9]+$ ]] && [ "$1" -ge 1 ] && [ "$1" -le 65535 ]
}
check_private_mode() {
  local path="$1" label="$2" severity="${3:-fail}" mode
  mode="$(stat -c '%a' "$path" 2>/dev/null || true)"
  if [[ "$mode" =~ ^[0-7]{3,4}$ ]] && (( (8#$mode & 077) != 0 )); then
    "$severity" "$label 权限过宽（$mode），应执行 chmod 600 '$path'"
  fi
}

if [ ! -f "$DIR/config.sh" ]; then
  fail "缺少 config.sh（从 config.example.sh 复制）"
  exit 1
fi
source "$DIR/config.sh"

for name in TTYD_PORT TTYD_USER TTYD_PASS TMUX_SESSION INFRA_SESSION REMOTE_PORT; do
  [ -n "${!name:-}" ] || fail "缺少配置：$name"
done
[[ "${TTYD_PASS:-}" != *"请替换"* ]] || fail "TTYD_PASS 仍是模板值"
TTYD_PASS_VALUE="${TTYD_PASS:-}"
[ "${#TTYD_PASS_VALUE}" -ge 16 ] \
  || warn "TTYD_PASS 少于 16 个字符；公网 Shell 建议使用至少 20 位随机口令"
[[ "${TTYD_USER:-}" != *:* ]] || fail "TTYD_USER 不能包含冒号"
[[ ! "${TTYD_USER:-}${TTYD_PASS:-}" =~ [[:cntrl:]] ]] \
  || fail "ttyd 用户名和密码不能包含控制字符"
[[ "${TMUX_SESSION:-}" =~ ^[A-Za-z0-9_-]+$ ]] \
  || fail "TMUX_SESSION 只能包含字母、数字、下划线和连字符"
[[ "${INFRA_SESSION:-}" =~ ^[A-Za-z0-9_-]+$ ]] \
  || fail "INFRA_SESSION 只能包含字母、数字、下划线和连字符"
[ "${TMUX_SESSION:-}" != "${INFRA_SESSION:-}" ] \
  || fail "TMUX_SESSION 与 INFRA_SESSION 不能相同"
[ "${REMOTE_BIND:-127.0.0.1}" = "127.0.0.1" ] \
  || fail "REMOTE_BIND 必须是 127.0.0.1，避免把 Shell 直接暴露到公网"
valid_port "${TTYD_PORT:-}" || fail "TTYD_PORT 必须是 1-65535 的端口"
valid_port "${REMOTE_PORT:-}" || fail "REMOTE_PORT 必须是 1-65535 的端口"
if [ -n "${PUBLIC_URL:-}" ]; then
  [[ "$PUBLIC_URL" =~ ^https://[^/[:space:]]+/?$ ]] \
    || fail "PUBLIC_URL 必须是无路径的 HTTPS 地址"
else
  warn "未配置 PUBLIC_URL；cc-up.sh 将无法确认公网链路是否真正贯通"
fi
check_private_mode "$DIR/config.sh" "config.sh" warn

case "${TUNNEL_MODE:-ssh}" in
  ssh)
    for name in PUBLIC_IP SSH_USER SSH_PORT SSH_KEY; do
      [ -n "${!name:-}" ] || fail "SSH 模式缺少配置：$name"
    done
    [ "${PUBLIC_IP:-}" != "203.0.113.10" ] || fail "PUBLIC_IP 仍是模板值"
    valid_port "${SSH_PORT:-}" || fail "SSH_PORT 必须是 1-65535 的端口"
    case "${SSH_STRICT_HOST_KEY_CHECKING:-yes}" in
      yes) ;;
      accept-new)
        warn "SSH_STRICT_HOST_KEY_CHECKING=accept-new 只适合首次引导，生产环境应使用 yes"
        ;;
      *) fail "SSH_STRICT_HOST_KEY_CHECKING 只能是 yes 或 accept-new" ;;
    esac
    SSH_KNOWN_HOSTS="${SSH_KNOWN_HOSTS:-$HOME/.ssh/known_hosts}"
    command -v autossh >/dev/null 2>&1 || fail "未安装 autossh"
    command -v ssh-keygen >/dev/null 2>&1 || fail "未安装 ssh-keygen"
    [ -f "${SSH_KEY:-/nonexistent}" ] || fail "SSH 私钥不存在：${SSH_KEY:-未配置}"
    if [ -f "${SSH_KEY:-/nonexistent}" ]; then
      check_private_mode "$SSH_KEY" "SSH 私钥" fail
    fi
    if [ "${SSH_STRICT_HOST_KEY_CHECKING:-yes}" = "yes" ]; then
      if [ ! -f "$SSH_KNOWN_HOSTS" ]; then
        fail "严格 SSH 校验已启用，但 known_hosts 不存在：$SSH_KNOWN_HOSTS"
      elif [ "${SSH_PORT:-22}" = "22" ]; then
        ssh-keygen -F "$PUBLIC_IP" -f "$SSH_KNOWN_HOSTS" >/dev/null 2>&1 \
          || fail "known_hosts 中没有 $PUBLIC_IP；请先人工核验主机指纹"
      else
        ssh-keygen -F "[$PUBLIC_IP]:$SSH_PORT" -f "$SSH_KNOWN_HOSTS" >/dev/null 2>&1 \
          || fail "known_hosts 中没有 [$PUBLIC_IP]:$SSH_PORT；请先人工核验主机指纹"
      fi
    fi
    ;;
  chisel)
    for name in CHISEL_DOMAIN CHISEL_PATH CHISEL_AUTH CHISEL_FINGERPRINT CHISEL_SERVER_LOCAL_PORT; do
      [ -n "${!name:-}" ] || fail "chisel 模式缺少配置：$name"
    done
    [ "${CHISEL_DOMAIN:-}" != "cc.example.com" ] || fail "CHISEL_DOMAIN 仍是模板值"
    [[ "${CHISEL_PATH:-}" != *"change-me"* ]] || fail "CHISEL_PATH 仍是模板值"
    [[ "${CHISEL_AUTH:-}" != *"change-me"* && "${CHISEL_AUTH:-}" != *"请替换"* ]] \
      || fail "CHISEL_AUTH 仍是模板值"
    [[ "${CHISEL_FINGERPRINT:-}" != *"请替换"* ]] \
      || fail "CHISEL_FINGERPRINT 仍是模板值"
    [[ "${CHISEL_DOMAIN:-}" =~ ^[A-Za-z0-9.-]+(:[0-9]+)?$ ]] \
      || fail "CHISEL_DOMAIN 只能是域名（可带端口），不能包含协议或路径"
    [[ "${CHISEL_PATH:-}" = /* ]] || fail "CHISEL_PATH 必须以 / 开头"
    [[ ! "${CHISEL_PATH:-}" =~ [[:space:]?\#] ]] \
      || fail "CHISEL_PATH 不能包含空白、? 或 #"
    [[ "${CHISEL_AUTH:-}" =~ ^[^:[:space:]]+:.+$ ]] \
      || fail "CHISEL_AUTH 必须是 user:password，用户名不能包含空白或冒号"
    [[ "${CHISEL_FINGERPRINT:-}" =~ ^[A-Za-z0-9+/]{43}=$ ]] \
      || fail "CHISEL_FINGERPRINT 必须是服务端输出的 44 字符 SHA256/base64 指纹"
    valid_port "${CHISEL_SERVER_LOCAL_PORT:-}" \
      || fail "CHISEL_SERVER_LOCAL_PORT 必须是 1-65535 的端口"
    [ "${CHISEL_SERVER_LOCAL_PORT:-}" != "${REMOTE_PORT:-}" ] \
      || fail "chisel 控制端口与反向数据端口不能相同"
    command -v chisel >/dev/null 2>&1 || [ -x /usr/local/bin/chisel ] \
      || fail "未安装 chisel"
    ;;
  *)
    fail "TUNNEL_MODE 只能是 ssh 或 chisel"
    ;;
esac

for cmd in tmux ttyd curl python3; do
  command -v "$cmd" >/dev/null 2>&1 || fail "未安装 $cmd"
done

[ -s "$DIR/index.html" ] || fail "index.html 不存在或为空"
grep -q 'id="cc-mobile-toolbar"' "$DIR/index.html" \
  || fail "index.html 未注入移动工具栏"
grep -q 'name="viewport"' "$DIR/index.html" \
  || fail "index.html 未注入移动 viewport"
grep -q -- '-O' "$DIR/bin/start-ttyd.sh" \
  || fail "start-ttyd.sh 未启用 WebSocket Origin 校验"

if [ "$ERRORS" -gt 0 ]; then
  echo "检查失败：$ERRORS 项；警告：$WARNINGS 项。" >&2
  exit 1
fi
ok "配置和页面检查通过（${TUNNEL_MODE:-ssh} 模式，警告：$WARNINGS 项）"
