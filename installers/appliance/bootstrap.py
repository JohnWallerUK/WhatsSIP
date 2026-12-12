"""Pi image helper. Called only by the guarded first-boot unit."""
import hashlib
import json
import os
from pathlib import Path
import runpy
import shutil
import stat
import subprocess
import sys
import tempfile


def main():
    marker = Path("/etc/whatssip-appliance")
    if (os.getuid() or marker.is_symlink() or not marker.is_file()
            or marker.stat().st_uid or stat.S_IMODE(marker.stat().st_mode) != 0o644
            or marker.read_bytes() != b"whatssip-appliance-v1\n"
            or not Path("/etc/rpi-issue").is_file()):
        raise SystemExit("Invalid Pi appliance marker")
    root = Path(__file__).resolve().parent
    update = runpy.run_path(str(root / "updater.py"))
    if sys.argv[1:] == ["--health"]:
        update["dashboard_ready"]()
        return
    status = subprocess.run(["dpkg-query", "-W", "-f=${db:Status-Status}", "whatssip"],
                            capture_output=True, text=True)
    if status.stdout in ("installed", "unpacked", "half-configured"):
        return
    if status.stdout not in ("", "not-installed"):
        raise SystemExit("Unexpected package state. Refusing to overwrite existing data.")
    with tempfile.TemporaryDirectory() as directory:
        deb = Path(directory) / "WhatsSIP.deb"
        local = Path("/boot/firmware/WhatsSIP-test.deb")
        if local.exists():
            if local.is_symlink() or not local.is_file() or not 0 < local.stat().st_size <= update["MAX_PACKAGE"]:
                raise SystemExit("Invalid test file")
            shutil.copyfile(local, deb)
            if hashlib.sha256(deb.read_bytes()).hexdigest() != (root / "test-digest").read_text().strip():
                raise SystemExit("Test package does not match the image build")
        else:
            release = json.loads(update["download"](update["API"] + "/releases/latest", update["MAX_METADATA"]))
            if not update["download_package"](release, deb, verifier=str(root / "gh")):
                raise SystemExit("Latest release unavailable or ineligible")
        field = update["package_field"]
        if field(deb, "Package") != "whatssip" or field(deb, "Architecture") != "all":
            raise SystemExit("Wrong package or architecture")
        update["check_dependencies"](deb)
        update["install_package"](deb)


if __name__ == "__main__":
    main()
