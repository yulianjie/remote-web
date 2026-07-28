# 公网机器：让 sshd 多监听一个 12433 端口

## 背景
内网机器出口禁了 22，但放行 12433 等高位端口（已实测）。
所以不用 sslh、不碰 443：只让公网机器的 sshd **额外监听 12433**，隧道走它即可。
网页 HTTPS 仍走 443（caddy/nginx），互不影响。

## 1. 让 sshd 监听 12433
编辑 `/etc/ssh/sshd_config`，在 `Port 22` 下面加一行：
```
Port 22
Port 12433
```
重载：
```
sshd -t && systemctl reload sshd     # 有的发行版服务名是 ssh
ss -tlnp | grep -E ':(22|12433)'     # 应看到两个端口都在听
```

## 2. 放行防火墙 / 云安全组
- 云控制台安全组：入方向放行 TCP **12433**（对内网机器出口 IP 或 0.0.0.0/0）
- 若开了本机防火墙：
  ```
  ufw allow 12433/tcp        # Ubuntu
  # 或 firewall-cmd --permanent --add-port=12433/tcp && firewall-cmd --reload
  ```

## 3. 免密登录
`~/remote-web/id_ed25519` 是连接公网机器用的密钥，其公钥需提前加入公网机器的授权列表。

## 4. 部署网页反代（走443，不受影响）
用同目录 `Caddyfile` 或 `nginx-claude.conf`，反代到 `127.0.0.1:39681`。
（隧道启动后该端口才会出现。）

## 5. 验证（隧道启动后，在公网机器本地）
```
ss -tlnp | grep 39681               # 127.0.0.1:39681 在听 = 隧道通了
curl -I http://127.0.0.1:39681      # 返回 401 = ttyd 认证生效
```
