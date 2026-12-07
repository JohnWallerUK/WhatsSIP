#!/bin/sh
set -eu

setup_copy=
setup_identity=
download_dir=

cleanup() {
  if [ -n "$download_dir" ]; then
    rm -f -- "$download_dir/WhatsSIP.deb" || :
    rmdir -- "$download_dir" || :
  fi
  if [ -n "$setup_copy" ] && [ ! -L "$setup_copy" ] &&
    [ "$(stat -c '%d:%i:%y:%z:%s' -- "$setup_copy" 2>/dev/null || :)" = "$setup_identity" ]; then
    rm -f -- "$setup_copy" || :
  fi
}

# The no-argument quick setup uses a disposable install.sh download.
# Keep repository copies and copies used for explicit maintenance commands.
if [ "$#" -eq 0 ] && [ "${0##*/}" = install.sh ] && [ -f "$0" ] && [ ! -L "$0" ]; then
  setup_directory=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
  if [ ! -e "$setup_directory/.git" ] && [ ! -f "$setup_directory/go.mod" ]; then
    setup_identity=$(stat -c '%d:%i:%y:%z:%s' -- "$setup_directory/install.sh" 2>/dev/null || :)
    if [ -n "$setup_identity" ]; then
      setup_copy=$setup_directory/install.sh
      printf '%s\n' 'This downloaded setup script will be removed when it exits.'
    fi
  fi
fi
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

usage() {
  printf 'Usage: %s install [PACKAGE.deb] | uninstall [--backup FILE | --purge] | backup FILE | restore FILE [SIP_IP|--local-only] [--available-ports]\n' "$0" >&2
  exit 2
}

install_notice() {
  printf '%s\n' \
    'WhatsSIP is experimental and uses an unofficial WhatsApp linked-device integration. It is independent of WhatsApp and Meta.' \
    'WhatsApp can change or block unofficial integrations and may restrict linked accounts. Review the applicable WhatsApp terms at https://www.whatsapp.com/legal/terms-of-service.' \
    'Only link an account you own or are authorised to use.' \
    'WhatsSIP forwards call audio and caller ID to the configured SIP device. Use a trusted network and follow applicable privacy and consent requirements.' >&2
}

run_as_root() {
  if [ "$(id -u)" -eq 0 ]; then
    "$@"
  else
    sudo "$@"
  fi
}

check_ufw() {
  installed=$(dpkg-query -W -f='${db:Status-Status}' ufw 2>/dev/null || true)
  if [ "$installed" != installed ]; then
    printf '\nUFW is not installed. Install it now? [y/N] '
    IFS= read -r choice || return 0
    case "$choice" in
      y|Y|yes|YES)
        if ! run_as_root apt-get install -y -- ufw; then
          printf 'UFW installation failed. Continuing with WhatsSIP setup.\n' >&2
          return 0
        fi
        ;;
      *) return 0 ;;
    esac
  fi

  status=$(run_as_root env LC_ALL=C ufw status 2>/dev/null || true)
  case "$status" in
    'Status: active'*) printf 'UFW is active. WhatsSIP will manage its own firewall rules.\n' ;;
    'Status: inactive'*) printf 'UFW is installed and inactive. WhatsSIP manages its rules when UFW is active.\n' ;;
    *) printf 'UFW is installed. Its status could not be checked.\n' ;;
  esac
}

offer_fail2ban() {
  filter=/etc/fail2ban/filter.d/whatssip-dashboard.conf
  jail=/etc/fail2ban/jail.d/whatssip-dashboard.local
  if ! run_as_root test -f "$filter"; then
    printf 'This WhatsSIP package does not support the Dashboard Fail2Ban jail.\n'
    return 0
  fi
  if run_as_root test -e "$jail" || run_as_root test -L "$jail"; then
    if run_as_root fail2ban-client status whatssip-dashboard >/dev/null 2>&1; then
      printf 'WhatsSIP Dashboard Fail2Ban protection is active.\n'
    else
      printf 'A WhatsSIP Fail2Ban jail is already configured. Check it with: sudo fail2ban-client status whatssip-dashboard\n'
    fi
    return 0
  fi

  printf '\nFail2Ban blocks new TCP connections from an IP for 15 minutes after five failed Dashboard logins.\n'
  printf 'Enable this protection for direct Dashboard connections? [y/N] '
  IFS= read -r choice || return 0
  case "$choice" in y|Y|yes|YES) ;; *) return 0 ;; esac

  if ! run_as_root apt-get install -y -- fail2ban python3-systemd nftables; then
    printf 'Fail2Ban dependencies could not be installed. WhatsSIP is still installed.\n' >&2
    return 0
  fi
  if ! run_as_root sh -c 'umask 022; set -C; cat > "$1"' sh "$jail" <<'JAIL'
