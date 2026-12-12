#!/bin/bash
# Only run on disposable native builders from the project workflow.
set -euo pipefail
mkdir media
fetch() {
    curl --proto '=https' --proto-redir '=https' --retry 3 -fsSL "$@"
}
case "$1" in
    iso)
        source_url=https://cdimage.debian.org/debian-cd/current/amd64/iso-cd
        fetch "$source_url/SHA256SUMS" -o sums
        read -r digest filename < <(grep -E ' debian-[0-9.]+-amd64-netinst.iso$' sums)
        fetch "$source_url/$filename" -o base.iso
        bash installers/appliance/build-iso.sh base.iso "$digest" package/WhatsSIP.deb media/WhatsSIP-test-amd64.iso
        ;;
    img)
        url=$(fetch -w '%{url_effective}' https://downloads.raspberrypi.com/raspios_lite_arm64_latest -o base.img.xz)
        name=$(basename "$url")
        [[ $name == *.img.xz ]]
        fetch "https://downloads.raspberrypi.com/raspios_lite_arm64/images/${name%.img.xz}/$name.sha256" -o sums ||
            fetch "$url.sha256" -o sums
        read -r digest _ < sums
        [[ $digest =~ ^[a-f0-9]{64}$ ]]
        echo "$digest  base.img.xz" | sha256sum -c -
        xz -d base.img.xz
        sudo bash installers/appliance/build-img.sh base.img "$(sha256sum base.img | cut -d' ' -f1)" package/WhatsSIP.deb test.img
        xz -T2 -3 -c test.img > media/WhatsSIP-test-arm64.img.xz
        (cd media && sha256sum *.xz > WhatsSIP-test-arm64.img.xz.sha256)
        ;;
    *) exit 2 ;;
esac
