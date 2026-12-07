#!/usr/bin/python3
"""Update the Debian package using only attested WhatsSIP releases."""

import fcntl
import http.client
import json
import os
import re
import shutil
import stat
import subprocess
import tempfile
import time
import urllib.request
from pathlib import Path

REPO = "JohnWallerUK/WhatsSIP"
WORKFLOW = f"{REPO}/.github/workflows/unix-installers.yml"
API = f"https://api.github.com/repos/{REPO}"
ROOT = Path("/var/lib/whatssip-updater")
TRANSACTION = ROOT / "pending"
SERVICE = "whatssip.service"
RUNTIME = Path("/run/whatssip/connection.json")
MANAGED_PATHS = (Path("/var/lib/whatssip"), Path("/etc/whatssip"))
MAX_PACKAGE = 100 * 1024 * 1024
TAG = re.compile(r"^v[0-9]+\.[0-9]+\.[0-9]+(?:-[0-9]+)?$")


def run(*args, timeout=120, capture=False):
    return subprocess.run(args, check=True, text=True, capture_output=capture, timeout=timeout).stdout


def available_releases():
    request = urllib.request.Request(
        f"{API}/releases?per_page=20", headers={"Accept": "application/vnd.github+json"}
    )
    with urllib.request.urlopen(request, timeout=15) as response:
        return json.loads(response.read(2 * 1024 * 1024))


def package_field(package, field):
    return run("dpkg-deb", "--field", str(package), field, capture=True).strip()


def download_package(release, filename, destination, architecture):
    tag = release["tag_name"]
    if release.get("draft") or release.get("prerelease") or not TAG.fullmatch(tag):
        return False
    assets = [item for item in release["assets"] if item["name"] == filename]
    if len(assets) != 1 or not 0 < assets[0]["size"] <= MAX_PACKAGE:
        return False
    url = f"https://github.com/{REPO}/releases/download/{tag}/{filename}"
    # Curl follows only HTTPS redirects and aborts if the size bound is exceeded.
    run("curl", "--disable", "--fail", "--silent", "--show-error", "--location",
        "--proto", "=https", "--proto-redir", "=https", "--max-time", "90",
        "--max-filesize", str(MAX_PACKAGE), "--output", str(destination), "--", url)
    run("gh", "attestation", "verify", str(destination), "--repo", REPO,
        "--signer-workflow", WORKFLOW, "--source-ref", "refs/heads/main",
        "--deny-self-hosted-runners")
    if package_field(destination, "Package") != "whatssip" or package_field(destination, "Architecture") != architecture:
        raise RuntimeError("Verified download is not a WhatsSIP package for this architecture.")
    return True


