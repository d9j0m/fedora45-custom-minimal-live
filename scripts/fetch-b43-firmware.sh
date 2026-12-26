#!/bin/bash
# Cut classic b43 firmware into image/root before kiwi copies that overlay.
#
# Fedora and RPM Fusion do not ship b43/ucode15.fw. b43-openfwwf does not
# either. The bytes come from Broadcom's proprietary driver 5.100.138
# (firmware 666.2), via the OpenWrt source tarball. They are not stored in
# git. LP-PHY cards such as the BCM4312 need ucode15.fw plus the lp0 initvals.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
url="https://sources.openwrt.org/broadcom-wl-5.100.138.tar.bz2"
sum="f1e7067aac5b62b67b8b6e4c517990277804339ac16065eb13c731ff909ae46f"
cache="$root/cache/broadcom-wl-5.100.138.tar.bz2"
# b43-fwcutter creates the b43/ directory under the directory given to -w.
firmware="$root/image/root/usr/lib/firmware"
dest="$firmware/b43"

if [[ -f "$dest/ucode15.fw" && -f "$dest/lp0initvals15.fw" && -f "$dest/lp0bsinitvals15.fw" ]]; then
    exit 0
fi

mkdir -p "$root/cache" "$firmware"

podman run --rm \
    --security-opt label=disable \
    -v "$root/cache":/cache \
    -v "$firmware":/out \
    fedora:45 \
    bash -c "
        set -euo pipefail
        dnf install -y b43-fwcutter bzip2
        if ! echo '$sum  /cache/broadcom-wl-5.100.138.tar.bz2' | sha256sum -c -; then
            curl -fL --retry 3 -o /cache/broadcom-wl-5.100.138.tar.bz2.partial '$url'
            mv /cache/broadcom-wl-5.100.138.tar.bz2.partial /cache/broadcom-wl-5.100.138.tar.bz2
            echo '$sum  /cache/broadcom-wl-5.100.138.tar.bz2' | sha256sum -c -
        fi
        rm -rf /tmp/b43cut /out/b43
        mkdir -p /tmp/b43cut
        tar -xjf /cache/broadcom-wl-5.100.138.tar.bz2 -C /tmp/b43cut broadcom-wl-5.100.138/linux/wl_apsta.o
        b43-fwcutter -w /out /tmp/b43cut/broadcom-wl-5.100.138/linux/wl_apsta.o
    "

test -f "$dest/ucode15.fw"
test -f "$dest/lp0initvals15.fw"
test -f "$dest/lp0bsinitvals15.fw"
echo "b43 firmware ready in $dest"
