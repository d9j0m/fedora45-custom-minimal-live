#!/bin/bash
# Build the Fedora 45 Minimal Live ISO with kiwi-ng.
#
# kiwi-ng runs inside a KVM box (the upstream "fedora" box). The box is a
# build sandbox. The host does not need kiwi installed. The ISO contents
# come only from image/config.xml plus the b43 firmware overlay.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
logs="$root/out/logs"
result="$root/out/kiwi"
runtime="registry.opensuse.org/virtualization/appliances/selfcontained/runtime/images/boxbuild:latest"
log="$logs/kiwi-build.log"

"$root/scripts/fetch-b43-firmware.sh"

mkdir -p "$logs" "$root/cache/kiwi-boxes"
rm -rf "$result"
mkdir -p "$result"
: > "$log"
echo $$ > "$logs/kiwi-build.pid"

set +e
{
    echo "kiwi boxbuild start $(date -Is)"
    stdbuf -oL -eL podman run --rm \
        --name fedora-live-build \
        --device /dev/kvm \
        --security-opt label=disable \
        -e KIWI_BOXED_CACHE_DIR=/boxes \
        -v "$root/image":/desc:ro \
        -v "$result":/result \
        -v "$root/cache/kiwi-boxes":/boxes \
        "$runtime" \
        system boxbuild \
            --box fedora \
            --box-smp-cpus 2 \
            kiwi \
            --description /desc \
            --target-dir /result
} 2>&1 | tee -a "$log"
ec=${PIPESTATUS[0]}
set -e
echo "$ec" > "$logs/kiwi-build.exit"
echo "kiwi boxbuild exit $ec $(date -Is)" | tee -a "$log"

iso=$(find "$result" -maxdepth 1 -type f -name 'fedora-live.x86_64-*.iso' | head -1)
if [[ "$ec" != 0 || -z "$iso" ]]; then
    echo "kiwi build failed (exit $ec)" >&2
    exit 1
fi
cp -f "$iso" "$root/out/fedora-live-x86_64.iso"
sha256sum "$root/out/fedora-live-x86_64.iso" | tee "$root/out/fedora-live-x86_64.iso.sha256" | tee -a "$log"
if [[ -f "${iso%.iso}.packages" ]]; then
    cp -f "${iso%.iso}.packages" "$root/out/fedora-live.packages"
    echo "packages $(wc -l < "$root/out/fedora-live.packages")" | tee -a "$log"
fi
