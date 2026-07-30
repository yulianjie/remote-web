#!/usr/bin/env bash
# 从当前 ttyd 抓取纯净页面，在临时文件中校验并注入移动端工具栏，最后原子替换。
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$DIR/index.html"
JS="$DIR/mobile-toolbar.js"
TMP_DIR=""
TMP_PID=""

for cmd in ttyd curl python3; do
  command -v "$cmd" >/dev/null 2>&1 || {
    echo "缺少依赖：$cmd" >&2
    exit 1
  }
done
[ -s "$JS" ] || {
  echo "移动工具栏源码不存在或为空：$JS" >&2
  exit 1
}

TMP_DIR="$(mktemp -d "$DIR/.rebuild-index.XXXXXX")"
RAW="$TMP_DIR/index.html"
LOG="$TMP_DIR/ttyd.log"

cleanup() {
  if [ -n "$TMP_PID" ]; then
    kill "$TMP_PID" 2>/dev/null || true
    wait "$TMP_PID" 2>/dev/null || true
  fi
  if [ -n "$TMP_DIR" ] && [[ "$TMP_DIR" == "$DIR"/.rebuild-index.* ]]; then
    rm -rf -- "$TMP_DIR"
  fi
}
trap cleanup EXIT

# 选择空闲回环端口；启动与绑定之间仍可能发生竞争，因此后续同时检查子进程和页面特征。
TMP_PORT="$(
  python3 - <<'PY'
import socket
with socket.socket() as sock:
    sock.bind(("127.0.0.1", 0))
    print(sock.getsockname()[1])
PY
)"

ttyd -i 127.0.0.1 -p "$TMP_PORT" -c tmp:tmp bash >"$LOG" 2>&1 &
TMP_PID=$!

FETCHED=0
for _ in {1..50}; do
  if ! kill -0 "$TMP_PID" 2>/dev/null; then
    echo "临时 ttyd 提前退出：" >&2
    tail -n 20 "$LOG" >&2 || true
    exit 1
  fi
  if curl --fail --silent --show-error --max-time 2 \
    -u tmp:tmp "http://127.0.0.1:${TMP_PORT}/" -o "$RAW"; then
    FETCHED=1
    break
  fi
  sleep 0.2
done
[ "$FETCHED" -eq 1 ] || {
  echo "等待临时 ttyd 就绪超时：" >&2
  tail -n 20 "$LOG" >&2 || true
  exit 1
}

kill "$TMP_PID" 2>/dev/null || true
wait "$TMP_PID" 2>/dev/null || true
TMP_PID=""

python3 - "$RAW" "$JS" <<'PY'
from __future__ import annotations

from pathlib import Path
import re
import sys

html_path = Path(sys.argv[1])
js_path = Path(sys.argv[2])
html = html_path.read_text(encoding="utf-8")
js = js_path.read_text(encoding="utf-8").strip()

if len(html.encode("utf-8")) < 100_000:
    raise SystemExit("抓取的 ttyd 页面异常过小")
for marker in ("terminal-container", "WebSocket", "</head>", "</body>"):
    if marker not in html:
        raise SystemExit(f"抓取的 ttyd 页面缺少特征：{marker}")
if html.count("</head>") != 1 or html.count("</body>") != 1:
    raise SystemExit("ttyd HTML 结构异常：head/body 结束标签数量不唯一")
if '<script id="cc-mobile-toolbar">' in html:
    raise SystemExit("抓到的页面已经包含工具栏，拒绝重复注入")
if "</script>" in js.lower():
    raise SystemExit("mobile-toolbar.js 不能包含 </script>，否则会截断内联脚本")

html = re.sub(
    r'<meta\s+[^>]*name=["\']viewport["\'][^>]*>\s*',
    "",
    html,
    flags=re.IGNORECASE,
)
viewport = (
    '<meta name="viewport" '
    'content="width=device-width, initial-scale=1.0, viewport-fit=cover">'
)
html = html.replace("</head>", viewport + "</head>", 1)
html = html.replace(
    "</body>",
    '<script id="cc-mobile-toolbar">\n' + js + "\n</script></body>",
    1,
)
html_path.write_text(html, encoding="utf-8", newline="\n")
PY

if ! grep -q 'name="viewport"' "$RAW" \
  || ! grep -q 'viewport-fit=cover' "$RAW" \
  || ! grep -q 'id="cc-mobile-toolbar"' "$RAW" \
  || grep -q 'user-scalable=no' "$RAW"; then
  echo "页面注入后的完整性检查失败。" >&2
  exit 1
fi

chmod 644 "$RAW"
mv -f "$RAW" "$OUT"
echo "重建成功 ✓ ($(wc -c < "$OUT") 字节，已原子替换)。"
echo "执行 systemctl --user restart claude-ttyd 生效。"
