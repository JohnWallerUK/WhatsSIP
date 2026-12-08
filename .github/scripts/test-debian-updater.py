import importlib.util
import subprocess
import tempfile
import unittest
from datetime import datetime
from pathlib import Path
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("auto_update", "installers/linux/auto-update.py")
updater = importlib.util.module_from_spec(spec)
spec.loader.exec_module(updater)


class DebianUpdaterTest(unittest.TestCase):
    def test_schedule_runs_only_in_the_chosen_minute_once_daily(self):
        now = datetime(2026, 12, 8, 3, 15)
        self.assertTrue(updater.scheduled_today("03:15", now, "2026-12-07"))
        self.assertFalse(updater.scheduled_today("03:15", now, "2026-12-08"))
        self.assertFalse(updater.scheduled_today("03:14", now, ""))
        self.assertFalse(updater.scheduled_today(None, now, ""))

    def test_rejects_unattested_package_before_install(self):
        with tempfile.TemporaryDirectory() as temp:
            candidate = Path(temp) / "candidate.deb"

            def run(*args, **kwargs):
                if args[0] == "curl":
                    candidate.write_bytes(b"candidate")
                elif args[:3] == ("gh", "attestation", "verify"):
                    raise subprocess.CalledProcessError(1, args)
                else:
                    self.fail(f"Ran an unexpected command: {args}")

            release = {"tag_name": "v2.0.0", "assets": [{"name": updater.FILENAME, "size": 9}, {"name": updater.BUNDLE, "size": 30}]}
            with patch.object(updater, "run", side_effect=run):
                with self.assertRaises(subprocess.CalledProcessError):
                    updater.download_package(release, candidate)

    def test_failed_health_check_restores_old_files_and_package(self):
        with tempfile.TemporaryDirectory() as temp:
            base = Path(temp)
            root = base / "updater"
            root.mkdir()
            managed = (base / "lib" / "whatssip", base / "etc" / "whatssip")
            for path in managed:
                path.mkdir(parents=True)
                (path / "fixture").write_text("original")
            candidate, previous = base / "candidate.deb", base / "previous.deb"
            candidate.write_bytes(b"new")
            previous.write_bytes(b"old")
            used = []

            def run(*args, **kwargs):
                if args[0] == "cp":
                    return subprocess.run(args, check=True).stdout
                self.assertEqual(args[0], "systemctl")

            def install(package):
                used.append(package.read_bytes())
                if used[-1] == b"new":
                    for path in managed:
                        (path / "fixture").write_text("changed")

            with patch.multiple(updater, ROOT=root, TRANSACTION=root / "pending", MANAGED_PATHS=managed), \
                patch.object(updater, "run", side_effect=run), \
                patch.object(updater, "install_package", side_effect=install), \
                patch.object(updater, "dashboard_ready", side_effect=[RuntimeError("not ready"), None]):
                with self.assertRaisesRegex(RuntimeError, "not ready"):
                    updater.apply(candidate, previous)
            self.assertEqual(used, [b"new", b"old"])
            self.assertFalse((root / "pending").exists())
            for path in managed:
                self.assertEqual((path / "fixture").read_text(), "original")


if __name__ == "__main__":
    unittest.main()
