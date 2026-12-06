#!/usr/bin/python3
import ipaddress
import json
from pathlib import Path
import re
import sys

try:
    code = Path("/var/lib/whatssip/secrets/admin-setup-code").read_text().strip()
except FileNotFoundError:
    sys.exit("Dashboard password setup is already complete.")
except OSError:
    sys.exit("Run this command with sudo to open the Dashboard setup link.")

if not re.fullmatch(r"[0-9a-f]{64}", code):
    sys.exit("The Dashboard setup link is unavailable.")

try:
    runtime = json.loads(Path("/run/whatssip/connection.json").read_text())
    port = runtime["webPort"]
    if type(port) is not int or not 1024 <= port <= 65535:
        raise ValueError
    address = runtime.get("adminLan")
    if address:
        address = ipaddress.IPv4Address(address)
        if not address.is_private:
            raise ValueError
except (OSError, ValueError, KeyError):
    sys.exit("The Dashboard service is not ready. Run sudo systemctl status whatssip.")

origin = f"https://{address}:{port}" if address else f"http://127.0.0.1:{port}"
print(f"{origin}/login#setup={code}")
