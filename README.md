# Remote Web for Claude Code

在浏览器或手机上安全访问本机 Claude Code 会话。统一实现包含：

- ttyd 网页终端与 tmux 持久会话；
- `ssh` 和 `chisel` 两种反向隧道，使用一个配置项切换；
- systemd 用户服务和无 systemd/容器两种启动方式；
- 移动端工具栏、连接状态提示和页面重建脚本。

## 架构

```text
浏览器 ── HTTPS ──> 公网反向代理 ──> 反向数据端口
                                           ▲
                                           │ SSH 或 chisel 隧道
                                           │
本机 Claude <── tmux <── ttyd (127.0.0.1)
```

公网反向数据端口应只绑定 `127.0.0.1`，不能直接暴露在互联网。

## 快速开始

需要 Linux 环境以及 `bash`、`tmux`、`ttyd`、`curl`、`perl` 和 `python3`。
按隧道模式额外安装：

- `ssh`：`autossh` 和可免密登录公网机器的 SSH 私钥；
- `chisel`：本机与公网机器均安装 `chisel`。

首次配置：

```bash
git clone https://github.com/yulianjie/remote-web.git ~/remote-web
cd ~/remote-web
cp config.example.sh config.sh
chmod 600 config.sh
chmod +x bin/*.sh
$EDITOR config.sh
bash bin/check-config.sh
```

`config.sh` 中只需选择一个隧道：

```bash
TUNNEL_MODE="ssh"       # 或 chisel
```

### 启动方式 A：systemd 用户服务

适合普通 Linux 主机：

```bash
mkdir -p ~/.config/systemd/user
cp systemd/*.service ~/.config/systemd/user/
systemctl --user daemon-reload
systemctl --user enable --now claude-base claude-ttyd claude-tunnel
```

这些单元默认项目位于 `~/remote-web`。

### 启动方式 B：tmux 一键启动

适合容器、无 systemd 环境或手动启动：

```bash
bash ~/remote-web/bin/cc-up.sh
```

该命令可重复执行；ttyd 和隧道托管在 `cc-infra` tmux 会话中。

## 公网机器

根据 `TUNNEL_MODE` 选择部署文件：

- SSH：`public-server/nginx-claude.conf` 或 `public-server/Caddyfile`；
- chisel：`public-server/nginx-chisel.conf` 或 `public-server/Caddyfile.chisel`，
  并部署 `public-server/chisel-server.service`。

完整说明见 [public-server/README.md](public-server/README.md)。

## 日常使用

```bash
# 新建 Claude 窗口
bin/claude-new.sh 项目名 ~/code/项目名

# 查看服务（systemd）
systemctl --user status claude-base claude-ttyd claude-tunnel

# 查看服务（tmux 模式）
tmux list-windows -t cc-infra
tail -f /tmp/cc-ttyd.log
tail -f /tmp/cc-tunnel.log

# 修改 ttyd 密码
bin/change-password.sh '新的强密码'

# ttyd 升级后重建定制页面
bin/rebuild-index.sh
```

网页端使用 `Ctrl-b` 前缀管理 tmux；移动端也可以使用底部工具栏。
更详细的快捷键与排障见 [使用手册.md](使用手册.md)。

## 安全

- `config.sh`、私钥、Cookie 密钥和 htpasswd 已写入 `.gitignore`，不要提交。
- ttyd 只监听本机回环地址，公网访问必须经过 HTTPS。
- chisel 的控制端口与反向数据端口必须不同，且都应只监听回环地址。
- 地址与口令一旦泄露，等同于泄露本机 Shell；应立即轮换全部相关凭据。

更完整的安全边界与漏洞报告方式见 [SECURITY.md](SECURITY.md)。
