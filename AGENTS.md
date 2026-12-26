# Notes for the next build

This file is for the next person or agent who changes the image, including on a rebuilt host. The README is the build guide. These are the choices that look wrong and are not.

## After a host rebuild

- Install Podman. The account that builds must be allowed to use `/dev/kvm`. Rootless Podman cannot loop-mount, so do not replace the boxbuild with a local kiwi and a loop device.
- `cache/` and `out/` are not in git. The first build fills them. Do not commit either, and do not commit `image/root/`.
- Do not put a personal product name back into this image. A separate install-script repository exists and is not this project.

## Build

The only build entry point is `scripts/build-iso.sh`. It cuts the b43 firmware, then runs:

```text
podman run ... boxbuild:latest system boxbuild --box fedora --box-smp-cpus 2 kiwi --description /desc --target-dir /result
```

The word `kiwi` separates boxbuild options from the inner kiwi command. Do not write `--` there. Do not pass `--box-memory`. Do not use `boxbuild --container`.

The image `name` is `fedora-live`, so the ISO is `fedora-live.x86_64-*.iso`. `displayname` is the GRUB title and is copied through unchanged. The volume id `F45-LIVE` has to stay within the 32-character ISO9660 limit.

Do not add a `<locale>` element. The schema rejects `C.UTF-8`. `config.sh` writes `/etc/locale.conf`.

`patternType="plusRecommended"` on the image package list is required. `onlyRequired` drops the default packages in each group and drops hardware-support entirely, because that group has no mandatory packages. The bootstrap list stays `onlyRequired`. Kiwi has no pattern type that installs group defaults without weak dependencies.

`rpm-check-signatures` stays false. The RPM Fusion packages fail the build when signature checking is on.

`rpm-excludedocs` stays false. Setting it true drops man pages, because rpm treats them as documentation. `man-db` and `man-pages` already come from the package groups.

`wpa_supplicant` is listed on purpose. `NetworkManager-wifi` can pull in `iwd` instead, and this image uses NetworkManager with `wpa_supplicant`.

`akmod-wl` compiles `wl.ko` for the kernel inside the image. The uninstall section then removes the compiler. `config.sh` fails the build if `wl.ko*` is missing. The file `broadcom-wl` installs as a blacklist is overwritten so `brcmfmac`, `brcmsmac`, and `b43` stay available. `wl` is unsigned and does not load when UEFI Secure Boot is on. `dracut-config-generic` stays an explicit package.

BCM4360 (`14e4:43a0`, the 2015 MacBook Air) is not a missing package. `broadcom-wl` is already installed. The kernel's `bcma` driver claims that PCI ID and does not run the radio. `/usr/lib/modprobe.d/bcm4360.conf` contains `blacklist bcma` so `wl` binds at probe time. Do not put back a udev helper that unbinds `bcma` and binds `wl`. That panics the Air before the shell starts. Do not blacklist `b43` or `ssb`. The Dell BCM4312 needs them. Blacklisting `bcma` also keeps `brcmsmac` off chips that use `bcma` as their bus, including a 2012 MacBook Pro BCM4331. `wl` claims that ID too.

`b43-fwcutter -w` must be given `usr/lib/firmware`, not `usr/lib/firmware/b43`. The tool creates the `b43` directory itself. A wrong `-w` produces `b43/b43/`. The files that matter are `ucode15.fw` (35512 bytes), `lp0initvals15.fw`, and `lp0bsinitvals15.fw`. Fedora does not ship them. Do not vendor the tarball or the extracted files.

## Runtime choices

Fedora 45 starts `kmsconvt@tty1` on the screen. That unit conflicts with `getty@tty1`. Screen autologin is the kmscon drop-in (`/bin/login -p -f root`). The getty drop-in runs only if kmscon fails. A serial-console test never shows the laptop screen. It checks `systemctl show` for that login command.

`systemctl edit` reads `SYSTEMD_EDITOR`, then `EDITOR`, then tries `nano`. `/etc/environment` and `/etc/profile.d/zz-editor.sh` both set vim. The `zz-` prefix sorts after `nano-default-editor.sh`, and that script sets `EDITOR` only when it is empty.

`bolt.service` has no `[Install]` section. Do not enable it. Its own udev rule starts it. `90-thunderbolt-authorize.rules` writes `authorized=1` because bolt auto-authorizes a device only when the firmware reports IOMMU protection. Do not add `boltd.conf`. A controller in secure mode can still refuse the device. `thunderbolt-net` is IP over Thunderbolt. The Apple Gigabit adapter is a `tg3` NIC behind the Thunderbolt port.

`sshd` stays disabled because root has an empty password. Do not mask it. NetworkManager is enabled. Do not enable `NetworkManager-wait-online`. `plymouth.enable=0` stays on the kernel command line even though `@core` installs plymouth.

## Test

`scripts/test-iso.sh` is the acceptance check. Do not loosen it. The guest command is inside a Python string, so an awk field such as `$4` must stay literal. The script exits 0 only when every marker matches. The text it prints is only the first 2000 characters of that output.

Wait for `ID=fedora` before judging the result. `NAME=` can arrive split across a read, so `Fedora` may not be in the buffer yet. Use `type -P` rather than `command -v`. The host lookup is `HOSTBIN` so it does not collide with the hostname marker. The QEMU image `fedora-live-builder:45` is only the test runner, built from the Containerfile. An old `out/logs/kiwi-build.exit` of 0 belongs to the previous build. Compare its modification time with the start of the new one.

## Leave out

Do not add packages that were not asked for. `kernel-modules-extra` was inspected and left out: on Fedora 45 it is joysticks, floppy, and cluster filesystems, not more network drivers. Do not describe this image as a Fedora Spin.