# Managed by WhatsSIP Setup
[whatssip-dashboard]
enabled = true
backend = systemd
usedns = no
maxretry = 5
findtime = 10m
bantime = 15m
action = nftables[type=allports, protocol=tcp]
JAIL
  then
    printf 'Could not write the WhatsSIP Fail2Ban jail.\n' >&2
    return 0
  fi
  if run_as_root fail2ban-client -t &&
    run_as_root systemctl start fail2ban.service &&
    run_as_root fail2ban-client reload &&
    run_as_root fail2ban-client status whatssip-dashboard >/dev/null 2>&1; then
    printf 'Fail2Ban is active for WhatsSIP Dashboard logins.\n'
  else
    run_as_root fail2ban-client stop whatssip-dashboard >/dev/null 2>&1 || true
    run_as_root rm -f -- "$jail"
    printf 'Could not activate the WhatsSIP Fail2Ban jail. Its configuration was removed.\n' >&2
  fi
}

backup_file() {
  default_file="whatssip-$(date +%Y%m%d-%H%M%S).wsbackup"
  printf 'Backup file [%s]: ' "$default_file" >&2
  IFS= read -r file || return 1
  printf '%s\n' "${file:-$default_file}"
}

configure_automatic_updates() {
  marker=/etc/whatssip/automatic-updates
  if [ ! -x /usr/lib/whatssip/auto-update.py ] || [ ! -d /run/systemd/system ]; then
    printf 'Install a WhatsSIP Debian package that includes the automatic updater first.\n' >&2
    return 0
  fi
  if [ -f "$marker" ]; then
    printf 'Automatic installation is enabled. Turn it off? [y/N] '
    IFS= read -r answer || return 0
    case "$answer" in
      y|Y|yes|YES)
        if run_as_root systemctl disable --now whatssip-update.timer &&
          run_as_root rm -f -- "$marker"; then
          printf 'Automatic installation is disabled. An update already running will finish.\n'
        else
          printf 'Could not fully disable automatic installation.\n' >&2
        fi
        ;;
    esac
    return 0
  fi
  if ! command -v gh >/dev/null || ! gh attestation verify --help >/dev/null 2>&1; then
    printf 'Automatic installation needs a GitHub CLI version with attestation verification.\n' >&2
    return 0
  fi
  printf '%s\n' 'Automatic installation checks daily. If a verified update is available, WhatsSIP may restart.'
  printf 'Enable automatic installation? [y/N] '
  IFS= read -r answer || return 0
  case "$answer" in
    y|Y|yes|YES)
      if ! run_as_root install -m 0600 /dev/null "$marker"; then
        printf 'Could not save the automatic update setting.\n' >&2
        return 0
      fi
      if run_as_root systemctl enable --now whatssip-update.timer; then
        printf 'Automatic installation is enabled.\n'
      else
        run_as_root rm -f -- "$marker" || :
        printf 'Could not start the automatic update timer.\n' >&2
      fi
      ;;
  esac
}

