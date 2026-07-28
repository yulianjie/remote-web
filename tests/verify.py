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
if marker in html:
    start = html.index(marker) + len(marker)
    end = html.find("</script>", start)
    check(end >= 0, "toolbar script must have a closing tag")
    if end >= 0:
        check(html[start:end].strip() == toolbar, "embedded toolbar differs from source")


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


# systemd units should work from the repository's default clone directory.
for unit in (ROOT / "systemd").glob("*.service"):
    text = unit.read_text(encoding="utf-8")
    match = re.search(r"^ExecStart=%h/remote-web/(.+)$", text, re.MULTILINE)
    check(match is not None, f"{unit.name} has an unexpected ExecStart")
    if match:
        check((ROOT / match.group(1)).is_file(), f"{unit.name} target does not exist")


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
