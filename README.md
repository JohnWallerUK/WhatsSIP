# WhatsSIP

<img src="installers/linux/uk.waller.WhatsSIP.png" alt="WhatsSIP logo" width="96" height="96">

WhatsSIP is an open-source, experimental bridge for incoming WhatsApp voice calls. It runs on your own computer and rings a compatible SIP phone, softphone, or PBX when an allowed caller calls your linked WhatsApp account. WhatsSIP waits for the SIP phone to answer before answering the WhatsApp call.

Use the web Dashboard to link your WhatsApp account, set up your SIP device, and choose which callers can ring through. The project uses an unofficial WhatsApp linked-device integration and is independent of WhatsApp and Meta.

## Support WhatsSIP

If WhatsSIP is useful to you, a donation helps fund development, installer maintenance, and testing on Debian Linux and Raspberry Pi.

[**Donate to support WhatsSIP**](https://monzo.me/johnwaller/40.00?h=rSeSxn&d=WhatsSIP&account_type=personal)

[**Vote on platform support**](https://strawpoll.com/r/sLB43De5) to help decide which installers to keep. No account is required to vote. Share feedback about a possible Umbrel app in [GitHub Discussions](https://github.com/JohnWallerUK/WhatsSIP/discussions/1).

## Downloads

Development and new installer releases focus on Debian Linux and 64-bit Raspberry Pi OS.

- [Debian amd64 installer (v0.1.13-1)](https://github.com/JohnWallerUK/WhatsSIP/releases/latest/download/WhatsSIP.deb) · [Headless install and upgrade instructions](#headless-debian-setup)
- [Debian arm64 installer for 64-bit Raspberry Pi OS (v0.1.12-3)](https://github.com/JohnWallerUK/WhatsSIP/releases/latest/download/WhatsSIP-arm64.deb)
- [Release notes and downloads](https://github.com/JohnWallerUK/WhatsSIP/releases/latest)

### Windows and macOS previews

Existing preview installers remain available. New Windows and macOS releases are paused.

- [Windows x64 maintenance preview (v0.1.12)](https://github.com/JohnWallerUK/WhatsSIP/releases/download/v0.1.12-3/WhatsSIP.exe?build=7a2eba81) · [Setup instructions](#windows-x64-setup)
- [macOS 15+ Apple Silicon maintenance installer (v0.1.12)](https://github.com/JohnWallerUK/WhatsSIP/releases/download/v0.1.12-3/WhatsSIP-0.1.12-macos-apple-silicon-maintenance.pkg)
- [macOS 15+ Intel maintenance installer (v0.1.12)](https://github.com/JohnWallerUK/WhatsSIP/releases/download/v0.1.12-3/WhatsSIP-0.1.12-macos-intel-maintenance.pkg)

## Headless Debian setup

Open a terminal on a Debian-based amd64 or arm64 machine, including a Raspberry Pi running 64-bit Raspberry Pi OS, and paste this command. Setup picks the package for your architecture. The menu lets you install or upgrade, back up, restore, or uninstall WhatsSIP.

```sh
curl -fsSLo install.sh https://whatssip.waller.uk/install.sh && sh ./install.sh
```

On Debian amd64 `0.1.13-1`, the **Automatic updates** menu lets you opt in to installing verified release packages. The dashboard can also check for updates. Automatic installation is off by default. The current arm64 package is still `0.1.12-3`.

Quick setup removes its downloaded `install.sh` when it exits. For the individual commands below, download the script again and pass the desired command directly to keep the copy. For a local arm64 install, use `WhatsSIP-arm64.deb` in the first command.

| Task | Command |
| --- | --- |
| Install a local package | `sh ./install.sh install ./WhatsSIP.deb` |
| Back up | `sh ./install.sh backup whatssip.wsbackup` |
| Restore | `sh ./install.sh restore whatssip.wsbackup` |
| Restore and allow a free port if a saved port is busy | `sh ./install.sh restore whatssip.wsbackup --available-ports` |
| Uninstall and keep your data | `sh ./install.sh uninstall` |
| Back up, then uninstall | `sh ./install.sh uninstall --backup whatssip.wsbackup` |
| Uninstall and delete local data after confirmation | `sh ./install.sh uninstall --purge` |

On supported Debian packages, interactive setup offers optional Fail2Ban protection for direct Dashboard connections. After five failed logins within ten minutes, it blocks new TCP connections from that IP to the host for 15 minutes. Leave it disabled if clients reach the Dashboard through a shared proxy. Check the jail with `sudo fail2ban-client status whatssip-dashboard`.

On a headless Linux server, copy the HTTPS Dashboard address printed by setup into a browser on another device on the same local network. On a fresh install, open the regular Dashboard address to create the admin password. If you installed over SSH, open the Dashboard from that same computer within 15 minutes. The localhost Dashboard is also available on the Linux PC. If the server uses the generated certificate, your browser may ask you to verify and trust it. Backup and restore use the local Dashboard and prompt for your credentials and backup passphrase.

Interactive setup offers to install UFW if it is missing. When UFW is active, WhatsSIP adds a Dashboard rule for LAN access. Save the SIP phone or PBX’s LAN IP to add the SIP signalling and RTP audio rules for that device. Uninstall removes WhatsSIP’s UFW rules and its Fail2Ban jail. UFW and Fail2Ban remain installed.

Full uninstall also purges WhatsSIP’s local settings, data, and dedicated system account. Saved backups, downloaded installers, and system logs remain on the machine.

For non-Debian Linux distributions, see the [Docker Compose setup](#manual-docker-compose-setup). Manage the firewall on the host.

## Windows x64 setup

Download and run the [maintenance preview installer](https://github.com/JohnWallerUK/WhatsSIP/releases/download/v0.1.12-3/WhatsSIP.exe?build=7a2eba81) for the localhost shortcut, network-change handling, and firewall helper fixes. Windows install and build provenance checks passed in [GitHub Actions](https://github.com/JohnWallerUK/WhatsSIP/actions/runs/47899312797).

The PowerShell setup script downloads and verifies the same maintenance build. Open 64-bit PowerShell as administrator and run:

```powershell
Invoke-WebRequest -UseBasicParsing -Uri 'https://whatssip.waller.uk/install.ps1' -OutFile '.\install.ps1'
if ($?) { powershell.exe -NoProfile -ExecutionPolicy Bypass -File '.\install.ps1' }
```

Choose **Open the Windows installer** to install or upgrade. On a fresh install, have the private IPv4 address of your SIP phone or PBX ready. The script verifies the installer checksum before opening Windows Setup.

| Task | Menu option |
| --- | --- |
| Check the Windows services | Service status |
| Restart WhatsSIP | Restart WhatsSIP |
| Create an encrypted backup or restore one | Open Dashboard for setup, backup or restore |
| Remove WhatsSIP and retain its settings | Uninstall and keep data |
| Remove WhatsSIP and permanently delete its settings and linked accounts | Uninstall and delete data |

## Platform status

| Platform | Personal prototype |
| --- | --- |
| Debian Linux (amd64 and arm64) | Native packages. CI covers installation, Dashboard startup, encrypted backup and restore, firewall setup, and uninstall. Raspberry Pi hardware testing is pending. |
| Windows (x64) | Preview. Unsigned v0.1.12 installer. Setup requires the SIP device IP on a fresh install and creates Windows Firewall rules. The service updates those rules when settings change. |
| macOS 15+ | Preview. Apple Silicon and Intel v0.1.12 service installers passed installation and Dashboard startup on GitHub runners. Firewall setup is manual. Live calls still need testing. |

## Before you pair an account

WhatsSIP is an experimental, independent project. It uses an unofficial WhatsApp linked-device integration and is unaffiliated with WhatsApp or Meta. WhatsApp can suspend or disable accounts for violations of its terms. Unofficial integrations can stop working if WhatsApp changes its service. Review the [applicable WhatsApp terms](https://www.whatsapp.com/legal/terms-of-service-uk/revisions/20250317/) before pairing and pair only an account you own or are authorised to link.

WhatsSIP forwards call audio and caller ID to the SIP device you configure. Use a trusted device and network, and follow applicable privacy and consent requirements. SIP and audio traffic are unencrypted in UDP lab mode.

## License

Copyright © 2026 Waller.UK. WhatsSIP is licensed under [GNU GPL version 3](LICENSE). Its dependencies retain their own licenses. The Personal build includes the GPL-3.0 dependency `go.mau.fi/libsignal`.

## Features

- Link WhatsApp accounts by QR code and forward incoming voice calls to a compatible SIP phone, softphone, or PBX.
- Choose who can ring through with an allow list, a block list, and Do Not Disturb schedules.
- Use shared SIP credentials or configure dedicated credentials for a linked account.
- Manage WhatsApp accounts and SIP registration from the dashboard. Protect dashboard sign-in with an admin password and optional authenticator MFA.
- Back up and restore settings, credentials, and linked sessions with a passphrase-encrypted backup.

## Manual Docker Compose setup

1. In your local checkout, create `private/state`, `private/config`, `private/secrets`, and `private/tls`. Give UID 10001 access to the files it mounts and write access to `private/state`. Keep secrets and private keys at mode 0600, directories at 0700, and the parent protected. Generate `private/secrets/session-key`, `sip-password`, and `admin-password` independently with `openssl rand -hex 32`. Keep the session key in separate custody from the encrypted backups.
2. Put the LAN server certificate and key in `private/tls/server.crt` and `server.key`. Include the chosen address or hostname in the SAN and establish trust on the browser and SIP device or PBX for SIP TLS. If the SIP leg needs a new outbound TLS connection, the SIP device or PBX certificate must also be verifiable by WhatsSIP. An optional `private/tls/fritz-ca.crt` supplies a dedicated trust anchor for that connection. Put only the public client-issuing CA certificate in `private/tls/admin-ca.crt`. Issue an admin certificate with the client-auth EKU and import its certificate and private key into the admin browser. Keep the client private key and CA signing key off the WhatsSIP host.
3. Populate `private/config/allowlist.json` with explicit callers, or start with `[]`. Example structure (fixture identities only):

   ```json
   [
     {"lid": "123456789012345", "username": "friend"},
     {"phone": "+442012345678"}
   ]
   ```

   A restart applies changes. For LID-only callers, obtain the stable account identifier independently. The current UI deliberately omits a caller discovery view.

4. Before binding a LAN address, configure the host firewall to admit TCP 8443 only from your admin device, TCP 5060 only from the SIP device or PBX, and UDP 17000–17015 only from the SIP device or PBX. In isolated `udp-lab` mode use UDP 5060 instead. Do not add a router port forward. Set `WHATSSIP_BIND` to the WhatsSIP host's reserved LAN IPv4, `WHATSSIP_FRITZ_IP` to the SIP device or PBX's LAN IPv4, and optionally `WHATSSIP_SIP_USER` to the numeric extension. If port 5060 is occupied, set `WHATSSIP_SIP_PORT` to a free port and use that same port in your firewall and SIP registrar settings.
5. Build with `docker compose build`. Run `./scan.sh whatssip:local` with govulncheck and Trivy installed. Start with `docker compose up -d` only after the firewall and TLS trust are configured. Set up the SIP device or PBX SIP provider account against the LAN bind address and configured user and password, and route it to one spare handset. Verify Digest SHA-256, certificate trust, reverse-direction INVITE delivery and SRTP on the installed PBX firmware. There is no automatic downgrade.
6. Visit HTTPS port 8443 with the admin client certificate. Select **Pair WhatsApp** and scan the QR code from **Linked devices** in the account you want to link.

## Dashboard access

By default, the dashboard serves HTTP at `http://<WhatsSIP-host-IP>:8443/`. With a usable server certificate, it also serves HTTPS on the same port at `https://<WhatsSIP-host-IP>:8443/`. Use the IP address of the machine running WhatsSIP and the configured dashboard port if you changed it.

For HTTPS, place `server.crt` and `server.key` in the private TLS directory. The certificate must cover the IP or hostname you use, and the browser must trust its issuer. HTTPS does not require a browser client certificate by default.

Administrators can set `WHATSSIP_ADMIN_MODE` in the Compose environment to pin `http`, `https`, `both`, or `https-mtls`. The last mode also requires an admin CA and browser client certificate. All modes use the same dashboard port and password/MFA settings. **Connection and ports** lets you change the web and SIP ports. WhatsSIP saves them and restarts. Update the SIP registrar port on your SIP device and any host firewall rules tied to the previous ports. Initially, `WHATSSIP_WEB_PORT` and `WHATSSIP_SIP_PORT` set the defaults. Keep the dashboard on a trusted LAN or limit access to your VPN. HTTP does not encrypt browser traffic. These settings do not change encrypted storage or SIP transport.

## Call forwarding

**Call forwarding** offers allow-list-only mode and **Allow all calls except blocked callers**. The block list takes priority in both modes and checks the caller’s visible phone number and WhatsApp LID when available. If only an LID is known, add that LID to block the caller. For group calls the rules apply to the caller who started the group call. Both modes forward supported incoming voice calls.

## Connect a SIP device

1. In the WhatsSIP dashboard, open **Set up a SIP device** for the registrar address, port, transport, and allowed device address.
2. Add a SIP account to your desk phone, softphone, or PBX. Enter the same configured SIP username for the username and authentication name, and use the matching SIP password. The shared credentials are managed under **Passwords**. Dedicated credentials are managed under the linked account’s **SIP settings**.
3. Select G.711 A-law (PCMA) or G.711 μ-law (PCMU) and match the configured SIP and media modes. The default is SIP TLS with SHA-256 Digest and SDES-SRTP. The explicitly enabled LAN test mode uses UDP and RTP/AVP. It uses MD5 Digest only when the administrator enables that compatibility option.
4. For a LAN device, enter its private IP in the dashboard's SIP setup and save the changes. Apply the host firewall rules for that peer if your installation manages them manually.
5. Confirm **Registered**, pair the receiving WhatsApp account, and make a voice call from an allowed caller. Check ringing and audio both ways.

## Dashboard backup and restore

Open **Backup and restore** in the dashboard. Use HTTPS when connecting over the network. Download an encrypted backup using a separate passphrase of at least 16 characters. This includes linked WhatsApp sessions, admin and SIP credentials, MFA, both caller lists, call policy, and ports. The download is limited to 64 MiB. Host-specific installation settings, firewall rules, and TLS certificate files are maintained separately.

To restore, choose the backup, enter its passphrase and your current admin password, and confirm replacement. The app checks the backup before scheduling a restart. Sign in with the admin password and MFA from the restored backup. Update any SIP clients and firewall rules if the restored ports differ. WhatsSIP keeps the prior database and caller lists in the protected state directory for rollback. WhatsApp may require a fresh QR if it has revoked a restored session.

## Testing and technical notes

Live PBX tests confirmed inbound ringing, two-way audio, hangup from either end, and recovery after restarting WhatsSIP. A live group voice test also passed with an allowed caller starting the call. Outbound WhatsApp calls and video calls are outside the current scope.

[Installer test workflows](.github/workflows) · [Historical test and dependency notes](https://github.com/JohnWallerUK/WhatsSIP/blob/97add2d71339e47eefe6d9fd18171fd90543a7b5/README.md#upstream-api-and-license-verification)
