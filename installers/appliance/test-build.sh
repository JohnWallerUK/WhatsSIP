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
        sudo apt-get install -y --no-install-recommends qemu-system-x86
        bash installers/appliance/test-iso.sh media/WhatsSIP-test-amd64.iso
        ;;
    img)
        index=https://downloads.raspberrypi.com/raspios_lite_arm64/images
        fetch "$index/" -o listing
        folder=$(grep -oE 'raspios_lite_arm64-[0-9]{4}-[0-9]{2}-[0-9]{2}/' listing | sort -u | tail -1)
        fetch "$index/$folder" -o listing
        name=$(grep -oE '[0-9-]+-raspios-[a-z]+-arm64-lite.img.xz"' listing | head -1 | tr -d '"')
        [[ -n $folder && -n $name ]]
        fetch "$index/$folder$name.sha256" -o sums
        fetch "$index/$folder$name" -o base.img.xz
        read -r digest _ < sums
        [[ $digest =~ ^[a-f0-9]{64}$ ]]
        echo "$digest  base.img.xz" | sha256sum -c -
        xz -d base.img.xz
        sudo bash installers/appliance/build-img.sh base.img "$(sha256sum base.img | cut -d' ' -f1)" package/WhatsSIP.deb test.img
        xz -T2 -3 -c test.img > media/WhatsSIP-test-arm64.img.xz
        (cd media && sha256sum -- *.xz > WhatsSIP-test-arm64.img.xz.sha256)
        ;;
    *) exit 2 ;;
esac
