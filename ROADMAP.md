# Roadmap

## Current priority: Debian package and Raspberry Pi image
- [ ] Audit existing universal package and tests.
- [ ] Implement guarded whatssip-appliance-setup.sh and image-provisioned /etc/whatssip-appliance marker.
- [ ] Build bootable 64-bit Raspberry Pi IMG with WhatsSIP preinstalled, SSH, initial administrator setup, compulsory password change, unique per-device secrets and host keys, and boot branding.
- [ ] Ensure ordinary Debian installs never receive appliance branding or account changes.
- [ ] Test image boot and physical hardware before release.

## Later
- [ ] Build Debian installation ISO using the same appliance setup.
- [ ] Add signed offline Upgrade from file to the existing dashboard update section; preserve stable automatic updates and report GitHub connectivity failures with a release link.
- [ ] Test offline upgrade, compatibility, rollback and settings preservation.

No separate preview upgrade page is planned.
