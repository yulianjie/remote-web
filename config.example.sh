# Claude Remote 配置模板
# 复制为 config.sh 后填写。config.sh 已被 .gitignore 忽略。

# ssh：通过 SSH 反向端口转发；chisel：通过 HTTPS/WebSocket 穿透。
TUNNEL_MODE="ssh"

# ttyd 与 tmux
TTYD_PORT="7681"
TTYD_USER="admin"
TTYD_PASS="请替换为强密码"
TMUX_SESSION="claude"
INFRA_SESSION="cc-infra"

# 公网机器上的反向数据端口。只应绑定 127.0.0.1，再由 HTTPS 反代。
REMOTE_BIND="127.0.0.1"
REMOTE_PORT="39681"

# SSH 隧道配置（TUNNEL_MODE=ssh 时使用）
PUBLIC_IP="203.0.113.10"
SSH_USER="remote"
SSH_PORT="22"
SSH_KEY="$HOME/remote-web/id_ed25519"

# chisel 隧道配置（TUNNEL_MODE=chisel 时使用）
CHISEL_DOMAIN="cc.example.com"
CHISEL_PATH="/tunnel-change-me"
CHISEL_AUTH="user:请替换为随机长口令"
# chisel server 自身的控制端口，不能与 REMOTE_PORT 相同。
CHISEL_SERVER_LOCAL_PORT="39682"
