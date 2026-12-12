# WhatsSIP test media

Use an isolated test network and a spare SD card or disposable VM. These development builds have no stable release signature. Download the artifact from the GitHub Actions run for the intended commit. Extract the ZIP, then check the enclosed files before writing any media.

```sh
sha256sum -c WhatsSIP-test-arm64.img.xz.sha256
# Or, for an amd64 PC or virtual machine
sha256sum -c WhatsSIP-test-amd64.iso.sha256
```

The checksum detects corruption. Check the repository, workflow and commit separately to establish where the artifact came from.

## Raspberry Pi

Use Raspberry Pi Imager's custom image option with the compressed ARM64 IMG. Writing it erases the selected card. Use a 64-bit Pi, wired Ethernet, a monitor and a keyboard. Skip all Imager customisation. SSH starts automatically on TCP 22. Use the Pi console or connect with `ssh administrator@DEVICE-IP` from a trusted computer.

**The Pi has a public initial password.** Anyone with network access could claim it first. Boot on an isolated network or change the password locally before attaching Ethernet. Never forward SSH from the internet.

1. Sign in as `administrator` with `WhatsSIP-Setup!` (case sensitive).
2. At the mandatory password change, enter the temporary password again when prompted for the current password. Choose a strong, unique new password and confirm it.
3. Reconnect with the new password if SSH closes. Verify `sudo -v` using that password.

## Debian installer

Boot the amd64 ISO and choose Install or Graphical install. Provide network access to a Debian mirror. Debian Installer uses the username `administrator`. Enter and confirm your own strong password when prompted. The ISO has no default password and does not force a change at first login. Review the target disk and partition choices. The installer needs network access for packages. Remove the installation media before restarting.

## First boot

Both appliances enable SSH, deny direct root SSH login and start WhatsSIP automatically. Use `ssh administrator@DEVICE-IP` and elevate individual commands with `sudo`. Verify the SSH fingerprint at the physical console with `ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub`. The Dashboard setup code is separate from the Linux password.

Before enabling UFW, check `sudo ufw show added` for the SSH allowance on TCP 22. Keep console access available, particularly when changing ports or firewall policy. The standalone DEB does not provision a login or manage SSH.

Wait for the system to finish configuring packages. At the local console, run

```sh
systemctl status whatssip-appliance-firstboot.service whatssip.service
hostname -I
sudo cat /var/lib/whatssip/secrets/admin-setup-code
```

The first-boot unit is a oneshot and can be inactive after success. Its completion marker is at `/var/lib/whatssip-appliance/configured`. Open `https://DEVICE-IP:8443/login` on the trusted test LAN. Verify the certificate fingerprint against the device before entering credentials.

```sh
sudo openssl x509 -in /var/lib/whatssip/tls/dashboard-lan.pem -noout -fingerprint -sha256
```

Enter the setup code and choose a unique Dashboard password of 24 to 128 characters, or use the code to restore an encrypted backup. Do not share the code or put it in logs. The service removes the code after successful initial setup. Check the update schedule before leaving the test system online.

## Building

Dispatch the Debian workflow on `development/appliance-image` with publishing disabled. It builds the universal package, runs the audit and creates temporary test artifacts. The ISO smoke test boots the installer kernel directly in QEMU. Check bootloader operation, disk installation and first boot separately. Run the builders only on disposable machines with trusted base images and a verified package. Never run the provisioning script on a working host.
