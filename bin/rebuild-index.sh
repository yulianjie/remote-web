#!/usr/bin/env bash
# 重建自定义 index.html：从一个临时纯净 ttyd 抓原始页面，再注入：
#   1) 移动端 viewport   2) 禁用鼠标右键（放行触摸）   3) 移动端悬浮工具栏
# ttyd 升级后跑一次，然后 systemctl --user restart claude-ttyd
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$DIR/config.sh"
OUT="$DIR/index.html"
JS="$DIR/mobile-toolbar.js"
TMP_PORT=7690

# 起一个不带 -I 的纯净 ttyd，拿它的原始内置页面（避免自引用/重复注入）
ttyd -i 127.0.0.1 -p "$TMP_PORT" -c tmp:tmp bash >/tmp/ttyd-rebuild.log 2>&1 &
TMP_PID=$!
cleanup() {
  kill "$TMP_PID" 2>/dev/null || true
}
trap cleanup EXIT
sleep 2
curl -s --max-time 20 -u tmp:tmp "http://127.0.0.1:${TMP_PORT}/" -o "$OUT"
cleanup
trap - EXIT

SIZE=$(wc -c < "$OUT")
if [ "$SIZE" -lt 700000 ] || ! grep -q '</body>' "$OUT"; then
  echo "抓取原始页面不完整（$SIZE 字节）✗ —— 检查 ttyd 是否可用。"; exit 1
fi

# 1) viewport
perl -0pi -e 's{</head>}{<meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no"></head>} if !$vp++' "$OUT"
# 2) 禁用鼠标右键，放行触摸长按
perl -0pi -e 's{</body>}{<script>document.addEventListener("contextmenu",function(e){if(e.pointerType!=="touch"&&!(e.sourceCapabilities&&e.sourceCapabilities.firesTouchEvents)){e.preventDefault();}},{capture:true});</script></body>} if !$done++' "$OUT"
# 3) 移动端悬浮工具栏（内联注入，避免额外的鉴权请求）
python3 - "$OUT" "$JS" <<'PY'
import sys
html_path, js_path = sys.argv[1], sys.argv[2]
with open(js_path, encoding="utf-8") as f: js = f.read()
with open(html_path, encoding="utf-8") as f: html = f.read()
html = html.replace('</body>', '<script id="cc-mobile-toolbar">\n'+js+'\n</script></body>', 1)
with open(html_path, 'w', encoding="utf-8", newline="\n") as f: f.write(html)
PY

if grep -q 'name="viewport"' "$OUT" && grep -q 'addEventListener("contextmenu"' "$OUT" && grep -q 'id="cc-mobile-toolbar"' "$OUT"; then
  echo "重建成功 ✓ ($(wc -c < "$OUT") 字节, 含 viewport + 禁用右键 + 移动工具栏)。"
  echo "执行 systemctl --user restart claude-ttyd 生效。"
else
  echo "注入失败 ✗ —— 检查 HTML 结构是否变化。"; exit 1
fi
