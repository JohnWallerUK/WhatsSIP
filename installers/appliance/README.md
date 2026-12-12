# WhatsSIP downloads and appliance setup

Use the [official download page](https://download.whatssip.net) for released software. Test media require the authorised test channel. Choose the universal DEB for an existing system. The AMD64 installer and ARM64 image are for dedicated machines. Writing media erases the selected disk.

Verify the release signature and compare SHA-256 checksums before use. Never trust a signing key supplied only alongside an unverified download.

## Raspberry Pi ARM64 IMG

> **Public SSH login**  
> Username **administrator** (display name **Administrator**)  
> Initial password **WhatsSIP-Setup!**  
> Connect with `ssh administrator@DEVICE-IP`. Replace DEVICE-IP with the address in your router's DHCP leases. Enter the temporary password again when asked for the current password, then type and confirm a strong new password. Reconnect using the new password. Run `passwd` to change it again.

Anyone who can reach SSH could use the public password before you. Change it promptly and never forward port 22 to the internet. Verify the host key against the local console with `ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub`.

Write the compressed IMG using Raspberry Pi Imager's custom image option. Skip customisation. Connect Ethernet and power on. DHCP starts automatically. No login, password change or static IP is needed before installation or Dashboard setup. The Pi needs internet access, working DNS and an accurate clock to fetch and verify the latest stable WhatsSIP release. Failed attempts retry every 90 seconds. For diagnostics run `journalctl -u whatssip-appliance-firstboot.service`.

> **Give your SIP server a predictable address after setup.** Reserve the Pi's address against its wired MAC in your router's DHCP settings, then renew the lease or reboot. This keeps your SIP phones pointed at the same server. Alternatively, configure a static address outside the DHCP pool.

For a static address use the local console, since this can disconnect SSH. Run `nmcli connection show --active` and `ip route`. Replace the example connection, address, prefix, gateway and DNS with the correct values for your network. Check for address conflicts first.

```sh
sudo nmcli connection modify "Wired connection 1" ipv4.method manual ipv4.addresses 192.168.1.50/24 ipv4.gateway 192.168.1.1 ipv4.dns 192.168.1.1
sudo nmcli connection up "Wired connection 1"
```

## Debian AMD64 ISO

Boot the ISO and choose DHCP or static IP. A DHCP reservation is an alternative to entering a fixed address manually. Provide network access to a Debian mirror. Review disk and partition choices carefully.

The Linux account **Administrator** uses login **administrator** for SSH, sudo, maintenance, OS updates and troubleshooting. Choose and confirm your own strong password during installation. There is no default password or forced first change on the ISO. Remove the ISO before rebooting.

## Browser setup

Open `https://DEVICE-IP:8443/`. Verify the certificate before entering credentials. With console access you can compare the fingerprint using `sudo openssl x509 -in /var/lib/whatssip/tls/dashboard-lan.pem -noout -fingerprint -sha256`.

**The first visitor to complete setup controls the server.** Limit access while setting up and do not expose the unconfigured Dashboard to the internet. No SSH session or setup code is required. Choose **New installation** to create a separate Dashboard password and follow the guide for MFA, network, SIP and WhatsApp pairing. **Restore from backup** uses an encrypted backup and its passphrase. Sign in with the restored credentials and MFA after restart. A Pi fetching stable software uses that release's interface.

Both appliances enable SSH, disable root SSH login, reserve TCP 22 in UFW and start WhatsSIP automatically. Verify `sudo -v`, `systemctl status ssh whatssip` and `sudo ufw show added`. Check SSH access from a second terminal before closing an existing session after firewall changes. The standalone DEB manages the WhatsSIP service identity and application firewall rules only. It does not provision login accounts, change network addresses or configure SSH.

## Testing a matching package on Pi

For a test image only, copy the exact matching universal DEB from the same verified build to the boot partition as `WhatsSIP-test.deb` before first power-on. The builder pins its digest. Any mismatch stops installation until you correct or remove the file. Remove your copy after successful installation. Without this optional file, the Pi fetches stable software. Never clone storage after enrollment.
