#!/usr/bin/python3
import ipaddress
import os
from pathlib import Path
import sys
import tempfile

if os.geteuid() != 0 or len(sys.argv) != 2:
    sys.exit("Usage: sudo whatssip-allow-setup CLIENT_IP")

try:
    address = ipaddress.IPv4Address(sys.argv[1])
except ipaddress.AddressValueError:
    sys.exit("Enter the private IPv4 address of the computer opening the Dashboard.")

if not address.is_private or address.is_loopback:
    sys.exit("Enter the private IPv4 address of the computer opening the Dashboard.")

fd, name = tempfile.mkstemp(prefix="whatssip-admin-", dir="/run")
try:
    with os.fdopen(fd, "w") as grant:
        grant.write(f"{address}\n")
        os.fchmod(grant.fileno(), 0o644)
    os.replace(name, "/run/whatssip-admin-setup")
finally:
    Path(name).unlink(missing_ok=True)
