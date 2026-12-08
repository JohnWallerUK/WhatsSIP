#!/usr/bin/python3
import ipaddress
import json
import os
import re
import stat
import subprocess
import sys
import time

UFW = "/usr/sbin/ufw"
RUNTIME = "/run/whatssip/connection.json"
TAG = "WhatsSIP"
MANAGED_TAGS = {TAG, "WhatsSIP managed"}
PRIVATE_NETWORKS = tuple(map(ipaddress.IPv4Network, ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")))


def ufw(*args):
    return subprocess.run(
        [UFW, *args], env={"PATH": "/usr/sbin:/usr/bin:/sbin:/bin", "LC_ALL": "C"},
        stdout=subprocess.PIPE, text=True, check=True, timeout=15,
    ).stdout


def status_rules(status):
    pattern = r"^\[\s*(\d+)\]\s+(\S+)\s+(\S+)/(tcp|udp)\s+ALLOW IN\s+(\S+)(?:\s+# (.*))?\s*$"
    return [(number, (source, destination, port, protocol), comment.strip())
            for number, destination, port, protocol, source, comment
            in re.findall(pattern, status, re.MULTILINE)]


def remove_rules(status):
    for number, _, comment in reversed(status_rules(status)):
        if comment in MANAGED_TAGS:
            ufw("--force", "delete", number)


def saved_rules():
    pattern = r"^ufw allow from (\S+) to (\S+) port (\S+) proto (tcp|udp)(?: comment '([^']*)')?$"
    return [
        ((source, destination, port, protocol), comment)
        for source, destination, port, protocol, comment
        in re.findall(pattern, ufw("show", "added"), re.MULTILINE)
    ]


def remove_saved_rules(saved):
    for (source, destination, port, protocol), comment in saved:
        if comment in MANAGED_TAGS:
            ufw("--force", "delete", "allow", "in", "proto", protocol, "from", source,
                "to", destination, "port", port)

def connection(pid=None):
    for _ in range(100):
        if pid is not None:
            try:
                os.kill(pid, 0)
            except ProcessLookupError:
                raise ValueError("WhatsSIP exited before the SIP listener was ready.") from None
        try:
            fd = os.open(RUNTIME, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
        except FileNotFoundError:
            time.sleep(0.2)
            continue
        with os.fdopen(fd, "rb") as stream:
            info = os.fstat(stream.fileno())
            if not stat.S_ISREG(info.st_mode) or not 0 < info.st_size <= 16384:
                raise ValueError("Invalid WhatsSIP connection status file.")
            return json.loads(stream.read(16385))
    raise ValueError("Timed out waiting for WhatsSIP connection status.")


def dashboard_rules(config):
    if not config.get("adminLanSubnet"):
        return
    web = ipaddress.IPv4Address(config["adminLan"])
    subnet = ipaddress.IPv4Network(config["adminLanSubnet"])
    if web not in subnet or not any(subnet.subnet_of(network) for network in PRIVATE_NETWORKS):
        return
    port = config["webPort"]
    if type(port) is not int or not 1024 <= port <= 65535 or 17000 <= port <= 17015:
        raise ValueError("Invalid Dashboard port.")
    yield ("allow", "in", "proto", "tcp", "from", str(subnet), "to", str(web),
           "port", str(port), "comment", TAG)


def rules(config):
    yield from dashboard_rules(config)
    address = ipaddress.IPv4Address(config["bind"])
    if address.is_loopback:
        return
    peers = list(dict.fromkeys(
        ipaddress.IPv4Address(item) for item in [config["peer"], *config.get("additionalPeers", [])]
    ))
    if len(peers) > 33 or not all(
        any(ip in network for network in PRIVATE_NETWORKS) for ip in [address, *peers]
    ):
        raise ValueError("WhatsSIP firewall requires private IPv4 addresses.")
    port = config["sipPort"]
    if type(port) is not int or not 1024 <= port <= 65535 or 17000 <= port <= 17015:
        raise ValueError("Invalid SIP port.")
    protocol = {"tls": "tcp", "udp": "udp"}[config["sipProtocol"]]
    for peer in peers:
        for transport, ports in ((protocol, str(port)), ("udp", "17000:17015")):
            yield ("allow", "in", "proto", transport, "from", str(peer), "to", str(address),
                   "port", ports, "comment", TAG)


def main():
    args = sys.argv[1:]
    config = None
    if args[:1] == ["--startup"]:
        if len(args) != 2 or not args[1].isdigit() or int(args[1]) < 2:
            raise ValueError("WhatsSIP exited before startup could be checked.")
        config = connection(int(args[1]))
    if not os.path.isfile(UFW):
        return
    with open("/run/whatssip-ufw.lock", "a") as lock:
        import fcntl
        fcntl.flock(lock, fcntl.LOCK_EX)
        status = ufw("status", "numbered")
        active = status.startswith("Status: active")
        if active:
            existing = {key for _, key, comment in status_rules(status) if comment not in MANAGED_TAGS}
        else:
            saved = saved_rules()
            existing = {key for key, comment in saved if comment not in MANAGED_TAGS}

        def remove_managed():
            if active:
                remove_rules(ufw("status", "numbered"))
            else:
                remove_saved_rules(saved_rules())

        if args == ["--remove"]:
            remove_managed()
            return
        config = config if config is not None else connection()
        desired = list(rules(config) if active else dashboard_rules(config))
        remove_managed()
        try:
            for rule in desired:
                key = (rule[5], rule[7], rule[9], rule[3])
                if key not in existing:
                    ufw(*rule)
        except (OSError, subprocess.SubprocessError):
            remove_managed()
            raise


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as error:
        sys.exit(f"WhatsSIP UFW setup failed: {error}")
