#!/usr/bin/env python3
"""Safely inject optional nginx Cookie/WebSocket authentication.

Secrets are read from permission-restricted files so they do not appear in shell
history or process arguments. The nginx vhost is updated atomically.
"""

from __future__ import annotations

import argparse
import base64
import os
from pathlib import Path
import re
import stat
import tempfile
from urllib.parse import urlsplit


SERVER_PATTERN = re.compile(
    r"(?P<indent>[ \t]*)#SERVER-BLOCK START.*?"
    r"(?P=indent)#SERVER-BLOCK END",
    re.DOTALL,
)
UPSTREAM_PATTERN = re.compile(
    r"(?P<indent>[ \t]*)#UPSTREAM-AUTH START.*?"
    r"(?P=indent)#UPSTREAM-AUTH END",
    re.DOTALL,
)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--config", type=Path, required=True, help="nginx vhost 配置")
    parser.add_argument(
        "--secret-file",
        type=Path,
        required=True,
        help="只含随机 Cookie 值的 0600 文件",
    )
    parser.add_argument(
        "--credential-file",
        type=Path,
        required=True,
        help="只含 ttyd user:password 的 0600 文件",
    )
    parser.add_argument("--htpasswd", type=Path, required=True, help="nginx htpasswd 路径")
    parser.add_argument(
        "--upstream",
        default="http://127.0.0.1:39681",
        help="ttyd 的公网机回环 upstream",
    )
    return parser.parse_args()


def read_private_value(path: Path, label: str) -> str:
    if not path.is_file():
        raise SystemExit(f"{label}文件不存在：{path}")
    mode = stat.S_IMODE(path.stat().st_mode)
    if os.name == "posix" and mode & 0o077:
        raise SystemExit(f"{label}文件权限必须是 0600：{path} 当前为 {mode:o}")
    value = path.read_text(encoding="utf-8").rstrip("\r\n")
    if not value or any(char in value for char in "\r\n\x00"):
        raise SystemExit(f"{label}不能为空或包含控制字符")
    return value


def nginx_quote(value: str) -> str:
    escaped = value.replace("\\", "\\\\").replace('"', '\\"').replace("$", "\\$")
    return f'"{escaped}"'


def validate_upstream(value: str) -> str:
    try:
        parsed = urlsplit(value)
        port = parsed.port
    except ValueError as error:
        raise SystemExit(f"--upstream 不是有效 URL：{error}") from error
    if (
        parsed.scheme != "http"
        or parsed.hostname not in {"127.0.0.1", "localhost"}
        or port is None
        or parsed.path not in {"", "/"}
        or parsed.query
        or parsed.fragment
        or parsed.username
        or parsed.password
    ):
        raise SystemExit("--upstream 必须是带端口的 http://127.0.0.1 或 localhost")
    return value.rstrip("/")


def replace_unique(pattern: re.Pattern[str], text: str, replacement: str, label: str) -> str:
    if len(pattern.findall(text)) != 1:
        raise SystemExit(f"未找到唯一的 {label} 标记")
    return pattern.sub(replacement, text, count=1)


def atomic_write(path: Path, text: str) -> None:
    fd, temporary = tempfile.mkstemp(prefix=f".{path.name}.", dir=path.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as handle:
            handle.write(text)
        os.chmod(temporary, 0o600)
        os.replace(temporary, path)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


def main() -> None:
    args = parse_args()
    if not args.config.is_file():
        raise SystemExit(f"nginx 配置不存在：{args.config}")
    if not args.htpasswd.is_absolute():
        raise SystemExit("--htpasswd 必须使用绝对路径")

    secret = read_private_value(args.secret_file, "Cookie secret")
    credential = read_private_value(args.credential_file, "ttyd credential")
    if not re.fullmatch(r"[A-Za-z0-9_-]{32,}", secret):
        raise SystemExit("Cookie secret 至少 32 位，且只能包含字母、数字、_、-")
    if not re.fullmatch(r"[^:\s]+:.{16,}", credential):
        raise SystemExit("ttyd credential 必须是 user:password，密码至少 16 个字符")

    upstream = validate_upstream(args.upstream)
    encoded = base64.b64encode(credential.encode("utf-8")).decode("ascii")
    htpasswd = nginx_quote(str(args.htpasswd))

    server_block = f"""    #SERVER-BLOCK START
    auth_basic "Claude Remote";
    auth_basic_user_file {htpasswd};
    add_header Set-Cookie "ccauth={secret}; Path=/; Secure; HttpOnly; SameSite=Strict";

    location = /ws {{
        auth_basic off;
        if ($cookie_ccauth != "{secret}") {{ return 401; }}
        limit_req zone=remote_web_req burst=20 nodelay;
        limit_conn remote_web_conn 8;
        proxy_pass {upstream};
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection $connection_upgrade;
        proxy_set_header Authorization "Basic {encoded}";
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_read_timeout 86400s;
        proxy_send_timeout 86400s;
    }}
    #SERVER-BLOCK END"""
    upstream_block = f"""        #UPSTREAM-AUTH START
        proxy_set_header Authorization "Basic {encoded}";
        #UPSTREAM-AUTH END"""

    text = args.config.read_text(encoding="utf-8")
    text = replace_unique(SERVER_PATTERN, text, server_block, "SERVER-BLOCK")
    text = replace_unique(UPSTREAM_PATTERN, text, upstream_block, "UPSTREAM-AUTH")
    atomic_write(args.config, text)
    print("已原子更新 Cookie 认证段并将配置权限设为 0600。")
    print("请执行 nginx -t，确认通过后再 reload；失败时不要重载。")


if __name__ == "__main__":
    main()
