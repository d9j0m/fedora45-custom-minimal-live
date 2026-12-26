# Fedora 45 Minimal Live

A [kiwi-ng](https://osinside.github.io/kiwi/) description for a Fedora 45 live ISO that boots to a root bash prompt. There is no installer. This is not a Fedora Project image and not a Fedora Spin. Build choices that are easy to undo by mistake are in [AGENTS.md](AGENTS.md).

The GRUB menu reads **Fedora 45 Minimal Live**. The hostname is `live`. Root has no password and is logged in on the screen and on the serial console. `sshd` stays off because that password is empty. SELinux is enforcing. Man pages are installed, so `man` works.

## What another Linux host needs

- Podman, and permission to use `/dev/kvm`
- About 10 GB of free disk
- Network access to Fedora, RPM Fusion, `registry.opensuse.org`, and `sources.openwrt.org`

The host does not need kiwi, Fedora, or `b43-fwcutter` installed. The build runs kiwi inside the upstream boxbuild image, and the firmware step uses a `fedora:45` container.

## Build

```bash
./scripts/build-iso.sh
```

That downloads and checks Broadcom driver `5.100.138` (sha256 `f1e7067aac5b62b67b8b6e4c517990277804339ac16065eb13c731ff909ae46f`), cuts `b43` firmware into `image/root/` (gitignored), then runs kiwi. The ISO is `out/fedora-live-x86_64.iso`. The first build pulls the box image and the package set and takes roughly 20 minutes. Later builds reuse `cache/`.

`b43/ucode15.fw` is proprietary Broadcom firmware. It is not in this repository. LP-PHY cards such as the BCM4312 need it, and Fedora does not ship it. RPM signature checks are disabled in the kiwi description so the third-party RPM Fusion packages install during the image build.

## Boot test

```bash
podman build -t fedora-live-builder:45 -f Containerfile .
./scripts/test-iso.sh
```

The test boots the ISO on a serial console and requires a root bash prompt, SELinux enforcing, DHCP, and the expected tools and firmware. It exits 0 only when all of those match.

To watch the console yourself:

```bash
podman run --rm -it --device /dev/kvm --security-opt label=disable \
  -v "$PWD/out/fedora-live-x86_64.iso":/iso/fedora-live.iso:ro \
  fedora-live-builder:45 \
  qemu-system-x86_64 -enable-kvm -cpu host -machine pc -m 3072 -smp 2 \
  -cdrom /iso/fedora-live.iso -boot order=d -nographic \
  -nic user,model=virtio-net-pci
```

Leave QEMU with Ctrl-a, then x.

Write the ISO to a USB disk with `dd` to boot real hardware. The image is BIOS and UEFI. Wi-Fi still needs an SSID after the firmware loads. `broadcom-wl` is built for the image kernel and the compiler is removed. In-tree Broadcom drivers stay enabled, except `bcma`. The 2015 MacBook Air wireless chip is a Broadcom BCM4360 (`14e4:43a0`). No extra package covers it. `bcma` claims that ID and does not run the radio. Taking the device away from `bcma` after it has bound panics that machine, so `bcma` is blacklisted and `wl` binds when the card is probed. `b43` stays available for the BCM4312. A chip that uses `bcma` as its bus, such as a 2012 MacBook Pro BCM4331, also gets `wl`. The `wl` module is unsigned, so it does not load when UEFI Secure Boot is on.
