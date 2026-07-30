#!/usr/bin/env python3
from __future__ import annotations

import os
from pathlib import Path
import stat
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "public-server" / "apply-cookie-auth.py"
TEMPLATE = ROOT / "public-server" / "nginx-claude.conf"


class ApplyCookieAuthTests(unittest.TestCase):
    def run_tool(self, directory: Path, secret: str) -> subprocess.CompletedProcess[str]:
        config = directory / "nginx.conf"
        config.write_text(TEMPLATE.read_text(encoding="utf-8"), encoding="utf-8")
        secret_file = directory / "cookie-secret"
        credential_file = directory / "ttyd-credential"
        secret_file.write_text(secret + "\n", encoding="utf-8")
        credential_file.write_text(
            "ttyd-user:a-very-long-ttyd-password\n",
            encoding="utf-8",
        )
        os.chmod(secret_file, 0o600)
        os.chmod(credential_file, 0o600)
        return subprocess.run(
            [
                sys.executable,
                str(SCRIPT),
                "--config",
                str(config),
                "--secret-file",
                str(secret_file),
                "--credential-file",
                str(credential_file),
                "--htpasswd",
                str((directory / "remote-web.htpasswd").resolve()),
            ],
            check=False,
            capture_output=True,
            text=True,
        )

    def test_injects_both_html_and_websocket_upstream_auth(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            result = self.run_tool(directory, "A_secure-cookie-secret_1234567890")
            self.assertEqual(result.returncode, 0, result.stderr)
            output = (directory / "nginx.conf").read_text(encoding="utf-8")
            self.assertEqual(output.count('proxy_set_header Authorization "Basic '), 2)
            self.assertNotIn("a-very-long-ttyd-password", output)
            self.assertIn("SameSite=Strict", output)
            self.assertIn("auth_basic_user_file", output)
            if os.name == "posix":
                self.assertEqual(
                    stat.S_IMODE((directory / "nginx.conf").stat().st_mode),
                    0o600,
                )

    def test_rejects_unsafe_cookie_secret_without_modifying_template(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            result = self.run_tool(directory, 'bad"; return 200; #')
            self.assertNotEqual(result.returncode, 0)
            self.assertEqual(
                (directory / "nginx.conf").read_text(encoding="utf-8"),
                TEMPLATE.read_text(encoding="utf-8"),
            )


if __name__ == "__main__":
    unittest.main()
