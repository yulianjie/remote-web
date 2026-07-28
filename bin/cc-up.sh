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

command -v tmux >/dev/null 2>&1 || {
  echo "未安装 tmux。" >&2
  exit 1
}

ensure_window() {
  local session="$1" name="$2" command="$3"
  if tmux list-windows -t "$session" -F '#{window_name}' 2>/dev/null | grep -Fxq "$name"; then
    if [ "$(tmux display-message -p -t "${session}:${name}" '#{pane_dead}')" = "1" ]; then
      tmux respawn-window -k -t "${session}:${name}" "$command"
      echo "[cc-up] 已重启 $name"
    else
      echo "[cc-up] $name 已在运行"
    fi
  else
    tmux new-window -d -t "$session" -n "$name" "$command"
    echo "[cc-up] 已启动 $name"
  fi
}

# 业务会话：承载所有 Claude/Shell 窗口。
tmux has-session -t "$TMUX_SESSION" 2>/dev/null \
  || tmux -f "$CONF" new-session -d -s "$TMUX_SESSION" -n home

# 基础设施会话：先创建占位窗口，再以统一逻辑拉起两个组件。
if ! tmux has-session -t "$INFRA_SESSION" 2>/dev/null; then
  tmux -f "$CONF" new-session -d -s "$INFRA_SESSION" -n bootstrap
fi

ensure_window "$INFRA_SESSION" ttyd \
  "env -u TMUX bash '$DIR/bin/start-ttyd.sh' >>/tmp/cc-ttyd.log 2>&1"
ensure_window "$INFRA_SESSION" tunnel \
  "env -u TMUX bash '$DIR/bin/tunnel.sh' >>/tmp/cc-tunnel.log 2>&1"

tmux kill-window -t "${INFRA_SESSION}:bootstrap" 2>/dev/null || true
echo "[cc-up] 完成；隧道模式：${TUNNEL_MODE:-ssh}"
