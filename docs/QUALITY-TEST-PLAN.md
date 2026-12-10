# WhatsSIP quality and security test plan

Status: requirements, not evidence of passing tests. Audit existing coverage first; reuse existing tests and add missing coverage. Do not weaken assertions to obtain a pass.

## Mandatory preview and stable release gates

- [ ] Security: dependency freshness and vulnerability audit; SBOM; secret and credential leakage checks (including logs); authentication bypass, MFA, session expiry/logout, CSRF, malformed input and web security tests; antivirus and signed package provenance.
- [ ] Privacy: observe outbound network connections in controlled tests, document expected destinations, flag unexpected telemetry; never expose credentials or real user data.
- [ ] Installation: fresh install, upgrade from supported older versions, interrupted upgrade recovery, insufficient disk space, full uninstall and uninstall retaining settings; verify services, files and firewall cleanup.
- [ ] Backup: encrypted backup and restore, MFA enabled/disabled, cross-platform migration, database integrity and permissions; verify settings and accounts survive upgrades.
- [ ] Release isolation: stable updater never installs previews; authenticated /upgrade with confirmation, fixed trusted source, checksum and provenance verification; explicit owner approval before stable promotion; verify artifact identity and safe rollback compatibility.
- [ ] Network: host IP changes, firewall installed or enabled after installation, multiple approved SIP peers, reject unauthorized peers, network loss/recovery, VPN dashboard access, reverse proxy compatibility, port changes (80/443/custom), HTTPS-only and direct-origin security.
- [ ] Calls: incoming/outgoing signaling, two-way audio with fixtures, multiple account isolation, shared line on/off, DND schedules and important caller exceptions, block/allow lists, reconnect, defer upgrades while calls are active or ringing.
- [ ] Reliability: Go race detector where supported, database integrity, crash recovery, bounded log/temp storage, browser smoke tests (Firefox/Chromium/mobile viewport), broken documentation and dashboard links.
- [ ] Platform matrix: AMD64/ARM64 Debian, Raspberry Pi OS, Proxmox LXC, Windows, macOS and Umbrel as applicable to supported installers. Clearly distinguish actual platform tests from simulations.

## Debian package cleanliness (mandatory release gate)

- [ ] Inspect the actual final published-candidate .deb for each supported architecture (including universal packages). Compare payload and control archives against an explicit reviewed allowlist; fail on unexpected files, unsafe permissions, symlinks or paths.
- [ ] Reject bundled SIP monitoring and test utilities (sngrep, tcpdump, tshark, Wireshark, SIPp), packet captures, test fixtures, temporary scripts, debug dumps, development files, embedded test credentials and private keys. Inspect binary content and embedded assets as well as filenames; distinguish legitimate runtime diagnostics from test-only instrumentation.
- [ ] Inspect maintainer scripts, dependencies and installer behavior; verify no test-only packages or tools are installed indirectly. On a clean test host compare installed packages, services and files before and after installation; check dpkg integrity, accounting for intentional configuration changes.
- [ ] Audit compiled executables and bundled libraries for vulnerabilities, malware, unexpected embedded secrets and build provenance. Verify checksums and attestations against the exact release artifact; do not claim absolute security from scans.
- [ ] Validate ELF architecture and runtime selection on AMD64 and ARM64. Investigate redundant architecture payloads and package size; preserve universal installer compatibility unless an approved alternative passes installation, update and rollback tests.
- [ ] Record actual artifact inventory, architecture, size, scan results and pass/fail status in the public quality report. Block preview and stable publication on mandatory cleanliness failures.

## Optional OS maintenance installer checks

- [ ] Test opt-in and default refusal on Debian, Raspberry Pi OS, Ubuntu, Mint and Zorin; verify distribution security origins, APT timers and effective cleanup settings.
- [ ] Preserve existing policies including disabled policies, detect appliance hosts (Umbrel and Proxmox), skip kernel cleanup in LXC, and never change policies during noninteractive installation.
- [ ] Test repeated installation, partial failure recovery, package manager conflicts, unattended-upgrades dry run, safe dependency cleanup, no automatic reboot and uninstall preserving OS maintenance.
- [ ] Check whether OS upgrades can restart WhatsSIP or interrupt active calls; document limitations and validate any coordination before claiming call protection.

## Nightly and extended checks

- [ ] Extended fuzz testing, deeper web security scanning in isolated test environments, dependency update checks.
- [ ] 24-hour endurance testing, memory leak and CPU usage monitoring, disk growth and repeated reconnection.
- [ ] Expanded browser and platform compatibility matrix.

## Physical/manual validation

- [ ] Real incoming/outgoing WhatsApp calls, two-way audio and FRITZ!Box/physical SIP handset compatibility.
- [ ] Real platform checks where CI cannot reproduce hardware or host behavior.
- [ ] Record version, date, environment and outcome; never report a simulation as real hardware validation.

## Public quality report

Generate a dated report tied to commit, release and workflow run. Include each test category, actual pass/fail/skipped/not-run status, artifact provenance and links to evidence. Never publish secrets, personal data or fabricated results. Essential failures block publication. Explicitly document unsupported or manual-only checks and require owner approval for stable promotion. Nightly checks should report regressions and block subsequent releases when applicable until resolved.

## Implementation notes

Audit existing workflows and tests before adding new ones. Use synthetic credentials and isolated fixtures; do not contact real WhatsApp accounts or production systems in CI. Keep preview work off main until approved. Implement and validate release gates rather than treating this checklist as executable coverage.
