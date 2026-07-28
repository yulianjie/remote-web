#!/usr/bin/env bash
# 修改本机 ttyd 密码，并重启当前采用的进程管理方式。
# 公网反代的独立认证应使用自己的口令，不在这里远程修改。
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$DIR/config.sh"

NEWPASS="${1:-}"
if [ -z "$NEWPASS" ]; then
  echo "用法：$0 '新的强密码'" >&2
  exit 1
fi
if [[ "$NEWPASS" == *$'\n'* || "$NEWPASS" == *$'\r'* ]]; then
  echo "密码不能包含换行符。" >&2
  exit 1
fi

export CC_NEW_PASSWORD="$NEWPASS"
python3 - "$DIR/config.sh" <<'PY'
import os
import pathlib
import re
import tempfile

path = pathlib.Path(__import__("sys").argv[1])
password = os.environ["CC_NEW_PASSWORD"]

def bash_double_quote(value: str) -> str:
    for old, new in (
        ("\\", "\\\\"),
        ('"', '\\"'),
        ("$", "\\$"),
        ("`", "\\`"),
    ):
        value = value.replace(old, new)
    return f'"{value}"'

text = path.read_text(encoding="utf-8")
replacement = "TTYD_PASS=" + bash_double_quote(password)
new_text, count = re.subn(
    r"^TTYD_PASS=.*$",
    lambda _: replacement,
    text,
    count=1,
    flags=re.MULTILINE,
)
if count != 1:
    raise SystemExit("config.sh 中未找到唯一的 TTYD_PASS")

fd, tmp_name = tempfile.mkstemp(prefix=".config.", dir=path.parent)
try:
    with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as handle:
        handle.write(new_text)
    os.chmod(tmp_name, 0o600)
    os.replace(tmp_name, path)
finally:
    if os.path.exists(tmp_name):
        os.unlink(tmp_name)
PY
unset CC_NEW_PASSWORD

if command -v systemctl >/dev/null 2>&1 \
  && systemctl --user is-active --quiet claude-ttyd 2>/dev/null; then
  systemctl --user restart claude-ttyd
  echo "✓ 已更新密码并重启 claude-ttyd。"
elif command -v tmux >/dev/null 2>&1 \
  && tmux has-session -t "${INFRA_SESSION:-cc-infra}" 2>/dev/null; then
  tmux kill-window -t "${INFRA_SESSION:-cc-infra}:ttyd" 2>/dev/null || true
  "$DIR/bin/cc-up.sh"
  echo "✓ 已更新密码并重启 tmux 中的 ttyd。"
else
  echo "✓ 已更新密码。当前未检测到运行中的 ttyd，请手动启动。"
fi
