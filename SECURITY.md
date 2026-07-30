# 安全策略

Remote Web 会把浏览器连接转发到本机 Shell。错误配置或凭据泄露可能导致本机被完全控制。

## 安全边界

- ttyd 和公网机器上的反向数据端口必须只监听 `127.0.0.1`；
- 公网入口必须使用 HTTPS，并限制可访问来源；
- ttyd 必须启用 WebSocket Origin 校验；
- `config.sh`、SSH 私钥、chisel 认证、Cookie 密钥和 htpasswd 不得提交；
- 建议为该服务使用独立的低权限系统用户和独立密钥；
- SSH 主机密钥应预先核验；反向隧道密钥应通过 `authorized_keys` 限制为指定端口转发；
- chisel server 必须持久化 host key，客户端必须校验 fingerprint，并通过 authfile
  只允许 `R:127.0.0.1:<REMOTE_PORT>`；
- 不要同时运行 systemd 与 tmux 两套进程管理方式。

口令不要作为脚本的位置参数传递。使用 `bin/change-password.sh` 的隐藏输入，
Cookie 兼容工具则只从权限为 `0600` 的文件读取秘密。

配置检查：

```bash
bash bin/check-config.sh
```

## 凭据泄露

若仓库、日志或终端输出中出现真实凭据，应立即：

1. 停止公网反向代理和隧道；
2. 轮换 ttyd 密码、chisel 认证和 SSH 密钥；
3. 检查公网机器、本机进程与登录日志；
4. 从 Git 历史中清除秘密并确认旧凭据已失效。

仅删除当前文件中的秘密并不足以消除泄露风险。

## 报告漏洞

请通过 GitHub 仓库的 **Security → Report a vulnerability** 私下报告。不要在公开 Issue
中粘贴域名、IP、配置文件、日志、令牌或私钥。