while [ "$#" -eq 0 ]; do
  printf '\nWhatsSIP Setup\n\n'
  printf '  1) Install or upgrade\n  2) Back up\n  3) Restore a backup\n  4) Uninstall\n  5) Automatic updates\n  0) Exit\n\n'
  printf 'Choose an option: '
  IFS= read -r choice || exit 0
  case "$choice" in
    1) set -- install ;;
    2)
      file=$(backup_file) || exit 0
      set -- backup "$file"
      ;;
    3)
      printf 'Backup file to restore: '
      IFS= read -r file || exit 0
      if [ -n "$file" ]; then
        printf 'SIP phone or PBX IP if missing from the backup (Enter to use the backup, or type local): '
        IFS= read -r sip_device || exit 0
        set -- restore "$file"
        case "$sip_device" in
          local|LOCAL) set -- "$@" --local-only ;;
          '') ;;
          *) set -- "$@" "$sip_device" ;;
        esac
        printf 'Use a free port if a port from the backup is busy? [y/N] '
        IFS= read -r free_ports || exit 0
        case "$free_ports" in y|Y|yes|YES) set -- "$@" --available-ports ;; esac
      fi
      ;;
    4)
      printf '\nUninstall WhatsSIP\n\n'
      printf '  1) Keep settings and data\n  2) Back up, then uninstall\n  3) Delete settings and data\n  0) Back\n\n'
      printf 'Choose an option: '
      IFS= read -r choice || exit 0
      case "$choice" in
        1) set -- uninstall ;;
        2)
          file=$(backup_file) || exit 0
          set -- uninstall --backup "$file"
          ;;
        3) set -- uninstall --purge ;;
        0|'') ;;
        *) printf 'Choose 0, 1, 2, or 3.\n' ;;
      esac
      ;;
    5) configure_automatic_updates ;;
    0|'') exit 0 ;;
    *) printf 'Choose an option from 0 to 5.\n' ;;
  esac
done

