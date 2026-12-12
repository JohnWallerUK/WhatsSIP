# WhatsSIP test media

Use an isolated test network and a spare SD card or disposable VM. These development builds have no stable release signature. Download the artifact from the GitHub Actions run for the intended commit. Extract the ZIP, then check the enclosed files before writing any media.

```sh
sha256sum -c WhatsSIP-test-arm64.img.xz.sha256
# Or, for an amd64 PC or virtual machine
sha256sum -c WhatsSIP-test-amd64.iso.sha256
```

The checksum detects corruption. Check the repository, workflow and commit separately to establish where the artifact came from.

## Raspberry Pi

Use Raspberry Pi Imager's custom image option with the compressed ARM64 IMG. Writing it erases the selected card. Use a 64-bit Pi, wired Ethernet, a monitor and a keyboard. Create a unique local user and password in Imager or at the OS console. SSH follows the OS settings. If enabling it, prefer key authentication.

## Debian installer

Boot the amd64 ISO and choose Install or Graphical install. Provide network access to a Debian mirror. Choose a local administrator password and review the target disk and partition choices. The installer needs network access for packages. Remove the installation media before restarting.

## First boot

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
