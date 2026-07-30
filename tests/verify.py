#!/usr/bin/env python3
"""Repository-level static consistency checks."""

from __future__ import annotations

from pathlib import Path
import re


ROOT = Path(__file__).resolve().parents[1]
errors: list[str] = []


def check(condition: bool, message: str) -> None:
    if not condition:
        errors.append(message)


def read(relative: str) -> str:
    return (ROOT / relative).read_text(encoding="utf-8")


# The checked-in ttyd page must contain exactly the maintained toolbar source.
html = read("index.html")
toolbar = read("mobile-toolbar.js").strip()
marker = '<script id="cc-mobile-toolbar">'
check(html.count(marker) == 1, "index.html must contain one toolbar marker")
check(html.count('name="viewport"') == 1, "index.html must contain one viewport")
check("viewport-fit=cover" in html, "viewport must support safe-area layout")
check("user-scalable=no" not in html, "viewport must not disable user zoom")
check("maximum-scale=1" not in html, "viewport must not cap user zoom")
check(
    'addEventListener("contextmenu"' not in html,
    "index.html must not disable the browser context menu",
)
if marker in html:
    start = html.index(marker) + len(marker)
    end = html.find("</script>", start)
    check(end >= 0, "toolbar script must have a closing tag")
    if end >= 0:
        check(html[start:end].strip() == toolbar, "embedded toolbar differs from source")
check("._core" not in toolbar, "toolbar must not depend on xterm private APIs")
check(
    'typeof terminal.input !== "function"' in toolbar,
    "toolbar must use the public xterm input API",
)
check(
    'matchMedia("(max-width: 820px)")' in toolbar,
    "toolbar must use the maintained mobile breakpoint",
)


# Public proxy templates must stay aligned with config.example.sh.
config = read("config.example.sh")


def config_value(name: str) -> str:
    match = re.search(rf'^{re.escape(name)}="([^"]*)"$', config, re.MULTILINE)
    check(match is not None, f"missing {name} in config.example.sh")
    return match.group(1) if match else ""


data_port = config_value("REMOTE_PORT")
control_port = config_value("CHISEL_SERVER_LOCAL_PORT")
chisel_path = config_value("CHISEL_PATH")
check(data_port != control_port, "chisel control and data ports must differ")
check(
    "CHISEL_FINGERPRINT=" in config,
    "config.example.sh must document CHISEL_FINGERPRINT",
)
check("PUBLIC_URL=" in config, "config.example.sh must document PUBLIC_URL")

for path in (
    "public-server/nginx-claude.conf",
    "public-server/nginx-chisel.conf",
    "public-server/Caddyfile",
    "public-server/Caddyfile.chisel",
):
    check(f"127.0.0.1:{data_port}" in read(path), f"{path} has the wrong data port")

for path in (
    "public-server/nginx-chisel.conf",
    "public-server/Caddyfile.chisel",
    "public-server/chisel-server.service",
):
    check(control_port in read(path), f"{path} has the wrong control port")

for path in ("public-server/nginx-chisel.conf", "public-server/Caddyfile.chisel"):
    check(chisel_path in read(path), f"{path} has the wrong chisel path")
check(
    data_port in read("public-server/chisel-users.example.json"),
    "chisel authfile example has the wrong reverse data port",
)

check("-O" in read("bin/start-ttyd.sh"), "ttyd must enable origin checks")
check(
    "--fingerprint" in read("bin/chisel-client.sh"),
    "chisel client must pin the server fingerprint",
)
check(
    '--auth "$CHISEL_AUTH"' not in read("bin/chisel-client.sh"),
    "chisel auth must not be exposed in process arguments",
)
check(
    "--authfile" in read("public-server/chisel-server.service"),
    "chisel server must use a restricted authfile",
)
check(
    "--keyfile" in read("public-server/chisel-server.service"),
    "chisel server must use a persistent host key",
)
check(
    "#UPSTREAM-AUTH START" in read("public-server/nginx-claude.conf"),
    "nginx SSH template must expose the upstream auth marker",
)
check(
    'curl -s --max-time 20' not in read("bin/rebuild-index.sh"),
    "index rebuild must not use the old direct-overwrite fetch",
)
check(
    'mv -f "$RAW" "$OUT"' in read("bin/rebuild-index.sh"),
    "index rebuild must atomically replace the validated page",
)
check(
    "拒绝从命令行参数读取密码" in read("bin/change-password.sh"),
    "password changes must reject positional secrets",
)


# systemd units should work from the repository's default clone directory.
for unit in (ROOT / "systemd").glob("*.service"):
    text = unit.read_text(encoding="utf-8")
    match = re.search(r"^ExecStart=%h/remote-web/(.+)$", text, re.MULTILINE)
    check(match is not None, f"{unit.name} has an unexpected ExecStart")
    if match:
        check((ROOT / match.group(1)).is_file(), f"{unit.name} target does not exist")
    check(
        "ExecStartPre=%h/remote-web/bin/check-config.sh" in text,
        f"{unit.name} must run the configuration preflight",
    )


# Avoid reintroducing paths from either pre-merge implementation.
forbidden_paths = (
    "claude-" + "remote-web",
    "~/" + "claude-" + "remote",
    "%h/" + "claude-" + "remote",
)
for path in ROOT.rglob("*"):
    if not path.is_file() or ".git" in path.parts or ".merge-backup" in path.parts:
        continue
    if path.name in {"config.sh", "id_ed25519", ".cookie_secret", ".htpasswd"}:
        continue
    if path == ROOT / "index.html":
        text = html
    else:
        try:
            text = path.read_text(encoding="utf-8")
        except UnicodeDecodeError:
            continue
    for forbidden in forbidden_paths:
        check(forbidden not in text, f"{path.relative_to(ROOT)} has an old path")


if errors:
    raise SystemExit("\n".join(f"ERROR: {message}" for message in errors))
print("repository verification passed")
