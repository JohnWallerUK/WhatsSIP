# Installer validation and initial security review

The candidate workflow builds packages from the commit under test. It uploads them as GitHub Actions artifacts. Its release gate requires successful native package checks, Go vulnerability scanning and antivirus scanning for that commit. The gate is a workflow status check. Repository rules and publishing jobs must explicitly require it before future distribution.

| Target | Automated checks |
| --- | --- |
| Windows x64 | Run the installer EXE for missing and invalid peer input, clean installation, same-version reinstall, remove and purge. Verify services, peer-scoped firewall rules, the Dashboard shortcut, password setup, rejected invalid credentials, authenticated Dashboard version and session key retention. |
| Debian amd64 and arm64 | Install the DEB, test package migration, encrypted backup and restore, Dashboard setup, real systemd startup and restart, HTTPS and SIP binding, UFW, Fail2Ban, remove and purge. |
| macOS Apple Silicon and Intel | Install the PKG, check its receipt and launchd registration, and sign in to the running Dashboard to verify the installed version. |

The job summary and individual logs are the evidence for each commit. A failed, skipped or cancelled required job blocks the candidate. A passing run covers hosted operating systems using fixture data. Release-to-release upgrades, Windows GUI automation, macOS removal, physical hardware, WhatsApp pairing, call routing and live two-way audio are outside this first gate.

## Initial review

- The Windows build script did not supply the source licence path required by NSIS. The candidate build now passes that path and verifies the OpenSSL and SQLCipher source archives against pinned SHA-256 digests. OpenSSL stays at the documented baseline version for this build. Review it against current upstream advisories before release.
- Existing Debian downloads check a digest fetched alongside the package over HTTPS. For unattended updates, require signed metadata with a separately trusted key, explicit platform and version checks, and downgrade protection before installer execution.
- The source scan covers Go advisories for the Linux build configuration. ClamAV scans the five distribution files with refreshed definitions. Review native dependencies separately, including SQLCipher, statically linked OpenSSL and container packages. Antivirus coverage depends on the scanner's format support.
- Review Dashboard exposure on each platform, the privileged installer and firewall boundaries, and backup key custody and restore failure handling. Exercise those boundaries with disposable data before updating a real installation.

## Follow-on development

1. Remove visible Personal branding while preserving installed service labels, package IDs and state paths used for upgrades.
2. Extend installer and management commands across platforms. Keep static IP changes opt-in and show the setup disclaimer.
3. Implement opt-in automatic updates at 03:00 with signed update verification, three retained encrypted pre-update backups, health checks and rollback. Add the Dashboard **Check for updates** button.
4. Add a support centre and link donations through GitHub only.
5. Address Umbrel packaging after the native release path is established.

The attestation job runs after every candidate check passes on a trusted repository push or manual run. It attests and verifies the exact five tested installers for Windows x64, Debian amd64 and arm64, and macOS Intel and Apple Silicon. Publish those verified bytes from the `attested-installers` artifact.

For unattended installation, verification must match the release's exact package digest, source commit, trusted workflow and production source ref. The validation branch is for testing. This job does not publish releases or install updates.
