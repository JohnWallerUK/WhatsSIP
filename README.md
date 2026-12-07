# WhatsSIP

<img src="installers/linux/uk.waller.WhatsSIP.png" alt="WhatsSIP logo" width="96" height="96">

WhatsSIP is an open-source, experimental bridge for incoming WhatsApp voice calls. It runs on your own computer and rings a compatible SIP phone, softphone, or PBX when an allowed caller calls your linked WhatsApp account. WhatsSIP waits for the SIP phone to answer before answering the WhatsApp call.

Use the web Dashboard to link your WhatsApp account, set up your SIP device, and choose which callers can ring through. The project uses an unofficial WhatsApp linked-device integration and is independent of WhatsApp and Meta.

## Downloads

[Browse installer files](https://github.com/JohnWallerUK/WhatsSIP/tree/main/downloads)

- [Windows x64 installer (v0.1.12)](https://github.com/JohnWallerUK/WhatsSIP/releases/latest/download/WhatsSIP.exe) · [Install and upgrade instructions](#windows-x64-setup)
- [macOS 15+ Apple Silicon installer (v0.1.12)](https://github.com/JohnWallerUK/WhatsSIP/releases/latest/download/WhatsSIP-0.1.12-macos-arm64.pkg)
- [macOS 15+ Intel installer (v0.1.12)](https://github.com/JohnWallerUK/WhatsSIP/releases/latest/download/WhatsSIP-0.1.12-macos-amd64.pkg)
- [Debian amd64 installer](https://github.com/JohnWallerUK/WhatsSIP/releases/latest/download/WhatsSIP.deb) · [Headless install and upgrade instructions](#headless-debian-setup)
- [Debian arm64 installer for 64-bit Raspberry Pi OS](https://github.com/JohnWallerUK/WhatsSIP/releases/latest/download/WhatsSIP-arm64.deb)
- [Release notes and downloads](https://github.com/JohnWallerUK/WhatsSIP/releases/latest)

## Windows x64 setup

Open 64-bit PowerShell as administrator and run:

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

[Download the script](https://whatssip.waller.uk/install.ps1) · [Download the Windows x64 EXE](https://github.com/JohnWallerUK/WhatsSIP/releases/latest/download/WhatsSIP.exe)

## Headless Debian setup

Open a terminal on a Debian-based amd64 or arm64 machine, including a Raspberry Pi running 64-bit Raspberry Pi OS, and paste this command. Setup picks the package for your architecture. The menu lets you install or upgrade, back up, restore, or uninstall WhatsSIP.

```sh
curl -fsSLo install.sh https://whatssip.waller.uk/install.sh && sh ./install.sh
```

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

For non-Debian Linux distributions, see the [Docker Compose setup](#private-setup-after-approval). Manage the firewall on the host.

[Download for amd64](https://github.com/JohnWallerUK/WhatsSIP/releases/latest/download/WhatsSIP.deb) · [Download for arm64](https://github.com/JohnWallerUK/WhatsSIP/releases/latest/download/WhatsSIP-arm64.deb) · [Download the script](https://whatssip.waller.uk/install.sh)

## Platform status

| Platform | Personal prototype |
| --- | --- |
| Umbrel | Docker Compose deployment used for live call tests |
| Debian Linux (amd64 and arm64) | Native packages. CI covers installation, Dashboard startup, encrypted backup and restore, firewall setup, and uninstall. Raspberry Pi hardware testing is pending. |
| Windows (x64) | Unsigned v0.1.12 installer. Setup requires the SIP device IP on a fresh install and creates Windows Firewall rules. The service updates those rules when settings change. |
| macOS 15+ | Apple Silicon and Intel v0.1.12 service installers passed installation and Dashboard startup on GitHub runners. Firewall setup is manual. Live calls still need testing. |

The planned Business edition depends on an official WhatsApp Business Calling integration. That integration is pending.

## Before you pair an account

WhatsSIP is an experimental, independent project. It uses an unofficial WhatsApp linked-device integration and is unaffiliated with WhatsApp or Meta. WhatsApp can suspend or disable accounts for violations of its terms. Unofficial integrations can stop working if WhatsApp changes its service. Review the [applicable WhatsApp terms](https://www.whatsapp.com/legal/terms-of-service-uk/revisions/20250317/) before pairing and pair only an account you own or are authorised to link.

WhatsSIP forwards call audio and caller ID to the SIP device you configure. Use a trusted device and network, and follow applicable privacy and consent requirements. SIP and audio traffic are unencrypted in UDP lab mode.

## License

Copyright © 2026 Waller.UK. WhatsSIP is licensed under [GNU GPL version 3](LICENSE). Its dependencies retain their own licenses. The Personal build includes the GPL-3.0 dependency `go.mau.fi/libsignal`.

## What is implemented

- Opt-in linked-device QR pairing. The dashboard requires an administrator password and supports authenticator MFA. It serves HTTP and HTTPS on the same port when a usable server certificate is present.
- Single-peer SIP registrar with short-lived, single-use SHA-256 Digest challenges. The service offers SIP over TLS with SDES-SRTP by default. The explicit `udp-lab` option uses unencrypted SIP and RTP for isolated compatibility testing.
- Inbound one-to-one audio and experimental inbound group voice, one call at a time. WhatsApp PCM is bridged in memory to and from PCMA or PCMU. SIP traffic initiated by the SIP device or PBX to place a call receives a rejection. Group voice uses the same allow list for the call creator. An allowed creator may bring in other participants. Video calls are outside the prototype. Group audio still needs a live spare-account test.
- Default-deny caller matching by WhatsApp LID or phone identity. A saved WhatsApp LID-to-phone mapping can match an alternative account identity. Unknown and unsupported offers stop before MeowCaller's preliminary accept, so WhatsSIP sends no accept or reject for them. WhatsApp still receives its routine protocol acknowledgement. The effect on iPhone ringing requires a live test.
- Caller ID uses the configured phone number in SIP From where available and a configured username as display text. A username entry is bound to a LID or phone number supplied by the operator. The verified WhatsApp offer API does not provide a trustworthy username field, and the prototype does not do live username lookup. Use a stable LID for username-only contacts. The SIP device or PBX may transform or omit display text.
- SQLCipher session storage with an independently mounted 256-bit key, initial and automatic reconnect for a paired session, no media recording or diagnostics recorder, and service logs without caller or credential data. WhatsApp network traffic is intrinsic to pairing and calling. There is no application telemetry.
- Non-root container, read-only root filesystem, no Linux capabilities or Docker socket, explicit state mount, and no Docker port publishing. Compose defaults to loopback with host networking so SIP and SDP can advertise the same reachable LAN address during a hardware test. A LAN bind is an explicit change.

## Private setup after approval

1. Keep this directory local. With Docker Compose available, create `private/state`, `private/config`, `private/secrets`, and `private/tls`. Give UID 10001 access to the files it mounts and write access to `private/state`. Keep secrets and private keys at mode 0600, directories at 0700, and the parent protected. Generate `private/secrets/session-key`, `sip-password`, and `admin-password` independently with `openssl rand -hex 32`. Keep the session key in separate custody from the encrypted backups.
2. Put the LAN server certificate and key in `private/tls/server.crt` and `server.key`. Include the chosen address or hostname in the SAN and establish trust on the browser and SIP device or PBX for SIP TLS. If the SIP leg needs a new outbound TLS connection, the SIP device or PBX certificate must also be verifiable by WhatsSIP. An optional `private/tls/fritz-ca.crt` supplies a dedicated trust anchor for that connection. Put only the public client-issuing CA certificate in `private/tls/admin-ca.crt`. Issue an admin certificate with the client-auth EKU and import its certificate and private key into the admin browser. Keep the client private key and CA signing key off the Umbrel.
3. Populate `private/config/allowlist.json` with explicit callers, or start with `[]`. Example structure (fixture identities only):

   ```json
   [
     {"lid": "123456789012345", "username": "friend"},
     {"phone": "+442012345678"}
   ]
   ```

   A restart applies changes. For LID-only callers, obtain the stable account identifier independently. The current UI deliberately omits a caller discovery view.

4. Before binding a LAN address, configure the host firewall to admit TCP 8443 only from your admin device, TCP 5060 only from the SIP device or PBX, and UDP 17000–17015 only from the SIP device or PBX. In isolated `udp-lab` mode use UDP 5060 instead. Do not add a router port forward or an Umbrel web proxy. Set `WHATSSIP_BIND` to the Umbrel's reserved LAN IPv4, `WHATSSIP_FRITZ_IP` to the router's LAN IPv4, and optionally `WHATSSIP_SIP_USER` to the numeric extension. If port 5060 is occupied, set `WHATSSIP_SIP_PORT` to a free port and use that same port in your firewall and SIP registrar settings. This is a single-container Compose package. Umbrel's app-store packaging and installer have not been exercised.
5. Build with `docker compose build`. Run `./scan.sh whatssip:local` with govulncheck and Trivy installed. Start with `docker compose up -d` only after the firewall and TLS trust are configured. Set up the SIP device or PBX SIP provider account against the LAN bind address and configured user and password, and route it to one spare handset. Verify Digest SHA-256, certificate trust, reverse-direction INVITE delivery and SRTP on the installed PBX firmware. There is no automatic downgrade.
6. Visit HTTPS port 8443 with the admin client certificate. Select **Pair spare account**, then open the current QR. Scan from **Linked devices** on the spare account. An expired QR returns an empty state until a fresh code is available. Keep the main account unpaired. Unofficial linked-device and call APIs can change and carry an account suspension risk even for a spare account.

## Dashboard access

When the dashboard has a usable server certificate, both `http://<Umbrel-IP>:8443/` and `https://<Umbrel-IP>:8443/` work. Without a usable certificate, the default is HTTP only.

For HTTPS, place `server.crt` and `server.key` in the private TLS directory. The certificate must cover the IP or hostname you use, and the browser must trust its issuer. HTTPS does not require a browser client certificate by default.

Administrators can set `WHATSSIP_ADMIN_MODE` in the Compose environment to pin `http`, `https`, `both`, or `https-mtls`. The last mode also requires an admin CA and browser client certificate. All modes use the same dashboard port and password/MFA settings. **Connection and ports** lets you change the web and SIP ports. WhatsSIP saves them and restarts. Update the SIP registrar port on your SIP device and any host firewall rules tied to the previous ports. Initially, `WHATSSIP_WEB_PORT` and `WHATSSIP_SIP_PORT` set the defaults. Keep the dashboard on a trusted LAN or limit access to your VPN. HTTP does not encrypt browser traffic. These settings do not change encrypted storage or SIP transport.

## Call forwarding

**Call forwarding** offers allow-list-only mode and **Allow all calls except blocked callers**. The block list takes priority in both modes and checks the caller’s visible phone number and WhatsApp LID when available. If only an LID is known, add that LID to block the caller. For group calls the rules apply to the caller who started the group call. Both modes forward supported incoming voice calls.

## Connect a SIP device

1. In the WhatsSIP dashboard, open **Set up a SIP device** for the registrar address, port, transport, and allowed device address.
2. Add a SIP account to your desk phone, softphone, or PBX. Enter the same numeric SIP username for the username and authentication name, and use the matching SIP password. The shared credentials are managed under **Passwords**. Dedicated credentials are managed under the linked account’s **SIP settings**.
3. Select G.711 A-law (PCMA) or G.711 μ-law (PCMU) and match the configured SIP and media modes. The default is SIP TLS with SHA-256 Digest and SDES-SRTP. The explicitly enabled LAN test mode uses UDP and RTP/AVP. It uses MD5 Digest only when the administrator enables that compatibility option.
4. The installation accepts one configured LAN peer address. To replace the peer, set `WHATSSIP_FRITZ_IP` to the new device’s reserved LAN IPv4 address, update the SIP and RTP host firewall rules to match, and recreate the service with its existing transport settings. Multiple dedicated SIP logins can register from that peer. A PBX can ring several downstream phones.
5. Confirm **Registered**, pair the receiving WhatsApp account, and make a voice call from an allowed caller. Check ringing and audio both ways.

The test PBX has been tested live. Other devices need to support the configured registration, transport, and audio settings.

## Software updates

On Windows, Linux and macOS, open **Software updates** in the Dashboard to check the installed version against the latest public GitHub release. **Automatically check for updates** is off by default. Enable it to check at startup and every 12 hours. Use the linked release downloads to install an update.

### Debian unattended installation

The updater timer is off by default. It verifies installer provenance from the
WhatsSIP validation workflow on GitHub’s main branch and requires a verified
package for the currently installed version before it changes the service. The
first attested installer must be installed manually if the current installer has
no attestation. Automatic installation needs a version of GitHub CLI with
`gh attestation verify` support and a working GitHub authentication session for
the update service. The updater verifies the local HTTP Dashboard is healthy before stopping it. If verification or backup fails, the existing install stays
in place.

Once the attested installers are available, enable the timer on an opted-in
Debian host with `sudo install -m 0600 /dev/null /etc/whatssip/automatic-updates`
and `sudo systemctl enable --now whatssip-update.timer`. The timer runs daily.
Windows and macOS use the Dashboard update check and manual installation.

## Dashboard backup and restore

Over HTTPS, open **Backup and restore**. Download an encrypted backup using a separate passphrase of at least 16 characters. This includes linked WhatsApp sessions, admin and SIP credentials, MFA, both caller lists, call policy, and ports. The download is limited to 64 MiB. Host-specific installation settings, firewall rules, and TLS certificate files are maintained separately.

To restore, choose the backup, enter its passphrase and your current admin password, and confirm replacement. The app checks the backup before scheduling a restart. Sign in with the admin password and MFA from the restored backup. Update any SIP clients and firewall rules if the restored ports differ. WhatsSIP keeps the prior database and caller lists in the protected state directory for rollback. Restoring onto a different installation requires a fresh WhatsApp pairing. A restore on the original installation keeps its linked sessions, subject to WhatsApp expiry or revocation.

## Offline encrypted backup and restore

Only the SQLCipher database holds the linked device session. Keep the session key and other credentials off the backup destination. The allow list and TLS files are separate configuration and need their own protected copy if required.

- Stop WhatsSIP with `docker compose stop` and verify it is stopped. Confirm `session.db-wal`, `session.db-shm` and `session.db-journal` are absent before taking a cold copy of `private/state/session.db`. If a sidecar remains, resolve recovery before copying. Copy the database with mode 0600 to the backup destination and keep the key separately. Record a SHA-256 checksum for copy verification.
- Stop the service before restoring. Retain the former encrypted state directory as a rollback copy. Verify the backup checksum, stage the encrypted database in a fresh state directory with mode 0700, and set mode 0600 and ownership UID 10001 on the database. Restore the matching key file from separate custody and replace the state directory while the service is stopped. Startup validates the encrypted database before serving. Restart only the one instance that will own the session. A revoked or expired linked-device session still requires pairing again.

## Upstream API and license verification

- [whatsmeow at the pinned revision](https://github.com/tulir/whatsmeow/tree/e9a033b24933cc8d90fa5ff8991b1268ba80a140) is MPL 2.0. It exposes QR pairing, call metadata and LID mappings. WhatsApp media comes from MeowCaller.
- [MeowCaller at the pinned revision](https://github.com/purpshell/meowcaller/tree/27a3c6b18657614c9ec2ed16dfc497eff11de6ec) is MIT. That revision uses upstream whatsmeow directly. The current upstream branch uses hypermeow. MeowCaller depends on private whatsmeow internals for call transport and exposes 16 kHz mono, 60 ms PCM frames. The dependency pins are intentional.
- [sipgo v1.7.2](https://github.com/emiago/sipgo/tree/v1.7.2) is BSD-2-Clause. It provides the REGISTER transaction, SIP transports and dialog stack. [Diago v0.42.2](https://github.com/emiago/diago/tree/v0.42.2) is MPL 2.0 and adds SIP dialog, SDP, RTP/SRTP and G.711 handling. [SQLCipher 4.21.0](https://github.com/sqlcipher/sqlcipher/tree/v4.21.0) uses a BSD-style license. The build verifies its source archive hash and links it through [mattn/go-sqlite3](https://github.com/mattn/go-sqlite3) under MIT. A Go vulnerability scan does not cover the native library or the base image.

## Hardware acceptance

With the spare account and an approved test window, verify registration on the actual test PBX, handset ringing, caller ID, intelligible speech from both sides, hangup from either side, and reconnection after a network interruption. Then call from an unlisted account and check whether the iPhone rings while the SIP device or PBX stays silent. Record SIP transport and negotiated media security, along with PBX firmware version. Passing a synthetic media test does not establish real WhatsApp interoperability. Outgoing calling is deferred.

## Reproducing the local checks

The Docker build runs the Go tests before compiling the binary. For native Linux testing, use a Go 1.27.4 toolchain and the same SQLCipher build as the Dockerfile. Set `CGO_CFLAGS=-I<sqlcipher-prefix>/include`, `CGO_LDFLAGS=-L<sqlcipher-prefix>/lib`, and `LD_LIBRARY_PATH=<sqlcipher-prefix>/lib`, then run `go test -tags libsqlite3 ./...`. Use the same environment for the Go portion of `scan.sh`.

The automated media test opens real loopback SIP dialogs, checks caller ID and SDP, and sends a synthetic tone through the bridge in each direction with PCMA. It runs once with UDP/RTP and once with SIP TLS/SDES-SRTP. The WhatsApp PCM endpoint is simulated. Other tests cover startup with an encrypted store, HTTPS client certificate plus password, blocked cross-origin pairing requests, phone-to-LID matching, default deny, and restoration of an encrypted database copy with a wrong-key rejection.

On 4 December 2026 the five-run test suite, the race-detector run, `go vet`, and the native build passed. The final Go vulnerability scan reported no findings. Docker was unavailable in the build environment, so the image, image scan, and Umbrel installation were not exercised. No WhatsApp account was paired. Real WhatsApp media, iPhone behaviour for ignored offers, and test PBX compatibility still require the spare-account hardware test.

## test PBX test result

A live incoming WhatsApp voice call rang a test PBX handset on the user's Umbrel setup. The user confirmed clear speech in both directions. WhatsSIP paired a spare linked-device account after refreshing the WhatsApp Web client version, and the caller was on the allow list. If the container is rebuilt or restarted, give the SIP device or PBX time to register again before testing a call. Disabling and re-enabling the test number triggered a fresh registration during the test.

The successful run used the dedicated registrar port 15061, SIP over UDP, RTP/AVP and explicitly enabled MD5 Digest in the firewall-restricted lab mode (`WHATSSIP_SIP_MODE=udp-lab`, `WHATSSIP_SIP_LAB_MD5=1`). The SIP device or PBX rejected the private certificate authority during the TLS test. SHA-256 Digest reached the registrar in UDP mode but the response did not match; MD5 authenticated with the test credentials. The HTTPS admin continued to use a client certificate plus password. This run establishes inbound ringing and bidirectional speech. The user also confirmed that the SIP device or PBX handset displayed the caller’s name. The source of the displayed name was not independently verified. The user also tested an unlisted caller and confirmed that the spare account’s iPhone rang while the SIP device or PBX handsets stayed silent. Hanging up from the calling WhatsApp phone ended the handset call, and hanging up from the SIP device or PBX handset ended the call on the calling WhatsApp phone. Recovery after network loss remains to be verified on this setup.

A later restart test confirmed WhatsApp reconnect and incoming offers without re-pairing. WhatsSIP had no fresh SIP device or PBX binding even while the router showed the number online. The UDP registrar now advertises a 120-second maximum registration lifetime to request more frequent renewal. After applying the change, hardware logs showed multiple successful SIP device or PBX registrations after WhatsSIP restarted. The user confirmed that a post-restart call rang the handset and carried speech both ways. The restart recovery check passed in the LAN test configuration. A separate network-loss test was not conducted.

## Group voice test

The user confirmed that the SIP device or PBX handset could join a WhatsApp group voice call started by a caller on the allow list after another participant was removed from the list. This verifies that admission uses the call creator rather than requiring every participant to be allowed. The user confirmed the participants could hear each other. A screenshot showed participant tiles with coloured outlines and audio activity indicators, and the user reported normal group-call operation. The reverse test with an unlisted creator remains unverified. A handset callback used the SIP device or PBX’s existing outgoing VoIP number. Outbound WhatsApp calling is not implemented.

## Browser admin

The dashboard supports certificate-backed sign-in, logout and an app-only restart. Restart validates the on-disk allow list first, ends any active call, and requires sign-in again. The dashboard shows WhatsApp and SIP status, displays the pairing QR inline, and lets you add, edit or remove allowed callers without a restart. A WhatsApp username can be kept as a label alongside a verified phone identity or LID. Use the current admin password to change either credential. After changing the SIP password, update it on the SIP device or PBX and wait for registration. The dashboard does not display saved passwords. Caller changes are stored in the protected `private/config` directory. Admin password verifiers and SIP Digest credentials are stored in the encrypted session database. Existing plaintext setup files and legacy credential files can be removed after a successful migration and sign-in check. Keep the session key separately.

The user also confirmed that hanging up on the SIP device or PBX handset during the tested group call leaves the other group participants connected.

The user added a second caller through the live dashboard and confirmed that the additional caller could ring the SIP device or PBX handset. Dashboard edits update the active allow list without an app restart.
