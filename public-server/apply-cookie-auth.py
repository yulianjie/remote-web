#!/usr/bin/env python3
"""向带 SERVER-BLOCK 标记的 nginx 配置写入可选 Cookie 认证段。

这是兼容部分移动浏览器 WebSocket 认证行为的高级工具。默认部署不需要它。
运行前应备份 nginx 配置，并在写入后执行 nginx -t。
"""

from __future__ import annotations

import argparse
import base64
from pathlib import Path
import re


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--config", type=Path, required=True, help="nginx vhost 配置")
    parser.add_argument("--secret", required=True, help="随机 Cookie 值")
    parser.add_argument("--htpasswd", required=True, help="nginx 可读的 htpasswd 路径")
    parser.add_argument("--credential", required=True, help="注入给 ttyd 的 user:password")
    parser.add_argument(
        "--upstream",
        default="http://127.0.0.1:39681",
        help="ttyd 的公网机回环 upstream",
    )
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    encoded = base64.b64encode(args.credential.encode()).decode()
    block = f"""    #SERVER-BLOCK START
    auth_basic "Claude Remote";
    auth_basic_user_file {args.htpasswd};
    add_header Set-Cookie "ccauth={args.secret}; Path=/; Secure; HttpOnly; SameSite=Lax";

    location = /ws {{
        auth_basic off;
        if ($cookie_ccauth != "{args.secret}") {{ return 401; }}
        proxy_pass {args.upstream};
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection $connection_upgrade;
        proxy_set_header Authorization "Basic {encoded}";
        proxy_set_header Host $http_host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
    }}
    #SERVER-BLOCK END"""

    text = args.config.read_text(encoding="utf-8")
    pattern = re.compile(
        r"    #SERVER-BLOCK START.*?    #SERVER-BLOCK END",
        re.DOTALL,
    )
    updated, count = pattern.subn(lambda _: block, text, count=1)
    if count != 1:
        raise SystemExit("未找到唯一的 SERVER-BLOCK 标记")
    args.config.write_text(updated, encoding="utf-8")
    print("已更新 Cookie 认证段；请执行 nginx -t 后再 reload。")


if __name__ == "__main__":
    main()