case "${1:-}" in
  install)
    [ "$#" -le 2 ] || usage
    if ! architecture=$(dpkg --print-architecture 2>/dev/null); then
      printf 'This installer requires a Debian-based Linux system.\n' >&2
      exit 1
    fi
    case "$architecture" in
      amd64) asset=WhatsSIP.deb ;;
      arm64) asset=WhatsSIP-arm64.deb ;;
      *)
        printf 'WhatsSIP supports amd64 and arm64 Debian-based Linux. This system reports %s.\n' "$architecture" >&2
        if [ "$architecture" = armhf ]; then
          printf 'On a compatible Raspberry Pi, use 64-bit Raspberry Pi OS.\n' >&2
        fi
        exit 1
        ;;
    esac
    if [ "$#" -eq 2 ]; then
      package=$2
      if [ ! -f "$package" ]; then
        printf 'Package not found: %s\n' "$package" >&2
        exit 1
      fi
    else
      command -v curl >/dev/null || { printf 'Install curl or provide a local Debian package.\n' >&2; exit 1; }
      download_dir=$(mktemp -d)
      package="$download_dir/WhatsSIP.deb"
      release=https://github.com/JohnWallerUK/WhatsSIP/releases/latest/download
      curl --proto '=https' -fsSL --retry 3 -o "$package" "$release/$asset"
      checksum=$(curl --proto '=https' -fsSL --retry 3 "$release/$asset.sha256")
      printf '%s\n' "$checksum" | grep -Eq '^[0-9a-f]{64}$' || { printf 'Invalid package checksum.\n' >&2; exit 1; }
      printf '%s  %s\n' "$checksum" "$package" | sha256sum -c -
      chmod 0755 "$download_dir"
      chmod 0644 "$package"
    fi
    package=$(realpath -- "$package")
    case "$(dpkg-deb -f "$package" Package)" in
      whatssip|whatssip-personal) ;;
      *)
        printf 'Expected a WhatsSIP Debian package.\n' >&2
        exit 1
        ;;
    esac
    package_id=$(dpkg-deb -f "$package" Package)
    package_architecture=$(dpkg-deb -f "$package" Architecture)
    if [ "$package_architecture" != "$architecture" ]; then
      printf 'This package is for %s. Download the WhatsSIP package for %s.\n' "$package_architecture" "$architecture" >&2
      exit 1
    fi
    package_version=$(dpkg-deb -f "$package" Version)
    installed_version=$(dpkg-query -W -f='${db:Status-Status} ${Version}' "$package_id" 2>/dev/null || true)
    install_notice
    if [ -t 0 ]; then check_ufw; fi
    run_as_root apt-get install -y -- "$package"
    if [ "$installed_version" = "installed $package_version" ]; then
      printf 'WhatsSIP %s is already installed.\n' "$package_version"
    else
      printf 'WhatsSIP %s is installed.\n' "$package_version"
    fi
    if [ -t 0 ]; then offer_fail2ban; fi
    printf '\n'
    dashboard=$(run_as_root python3 -c 'import json; p=json.load(open("/run/whatssip/connection.json")); ip=p.get("adminLan"); print("https://%s:%d/" % (ip, p["webPort"]) if ip else "http://127.0.0.1:%d/" % p["webPort"])' 2>/dev/null || true)
    case "$dashboard" in
      https://*)
        printf 'Open the WhatsSIP Dashboard in a browser on any device on the same local network.\n'
        printf '  %s\n' "$dashboard"
        printf 'Use this address from another device if your Linux server is headless.\n'
        ;;
      http://*)
        printf 'Open the WhatsSIP Dashboard in a browser on this Linux PC.\n'
        printf '  %s\n' "$dashboard"
        ;;
      *)
        printf 'Could not read the Dashboard address. Check the service with: sudo systemctl status whatssip\n'
        ;;
    esac
    if [ -n "${SSH_CONNECTION:-}" ]; then
      client=${SSH_CONNECTION%% *}
      if run_as_root whatssip-allow-setup "$client" 2>/dev/null; then
        printf 'For a fresh install, open the Dashboard from this computer within 15 minutes to create your admin password.\n'
      fi
    else
      printf 'On a fresh install, create the admin password in the Dashboard on this Linux PC.\n'
    fi
    if run_as_root test -s /var/lib/whatssip/secrets/admin-password; then
      printf 'For a new installation, read the initial admin password on the server with:\n'
      printf '  sudo cat /var/lib/whatssip/secrets/admin-password\n'
    fi
    ;;
  uninstall)
    operation=remove
    case "${2:-}" in
      '') [ "$#" -eq 1 ] || usage ;;
      --backup)
        [ "$#" -eq 3 ] || usage
        sh "$0" backup "$3"
        ;;
      --purge)
        [ "$#" -eq 2 ] || usage
        printf 'Permanently delete WhatsSIP settings and linked-account data? Type yes to continue: '
        read -r confirmation
        if [ "$confirmation" != yes ]; then
          printf 'Uninstall cancelled.\n'
          exit 1
        fi
        if [ -L /var/lib/whatssip ]; then
          printf 'Refusing to purge a symbolic link at /var/lib/whatssip.\n' >&2
          exit 1
        fi
        operation=purge
        ;;
      *) usage ;;
    esac
    for package in whatssip whatssip-personal; do
      status=$(dpkg-query -W -f='${db:Status-Status}' "$package" 2>/dev/null || true)
      case "$status:$operation" in
        installed:*|unpacked:*|half-installed:*|half-configured:*|config-files:purge)
          run_as_root apt-get "$operation" -y -- "$package"
          ;;
      esac
    done
    if [ "$operation" = purge ]; then
      run_as_root rm -rf --one-file-system -- /var/lib/whatssip
      printf 'WhatsSIP and its local data were removed.\n'
    else
      printf 'WhatsSIP was removed. Data is kept in /var/lib/whatssip.\n'
    fi
    ;;
  backup|restore)
    if [ "$1" = backup ]; then
      [ "$#" -eq 2 ] || usage
    else
      [ "$#" -ge 2 ] && [ "$#" -le 4 ] || usage
    fi
    command -v python3 >/dev/null || { printf 'Install Python 3 to use backup and restore.\n' >&2; exit 1; }
    if [ -z "${WHATSSIP_DASHBOARD_PORT:-}" ]; then
      dashboard_port=$(run_as_root python3 -c 'import json; print(json.load(open("/run/whatssip/connection.json"))["webPort"])' 2>/dev/null || true)
      if [ -n "$dashboard_port" ]; then
        export WHATSSIP_DASHBOARD_PORT="$dashboard_port"
      fi
    fi
    python3 -c "$(cat <<'PYTHON'
import getpass
import http.cookiejar
import os
from html.parser import HTMLParser
from pathlib import Path
import sys
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode
from urllib.request import HTTPCookieProcessor, HTTPRedirectHandler, ProxyHandler, Request, build_opener
from uuid import uuid4


class FormToken(HTMLParser):
    value = None
    next_address = None

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == "a" and attrs.get("class") == "button":
            self.next_address = attrs.get("href")
        if tag == "input" and attrs.get("name") == "token":
            self.value = attrs.get("value")


class LocalRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        if not newurl.startswith(base + "/"):
            raise ValueError("The Dashboard redirected away from its local address.")
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def request(path, fields=None, content_type="application/x-www-form-urlencoded"):
    body = urlencode(fields).encode() if isinstance(fields, dict) else fields
    return client.open(Request(base + path, data=body, headers={"Content-Type": content_type}), timeout=120)


