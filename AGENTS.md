# Development instructions

- Maintain one universal WhatsSIP.deb for amd64 and arm64 Debian and 64-bit Raspberry Pi OS. Do not revive discontinued native platforms.
- Reuse the core package for appliance ISO and IMG. Keep appliance branding and OS configuration separate from ordinary installations.
- Appliance setup must fail before modifications unless a root-owned appliance marker provisioned by the image builder is present. Never create the marker in the setup script itself. Preserve existing settings on repeat runs.
- Preserve credentials, MFA, linked sessions, ports and firewall configuration on upgrades. Never expose secrets or private signing keys.
- Verify signed packages, compatibility, rollback and offline dependency availability before installation. Do not install arbitrary uploaded packages as root.
- Test installation, upgrade, removal, backup/restore, firewall and security on both architectures. Distinguish CI tests from physical hardware tests. Do not claim tests passed without evidence.
- Read ROADMAP.md and DEVELOPMENT.md before work; update progress and blockers after each task. Use a development branch for implementation and do not publish untested releases.
- Keep confidential plans and private development out of this public repository.
