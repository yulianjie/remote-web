# 公网机器部署

公网机器只负责接收反向隧道并提供 HTTPS，不运行 Claude Code。

## 共同原则

- 反向数据端口必须只监听 `127.0.0.1`；
- nginx/Caddy 必须支持 WebSocket；
- 模板中的域名、端口、路径和证书位置要与 `config.sh` 一致；
- chisel 控制端口与反向数据端口不能相同；
- nginx 模板包含基础限流；Caddy 部署应通过防火墙、上游 WAF 或认证网关
  实现等价限制。

默认示例使用：

```text
反向数据端口 REMOTE_PORT=39681
chisel 控制端口 CHISEL_SERVER_LOCAL_PORT=39682
```

## SSH 模式

1. 确保本机能使用密钥免密登录公网机器；
2. 公网 sshd 只允许该密钥监听指定的回环反向端口；
3. 使用 `nginx-claude.conf` 或 `Caddyfile` 配置 HTTPS；
4. 本机 `TUNNEL_MODE="ssh"` 后启动 `claude-tunnel` 或 `cc-up.sh`。

推荐的 `authorized_keys` 限制（端口按实际配置修改）：

```text
restrict,port-forwarding,permitlisten="127.0.0.1:39681" ssh-ed25519 AAAA... remote-web
```

本机必须通过可信渠道核验公网机器 SSH 主机指纹，并保持
`SSH_STRICT_HOST_KEY_CHECKING="yes"`。

验证：

```bash
ss -tlnp | grep 39681
curl -I http://127.0.0.1:39681/
```

需要额外 SSH 端口时，可参考 `sshd-12433-setup.md`。

## chisel 模式

1. 安装 chisel；
2. 生成并持久化服务端 keyfile；
3. 从 `chisel-users.example.json` 创建只允许目标反向端口的 authfile；
4. 修改并安装 `chisel-server.service`；
5. 使用 `nginx-chisel.conf` 或 `Caddyfile.chisel`；
6. 将相同的域名、控制路径和认证写入本机 `config.sh`；
7. 从服务日志核验 fingerprint，写入本机 `CHISEL_FINGERPRINT`；
8. 本机 `TUNNEL_MODE="chisel"` 后启动隧道。

```bash
install -d -m 700 /etc/chisel
chisel server --keygen /etc/chisel/server.key
chmod 600 /etc/chisel/server.key
install -m 600 chisel-users.example.json /etc/chisel/users.json
# 编辑 users.json：修改 user:password，但保留最小权限地址规则

cp chisel-server.service /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now chisel-server
systemctl status chisel-server
journalctl -u chisel-server -n 30 --no-pager  # 复制并核验 Fingerprint
```

`server.key` 不得在升级或重启时重新生成；否则 fingerprint 会变化，客户端应拒绝
连接。发生这种情况时先核验公网机器，不要直接接受新指纹。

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
无法给 `/ws` 发送 Basic Auth 的场景。它会同时给 HTML 和 WebSocket upstream
注入 ttyd 凭据，避免外层 Basic Auth 与 ttyd 密码必须相同。

秘密必须放在 `0600` 文件中，不得作为命令行参数传递：

```bash
umask 077
openssl rand -hex 32 > /etc/nginx/remote-web-cookie-secret
read -r -s -p '输入 ttyd user:password: ' TTYD_CREDENTIAL; echo
printf '%s\n' "$TTYD_CREDENTIAL" > /etc/nginx/remote-web-ttyd-credential
unset TTYD_CREDENTIAL

python3 apply-cookie-auth.py \
  --config /etc/nginx/conf.d/claude.conf \
  --secret-file /etc/nginx/remote-web-cookie-secret \
  --credential-file /etc/nginx/remote-web-ttyd-credential \
  --htpasswd /etc/nginx/remote-web.htpasswd
nginx -t && systemctl reload nginx
```

工具会原子写入配置并将权限设为 `0600`，但不会替你执行 reload。chisel 模板
默认不使用它。
