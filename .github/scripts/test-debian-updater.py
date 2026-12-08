import importlib.util
import json
import os
import subprocess
import tempfile
import unittest
from datetime import datetime
from pathlib import Path
from types import SimpleNamespace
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

    def test_manual_request_is_consumed_and_requires_a_release_tag(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "manual-update.json"
            with patch.object(updater, "MANUAL_UPDATE", path), \
                patch.object(updater.pwd, "getpwnam", return_value=SimpleNamespace(pw_uid=os.getuid())):
                self.assertIsNone(updater.take_manual_update())
                path.write_text(json.dumps("v2.0.0-1"))
                path.chmod(0o600)
                self.assertEqual(updater.take_manual_update(), "v2.0.0-1")
                self.assertFalse(path.exists())
                path.write_text(json.dumps("../unsigned.deb"))
                path.chmod(0o600)
                with self.assertRaisesRegex(ValueError, "Invalid requested"):
                    updater.take_manual_update()
                self.assertFalse(path.exists())

    def test_manual_update_verifies_the_requested_version_and_rollback(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            root.chmod(0o700)
            release = {"tag_name": "v2.0.0-1"}
            with patch.multiple(updater, ROOT=root, TRANSACTION=root / "pending"), \
                patch.object(updater.os, "geteuid", return_value=0), \
                patch.object(Path, "stat", return_value=SimpleNamespace(st_uid=0, st_mode=0o40700)), \
                patch.object(Path, "exists", return_value=False), \
                patch.object(updater, "take_manual_update", side_effect=["v2.0.0-1", "v1.5.0-1"]), \
                patch.object(updater, "configured_time") as schedule, \
                patch.object(updater, "run", side_effect=["amd64", "1.0.0-1", "amd64", "1.0.0-1"]), \
                patch.object(updater, "download", return_value=json.dumps(release)), \
                patch.object(updater.subprocess, "run", return_value=SimpleNamespace(returncode=1)), \
                patch.object(updater, "available_releases", return_value=[release]), \
                patch.object(updater, "download_package", return_value=True) as verify, \
                patch.object(updater, "find_rollback") as rollback, \
                patch.object(updater, "dashboard_ready"), \
                patch.object(updater, "apply") as apply:
                updater.main()
                with self.assertRaisesRegex(RuntimeError, "no longer the latest stable version"):
                    updater.main()
                schedule.assert_not_called()
                verify.assert_called_once()
                rollback.assert_called_once()
                apply.assert_called_once()

    def test_rejects_unattested_package_before_install(self):
        with tempfile.TemporaryDirectory() as temp:
            candidate = Path(temp) / "candidate.deb"

            def run(*args, **kwargs):
                if args[0] == "curl":
                    candidate.write_bytes(b"candidate")
                elif args[:3] == (f"/usr/lib/whatssip/{updater.VERIFIER_ARCH}/gh", "attestation", "verify"):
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