def multipart(fields, data):
    boundary = uuid4().hex
    parts = [
        f'--{boundary}\r\nContent-Disposition: form-data; name="{name}"\r\n\r\n{value}\r\n'.encode()
        for name, value in fields.items()
    ]
    parts.extend((
        f'--{boundary}\r\nContent-Disposition: form-data; name="backup"; filename="restore.wsbackup"\r\n'
        'Content-Type: application/octet-stream\r\n\r\n'.encode(),
        data, f'\r\n--{boundary}--\r\n'.encode(),
    ))
    return b"".join(parts), f"multipart/form-data; boundary={boundary}"


action, filename, *sip_options = sys.argv[1:]
path = Path(filename)
limit = 64 << 20
try:
    port = int(os.environ.get("WHATSSIP_DASHBOARD_PORT", "8443"))
    if not 1 <= port <= 65535:
        raise ValueError("Invalid local Dashboard port.")
    base = f"http://127.0.0.1:{port}"
    cookies = http.cookiejar.CookieJar()
    client = build_opener(ProxyHandler({}), HTTPCookieProcessor(cookies), LocalRedirect())
    if action == "backup" and (path.exists() or path.is_symlink()):
        raise ValueError("The backup destination already exists.")
    if action == "restore":
        with path.open("rb") as source:
            data = source.read(limit + 1)
        if not 0 < len(data) <= limit:
            raise ValueError("The backup file is empty or exceeds 64 MiB.")
        if input("Replace the current WhatsSIP data? Type yes to continue: ") != "yes":
            raise ValueError("Restore cancelled.")

    with request("/login") as response:
        page = response.read().decode()
    parser = FormToken()
    parser.feed(page)
    if not parser.value:
        raise ValueError("Could not find the Dashboard sign-in token.")
    password = getpass.getpass("Dashboard admin password: ")
    code = getpass.getpass("Authenticator or recovery code (Enter if disabled): ") if 'name="code"' in page else ""
    with request("/login", {"token": parser.value, "password": password, "code": code}) as response:
        if response.geturl() != base + "/":
            raise ValueError("Dashboard sign-in did not complete.")
    try:
        passphrase = getpass.getpass("Backup passphrase: ")
        fields = {"token": parser.value, "password": password, "passphrase": passphrase}
        if action == "backup":
            fields["confirm-passphrase"] = getpass.getpass("Confirm backup passphrase: ")
            with request("/backup", fields) as response:
                if response.headers.get_content_type() != "application/octet-stream":
                    raise ValueError("The Dashboard did not return a backup file.")
                data = response.read(limit + 1)
            if not 0 < len(data) <= limit:
                raise ValueError("The Dashboard returned an invalid backup size.")
            fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
            try:
                with os.fdopen(fd, "wb") as destination:
                    destination.write(data)
            except OSError:
                path.unlink()
                raise
            print(f"Encrypted backup written to {path}")
        else:
            fields["replace"] = "yes"
            for option in sip_options:
                if option == "--available-ports":
                    fields["restore-free-ports"] = "yes"
                elif option == "--local-only":
                    fields["restore-local-only"] = "yes"
                else:
                    fields["restore-sip-device"] = option
            body, content_type = multipart(fields, data)
            with request("/restore", body, content_type) as response:
                if response.status != 202:
                    raise ValueError("The Dashboard did not accept the restore.")
                result = FormToken()
                result.feed(response.read().decode())
            print("Restore accepted. WhatsSIP will restart to apply it.")
            if result.next_address:
                print(f"Dashboard after restart: {result.next_address}")
    finally:
        try:
            request("/logout", {"token": parser.value}).close()
        except (URLError, OSError):
            pass
except HTTPError as error:
    text = error.read().decode(errors="replace")
    from html import unescape
    import re
    message = re.search(r'<[^>]+class="[^"]*(?:alert|message|error)[^"]*"[^>]*>([^<]+)', text)
    if message:
        reason = unescape(message.group(1)).strip()
        if "No LAN SIP device is configured" in reason:
            reason = "The backup has no LAN SIP device address. Choose Restore again and enter your phone or PBX IP, or type local to keep SIP on this computer."
        sys.exit(reason)
    sys.exit(f"Dashboard request failed (HTTP {error.code}).")
except (ValueError, OSError, URLError, EOFError) as error:
    sys.exit(str(error))
PYTHON
)" "$@"
    ;;
  *) usage ;;
esac
