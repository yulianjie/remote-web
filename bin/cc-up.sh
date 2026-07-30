#!/usr/bin/env bash
# 无 systemd/容器场景的一键幂等启动入口。
# 在 tmux 的独立 infra 会话中托管 ttyd 和选定的隧道。
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [ ! -f "$DIR/config.sh" ]; then
  echo "缺少 $DIR/config.sh；请先复制 config.example.sh 并填写配置。" >&2
  exit 1
fi
source "$DIR/config.sh"
CONF="$DIR/tmux.conf"
INFRA_SESSION="${INFRA_SESSION:-cc-infra}"
STATE_DIR="${REMOTE_WEB_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/remote-web}"
TTYD_LOG="$STATE_DIR/ttyd.log"
TUNNEL_LOG="$STATE_DIR/tunnel.log"

"$DIR/bin/check-config.sh"
install -d -m 700 "$STATE_DIR"

rotate_log() {
  local path="$1" max_bytes=$((5 * 1024 * 1024)) size
  [ -f "$path" ] || return 0
  size="$(wc -c < "$path")"
  if [ "$size" -ge "$max_bytes" ]; then
    mv -f "$path" "$path.1"
  fi
}
rotate_log "$TTYD_LOG"
rotate_log "$TUNNEL_LOG"
touch "$TTYD_LOG" "$TUNNEL_LOG"
chmod 600 "$TTYD_LOG" "$TUNNEL_LOG"

ensure_window() {
  local session="$1" name="$2" command="$3" dead
  if tmux list-windows -t "$session" -F '#{window_name}' 2>/dev/null | grep -Fxq "$name"; then
    dead="$(tmux display-message -p -t "${session}:${name}" '#{pane_dead}' 2>/dev/null || echo 1)"
    if [ "$dead" = "1" ]; then
      tmux respawn-window -k -t "${session}:${name}" "$command"
      echo "[cc-up] 已重启 $name"
    else
      echo "[cc-up] $name 已在运行"
    fi
  else
    tmux new-window -d -t "$session" -n "$name" "$command"
    echo "[cc-up] 已启动 $name"
  fi
  tmux set-window-option -t "${session}:${name}" remain-on-exit on >/dev/null 2>&1 || true
}

window_running() {
  local name="$1"
  tmux list-windows -t "$INFRA_SESSION" -F '#{window_name}' 2>/dev/null \
    | grep -Fxq "$name" \
    && [ "$(tmux display-message -p -t "${INFRA_SESSION}:${name}" '#{pane_dead}' 2>/dev/null || echo 1)" = "0" ]
}

wait_window_stable() {
  local name="$1" attempts="${2:-12}" i
  for ((i = 0; i < attempts; i++)); do
    window_running "$name" || return 1
    sleep 0.25
  done
}

wait_ttyd_ready() {
  local i
  for ((i = 0; i < 40; i++)); do
    window_running ttyd || return 1
    if curl --fail --silent --show-error --max-time 1 \
      -u "${TTYD_USER}:${TTYD_PASS}" \
      "http://127.0.0.1:${TTYD_PORT}/" >/dev/null 2>&1; then
      return 0
    fi
    sleep 0.25
  done
  return 1
}

wait_public_ready() {
  local i code response
  [ -n "${PUBLIC_URL:-}" ] || return 2
  for ((i = 0; i < 30; i++)); do
    window_running tunnel || return 1
    response="$(
      curl --silent --show-error --dump-header - --output /dev/null \
        --write-out $'\n%{http_code}\n' --max-time 2 "$PUBLIC_URL" 2>/dev/null || true
    )"
    code="$(printf '%s\n' "$response" | tail -n 1)"
    case "$code" in
      200) return 0 ;;
      401)
        if printf '%s\n' "$response" \
          | grep -Eiq '^www-authenticate:[[:space:]]*basic[[:space:]]+realm="?ttyd"?'; then
          return 0
        fi
        # 外层认证在 upstream 之前返回 401，无法据此判断隧道是否健康。
        return 3
        ;;
    esac
    sleep 0.5
  done
  return 1
}

show_failure() {
  local component="$1" log="$2"
  echo "[cc-up] $component 启动失败；最近日志：" >&2
  tail -n 20 "$log" >&2 || true
}

command -v tmux >/dev/null 2>&1 || {
  echo "未安装 tmux。" >&2
  exit 1
}

# 业务会话：承载所有 Claude/Shell 窗口。
if ! tmux has-session -t "$TMUX_SESSION" 2>/dev/null; then
  tmux -f "$CONF" new-session -d -s "$TMUX_SESSION" -n home \
    || tmux has-session -t "$TMUX_SESSION" 2>/dev/null
fi

# 基础设施会话：先创建占位窗口，再以统一逻辑拉起两个组件。
if ! tmux has-session -t "$INFRA_SESSION" 2>/dev/null; then
  tmux -f "$CONF" new-session -d -s "$INFRA_SESSION" -n bootstrap \
    || tmux has-session -t "$INFRA_SESSION" 2>/dev/null
fi

printf -v ttyd_command 'env -u TMUX bash %q >>%q 2>&1' \
  "$DIR/bin/start-ttyd.sh" "$TTYD_LOG"
printf -v tunnel_command 'env -u TMUX bash %q >>%q 2>&1' \
  "$DIR/bin/tunnel.sh" "$TUNNEL_LOG"

ensure_window "$INFRA_SESSION" ttyd "$ttyd_command"
if ! wait_ttyd_ready; then
  # 已有窗口可能处于假活状态；仅自动重启一次。
  tmux respawn-window -k -t "${INFRA_SESSION}:ttyd" "$ttyd_command" 2>/dev/null || true
  if ! wait_ttyd_ready; then
    show_failure ttyd "$TTYD_LOG"
    exit 1
  fi
fi
echo "[cc-up] ttyd 健康检查通过"

ensure_window "$INFRA_SESSION" tunnel "$tunnel_command"
if ! wait_window_stable tunnel; then
  show_failure tunnel "$TUNNEL_LOG"
  exit 1
fi
if wait_public_ready; then
  echo "[cc-up] 公网链路健康检查通过"
else
  public_status=$?
  if [ "$public_status" -eq 2 ]; then
    echo "[cc-up] 警告：未配置 PUBLIC_URL，仅确认隧道进程仍在运行" >&2
  elif [ "$public_status" -eq 3 ]; then
    echo "[cc-up] 警告：PUBLIC_URL 被外层认证拦截，无法无凭据确认 upstream" >&2
  else
    show_failure "公网链路" "$TUNNEL_LOG"
    exit 1
  fi
fi

tmux kill-window -t "${INFRA_SESSION}:bootstrap" 2>/dev/null || true
echo "[cc-up] 启动完成；隧道模式：${TUNNEL_MODE:-ssh}"
echo "[cc-up] 日志目录：$STATE_DIR"
