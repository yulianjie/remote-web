# 公网机器部署

公网机器只负责接收反向隧道并提供 HTTPS，不运行 Claude Code。

## 共同原则

- 反向数据端口必须只监听 `127.0.0.1`；
- nginx/Caddy 必须支持 WebSocket；
- 模板中的域名、端口、路径和证书位置要与 `config.sh` 一致；
- chisel 控制端口与反向数据端口不能相同。

默认示例使用：

```text
反向数据端口 REMOTE_PORT=39681
chisel 控制端口 CHISEL_SERVER_LOCAL_PORT=39682
```

## SSH 模式

1. 确保本机能使用密钥免密登录公网机器；
2. 公网 sshd 允许 TCP 转发；
3. 使用 `nginx-claude.conf` 或 `Caddyfile` 配置 HTTPS；
4. 本机 `TUNNEL_MODE="ssh"` 后启动 `claude-tunnel` 或 `cc-up.sh`。

验证：

```bash
ss -tlnp | grep 39681
curl -I http://127.0.0.1:39681/
```

需要额外 SSH 端口时，可参考 `sshd-12433-setup.md`。

## chisel 模式

1. 安装 chisel；
2. 修改并安装 `chisel-server.service`；
3. 使用 `nginx-chisel.conf` 或 `Caddyfile.chisel`；
4. 将相同的域名、控制路径和认证写入本机 `config.sh`；
5. 本机 `TUNNEL_MODE="chisel"` 后启动隧道。

```bash
cp chisel-server.service /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now chisel-server
systemctl status chisel-server
```

验证：

```bash
ss -tlnp | grep 39682   # chisel server 控制口
ss -tlnp | grep 39681   # 客户端连上后出现的反向数据口
curl -I http://127.0.0.1:39681/
```

## 反向代理验证

配置完成后先做语法检查，再重载：

```bash
nginx -t && systemctl reload nginx
# 或
caddy validate --config /etc/caddy/Caddyfile && systemctl reload caddy
```

外网打开 HTTPS 地址后应先看到认证，再进入 ttyd。若页面出现但终端不连接，
优先检查 WebSocket Upgrade 头和本机隧道日志。

`apply-cookie-auth.py` 是 SSH/nginx 部署的可选兼容工具，用于少数移动浏览器
无法给 `/ws` 发送 Basic Auth 的场景。运行前必须备份 vhost，运行后必须先执行
`nginx -t`；chisel 模板默认不使用它。
