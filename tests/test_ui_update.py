import functools
import http.server
import os
from pathlib import Path
import subprocess
import tempfile
import threading
import unittest


ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts" / "update-ui.sh"


class UpdateUITest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(dir=ROOT)
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.target = self.root / "target"
        self.target.mkdir()
        self.backups = self.root / "backups"
        self.handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=self.target)
        self.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), self.handler)
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.thread.join)
        self.addCleanup(self.server.shutdown)

    def run_update(self, url=None):
        env = os.environ.copy()
        env.update(UI_TARGET_DIR=str(self.target), UI_BACKUP_DIR=str(self.backups),
                   UI_BASE_URL=url or f"http://127.0.0.1:{self.server.server_port}")
        return subprocess.run(["bash", str(SCRIPT)], env=env, capture_output=True, text=True)

    def test_success_and_private_backup(self):
        for name in ("index.html", "favicon.svg"):
            (self.target / name).write_bytes(b"old " + name.encode())
        result = self.run_update()
        self.assertEqual(result.returncode, 0, result.stderr)
        backup, = self.backups.iterdir()
        self.assertEqual(backup.stat().st_mode & 0o777, 0o700)
        for name in ("index.html", "favicon.svg"):
            self.assertEqual((backup / name).read_bytes(), b"old " + name.encode())
            self.assertEqual((self.target / name).read_bytes(), (ROOT / "web" / name).read_bytes())

    def test_verification_failure_restores_and_removes_new_file(self):
        (self.target / "index.html").write_bytes(b"previous")
        result = self.run_update(f"http://127.0.0.1:{self.server.server_port}/missing")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual((self.target / "index.html").read_bytes(), b"previous")
        self.assertFalse((self.target / "favicon.svg").exists())
        self.assertFalse(list(self.target.glob(".pager-ui.*")))

    def test_served_byte_mismatch_rolls_back(self):
        other = self.root / "other"
        other.mkdir()
        (other / "index.html").write_bytes(b"wrong")
        self.server.RequestHandlerClass = functools.partial(http.server.SimpleHTTPRequestHandler, directory=other)
        (self.target / "index.html").write_bytes(b"previous")
        result = self.run_update()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Served bytes differ", result.stderr)
        self.assertEqual((self.target / "index.html").read_bytes(), b"previous")


if __name__ == "__main__":
    unittest.main()
