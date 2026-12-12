"""Exercise PAM with the real server inside a disposable container only."""
import pathlib
import secrets
import subprocess
import sys
import pexpect

def run(*args):
    return subprocess.check_output(args, text=True)

def test():
    pi = pathlib.Path("/etc/rpi-issue").exists()
    if pi:
        password = "WhatsSIP-Setup!"
        assert run("getent", "shadow", "administrator").split(":")[2] == "0"
    else:
        password = sys.stdin.readline().strip()
        assert password and password != "WhatsSIP-Setup!"
        assert int(run("getent", "shadow", "administrator").split(":")[2]) > 0
    assert "sudo" in run("id", "-nG", "administrator").split()
    run("ssh-keygen", "-A")
    pathlib.Path("/run/sshd").mkdir(exist_ok=True)
    policy = run("/usr/sbin/sshd", "-T").splitlines()
    for setting in ["permitrootlogin no", "passwordauthentication yes", "usepam yes"]:
        assert setting in policy
    run("/usr/sbin/sshd", "-p", "2222", "-o", "ListenAddress=127.0.0.1")
    def connect(pw, command="id -un"):
        child = pexpect.spawn("ssh", ["-tt", "-p", "2222", "-oStrictHostKeyChecking=accept-new",
            "-oNumberOfPasswordPrompts=1", "-oPreferredAuthentications=password",
            "administrator@127.0.0.1", command], encoding="utf-8", timeout=20)
        child.expect("password:")
        child.sendline(pw)
        return child
    def check_sudo(pw):
        child = connect(pw, "sudo -k -S -p SUDO-PASSWORD: id -u")
        child.expect_exact("SUDO-PASSWORD:")
        child.sendline(pw)
        child.expect_exact("0\r\n")
        child.expect(pexpect.EOF)
        child.close()
        assert child.exitstatus == 0
        print("Authenticated sudo passed")
    if not pi:
        child = connect(password)
        child.expect_exact("administrator\r\n")
        child.expect(pexpect.EOF)
        child.close()
        assert child.exitstatus == 0
        check_sudo(password)
        print("Installer password accepted directly without expiry")
        return
    replacement = secrets.token_urlsafe(24)
    child = connect(password)
    child.expect("Current password:")
    child.sendline(password)
    child.expect("New password:")
    child.sendline(replacement)
    child.expect("Retype new password:")
    child.sendline(replacement)
    child.expect("password updated successfully")
    child.expect(pexpect.EOF)
    assert int(run("getent", "shadow", "administrator").split(":")[2]) > 0
    connect(password).expect("Permission denied")
    child = connect(replacement)
    child.expect_exact("administrator\r\n")
    child.expect(pexpect.EOF)
    child.close()
    assert child.exitstatus == 0
    check_sudo(replacement)
    print("SSH password change, old password rejection and new login passed")

try:
    test()
except Exception as error:
    # Never print the pexpect buffer, shadow data or submitted passwords.
    print(type(error).__name__, "at test line", sys.exc_info()[2].tb_next.tb_lineno)
    sys.exit(1)
