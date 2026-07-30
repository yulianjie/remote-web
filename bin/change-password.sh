#!/usr/bin/env bash
# 修改本机 ttyd 密码，并重启当前采用的进程管理方式。
# 公网反代的独立认证应使用自己的口令，不在这里远程修改。
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$DIR/config.sh"

usage() {
  echo "用法：$0 [--stdin]" >&2
  echo "默认在终端中隐藏输入并要求确认；自动化可通过标准输入传入一次。" >&2
}

NEWPASS=""
case "${1:-}" in
  "")
    [ "$#" -eq 0 ] || { usage; exit 1; }
    printf "输入新的 ttyd 密码：" >&2
    IFS= read -r -s NEWPASS
    printf "\n再次输入：" >&2
    IFS= read -r -s CONFIRM
    printf "\n" >&2
    [ "$NEWPASS" = "$CONFIRM" ] || {
      echo "两次输入不一致。" >&2
      exit 1
    }
    unset CONFIRM
    ;;
  --stdin)
    [ "$#" -eq 1 ] || { usage; exit 1; }
    IFS= read -r NEWPASS
    ;;
  -h|--help)
    usage
    exit 0
    ;;
  *)
    echo "拒绝从命令行参数读取密码，避免进入 Shell 历史和进程列表。" >&2
    usage
    exit 1
    ;;
esac

[ -n "$NEWPASS" ] || {
  echo "密码不能为空。" >&2
  exit 1
}
[ "${#NEWPASS}" -ge 16 ] || {
  echo "密码至少需要 16 个字符，建议使用 20 位以上随机值。" >&2
  exit 1
}
if [[ "$NEWPASS" =~ [[:cntrl:]] ]]; then
  echo "密码不能包含控制字符。" >&2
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
  if ! systemctl --user restart claude-ttyd; then
    echo "密码已写入 config.sh，但 claude-ttyd 重启失败；请检查 journalctl。" >&2
    exit 1
  fi
  echo "✓ 已更新密码并重启 claude-ttyd。"
elif command -v tmux >/dev/null 2>&1 \
  && tmux has-session -t "${INFRA_SESSION:-cc-infra}" 2>/dev/null; then
  tmux kill-window -t "${INFRA_SESSION:-cc-infra}:ttyd" 2>/dev/null || true
  if ! "$DIR/bin/cc-up.sh"; then
    echo "密码已写入 config.sh，但 tmux 中的 ttyd 重启失败；请检查状态日志。" >&2
    exit 1
  fi
  echo "✓ 已更新密码并重启 tmux 中的 ttyd。"
else
  echo "✓ 已更新密码。当前未检测到运行中的 ttyd，请手动启动。"
fi
