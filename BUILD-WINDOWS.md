# Windows x64 build

Build on Linux with the Go version in go.mod, an x86_64-w64-mingw32 GCC toolchain, NSIS, Perl and make. The installer script resolves pinned Go dependencies through the Go module cache. Obtain the SQLCipher amalgamation and OpenSSL source matching the versions documented below.

    mkdir openssl-build
    tar -xzf openssl-3.5.7.tar.gz -C openssl-build --strip-components=1
    cd openssl-build
    perl Configure mingw64 --cross-compile-prefix=x86_64-w64-mingw32- no-shared no-tests no-docs
    make build_sw
    cd ..
    installers/windows/build-installer.sh sqlcipher-amalgamation openssl-build WhatsSIP.exe

The SQLCipher archive is the pinned upstream source listed in the Dockerfile. The bundle also includes the generated amalgamation used to compile the Windows package.

## First install and verification

Interactive setup preselects the PC’s private IPv4 address. On a fresh install, enter the private IPv4 address of your SIP phone or PBX. Create the administrator password in the Dashboard when prompted. Existing installations keep their linked accounts, credentials and network configuration. Open the Dashboard shortcut and expand **Set up a SIP device** for the active registrar address and port.

When testing on Windows, check clean install, repair, remove-and-keep-data, SIP device registration and two-way audio, and an HTTP backup and restore. On a Private network profile, verify the SIP and UDP media allow rules are scoped to the chosen device, local address and installed executable. On a loopback-only install, check that setup does not create inbound firewall exceptions. The Windows Firewall service applies the updated port and device rules before the SIP listener opens. Use **Set up a SIP device** to change the PC address, default device or additional device addresses. Then select the device under the relevant WhatsApp account’s SIP settings.
