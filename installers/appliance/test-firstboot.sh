#!/bin/bash
# Run from repository root. Only the disposable container sees a test marker.
set -euo pipefail
docker run --rm -i --network none -v "$PWD/installers/appliance:/test:ro" debian:12 bash -eu <<'TEST'
marker=/etc/whatssip-appliance
setup=/test/whatssip-appliance-setup.sh
mkdir /mock
export PATH=/mock:$PATH
cat >/mock/mock <<'MOCK'
#!/bin/sh
echo "${0##*/} $*" >>/calls
if [ "${0##*/}" = dpkg-query ]; then echo "$STATUS"; fi
MOCK
chmod +x /mock/mock
for cmd in ssh-keygen dpkg-query dpkg systemctl; do ln -s mock "/mock/$cmd"; done
reject() {
    if sh /test/whatssip-appliance-access.sh; then exit 1; fi
    if sh "$setup"; then exit 1; fi
    if sh /test/whatssip-appliance-login.sh; then exit 1; fi
    test ! -e /etc/ssh/sshd_config.d/00-whatssip.conf
    test ! -e /calls
}
reject
echo invalid > "$marker"
reject
echo whatssip-appliance-v1 > "$marker"
chmod 666 "$marker"
reject
chmod 644 "$marker"
chown 1000 "$marker"
reject
chown 0 "$marker"
mv "$marker" /original
ln -s /original "$marker"
reject
mv -Tf /original "$marker"
for status in unpacked half-configured installed; do
    sh /test/whatssip-appliance-access.sh
    STATUS=$status sh "$setup"
    grep -qx 'ssh-keygen -A' /calls
    grep -qx 'systemctl is-active --quiet whatssip.service' /calls
    if [[ $status == installed ]]; then
        ! grep -q '^dpkg ' /calls || exit 1
    else
        grep -qx 'dpkg --configure whatssip' /calls
    fi
    test -f /var/lib/whatssip-appliance/configured
    rm /var/lib/whatssip-appliance/configured
    rm /calls
done
if STATUS=not-installed sh "$setup"; then exit 1; fi
if grep -q '^systemctl ' /calls; then exit 1; fi
TEST