def dashboard_ready():
    for _ in range(30):
        try:
            fd = os.open(RUNTIME, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
            with os.fdopen(fd, "rb") as runtime:
                info = os.fstat(runtime.fileno())
                if not stat.S_ISREG(info.st_mode) or info.st_size > 16384:
                    raise ValueError("Unexpected dashboard runtime file.")
                status = json.loads(runtime.read(16384))
            port = status["webPort"]
            pid = run("systemctl", "show", "-p", "MainPID", "--value", SERVICE, capture=True).strip()
            if type(port) is not int or not 1024 <= port <= 65535 or not pid.isdecimal() or int(pid) != status["pid"] or pid == "0":
                raise ValueError("Dashboard runtime is not current.")
            conn = http.client.HTTPConnection("127.0.0.1", port, timeout=2)
            try:
                conn.request("GET", "/login")
                if conn.getresponse().status == 200:
                    return
            finally:
                conn.close()
        except (OSError, ValueError, KeyError, subprocess.SubprocessError, http.client.HTTPException):
            pass
        time.sleep(1)
    raise RuntimeError("The updated local dashboard did not become ready.")


def install_package(package):
    run("dpkg", "--force-confold", "--install", str(package), timeout=300)


def rollback():
    run("systemctl", "stop", SERVICE)
    install_package(TRANSACTION / "previous.deb")
    run("systemctl", "stop", SERVICE)
    for path in MANAGED_PATHS:
        saved = TRANSACTION / path.parent.name / path.name
        if path.is_symlink():
            raise RuntimeError(f"Refusing to restore through symlink {path}.")
        if path.exists():
            shutil.rmtree(path)
        run("cp", "-a", "--", str(saved), str(path))
    run("systemctl", "start", SERVICE)
    dashboard_ready()
    shutil.rmtree(TRANSACTION)


def apply(candidate, previous):
    for path in MANAGED_PATHS:
        if path.is_symlink() or not path.is_dir():
            raise RuntimeError(f"Invalid WhatsSIP backup directory {path}.")
    run("systemctl", "stop", SERVICE)
    try:
        with tempfile.TemporaryDirectory(prefix="backup-", dir=ROOT) as stage_name:
            stage = Path(stage_name)
            for path in MANAGED_PATHS:
                (stage / path.parent.name).mkdir(exist_ok=True)
                run("cp", "-a", "--", str(path), str(stage / path.parent.name))
            shutil.copyfile(previous, stage / "previous.deb")
            os.rename(stage, TRANSACTION)
    except BaseException:
        run("systemctl", "start", SERVICE)
        raise
    try:
        install_package(candidate)
        run("systemctl", "start", SERVICE)
        dashboard_ready()
    except BaseException:
        rollback()
        raise
    shutil.rmtree(TRANSACTION)


def find_rollback(releases, filename, destination, architecture, current):
    for release in releases:
        tag = release["tag_name"]
        if tag.removeprefix("v").split("-", 1)[0] != current.split("-", 1)[0]:
            continue
        if download_package(release, filename, destination, architecture):
            if package_field(destination, "Version") == current:
                return
    raise RuntimeError("No attested package for the installed version is available for rollback.")


def main():
    if os.geteuid() != 0:
        raise RuntimeError("The Debian update service requires administrator privileges.")
    if not ROOT.is_dir() or ROOT.is_symlink():
        raise RuntimeError("The protected updater directory is unavailable.")
    info = ROOT.stat()
    if info.st_uid != 0 or stat.S_IMODE(info.st_mode) != 0o700:
        raise RuntimeError("The updater directory must be private and owned by root.")
    with (ROOT / "update.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        if TRANSACTION.exists():
            rollback()
        architecture = run("dpkg", "--print-architecture", capture=True).strip()
        filename = {"amd64": "WhatsSIP.deb", "arm64": "WhatsSIP-arm64.deb"}.get(architecture)
        if filename is None:
            raise RuntimeError("This Debian architecture has no automatic update package.")
        current = run("dpkg-query", "-W", "-f=${Version}", "whatssip", capture=True).strip()
        releases = available_releases()
        with tempfile.TemporaryDirectory(prefix="download-", dir=ROOT) as temp:
            candidate = Path(temp) / "candidate.deb"
            for release in releases:
                if not release.get("draft") and not release.get("prerelease") and TAG.fullmatch(release["tag_name"]):
                    break
            else:
                raise RuntimeError("No stable WhatsSIP release is available.")
            published = release["tag_name"].removeprefix("v")
            if subprocess.run(("dpkg", "--compare-versions", published, "le", current), check=False).returncode == 0:
                return
            if not download_package(release, filename, candidate, architecture):
                raise RuntimeError("The latest release has no eligible package.")
            version = package_field(candidate, "Version")
            if subprocess.run(("dpkg", "--compare-versions", version, "gt", current), check=False).returncode != 0:
                return
            previous = Path(temp) / "previous.deb"
            find_rollback(releases, filename, previous, architecture, current)
            dashboard_ready()
            apply(candidate, previous)


if __name__ == "__main__":
    try:
        main()
    except (OSError, RuntimeError, ValueError, KeyError, subprocess.SubprocessError) as error:
        raise SystemExit(f"WhatsSIP automatic update stopped: {error}") from None
