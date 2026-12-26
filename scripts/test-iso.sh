#!/bin/bash
# Boot the ISO under KVM and require a root bash prompt with no installer.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
iso="$root/out/fedora-live-x86_64.iso"
log="$root/out/logs/serial.log"
port=4455

if [[ ! -f "$iso" ]]; then
    echo "Missing $iso" >&2
    exit 1
fi

if ! grep -a -q 'menuentry "Fedora 45 Minimal Live"' "$iso"; then
    echo "GRUB menu entry is not Fedora 45 Minimal Live" >&2
    exit 1
fi

podman rm -f fedora-live-test >/dev/null 2>&1 || true
mkdir -p "$root/out/logs"
: > "$log"

podman run --rm --name fedora-live-test \
    --device /dev/kvm \
    --security-opt label=disable \
    -p "127.0.0.1:${port}:${port}" \
    -v "$iso":/iso/fedora-live-x86_64.iso:ro \
    fedora-live-builder:45 \
    qemu-system-x86_64 \
        -enable-kvm \
        -cpu host \
        -machine pc \
        -m 3072 \
        -smp 2 \
        -cdrom /iso/fedora-live-x86_64.iso \
        -boot order=d \
        -display none \
        -vga none \
        -nic user,model=virtio-net-pci \
        -serial "tcp:0.0.0.0:${port},server,nowait" \
        -monitor none &
qpid=$!

cleanup() {
    podman rm -f fedora-live-test >/dev/null 2>&1 || true
    wait "$qpid" 2>/dev/null || true
}
trap cleanup EXIT

python3 - "$port" "$log" << 'PY'
import re, socket, sys, time

port = int(sys.argv[1])
log_path = sys.argv[2]
deadline = time.time() + 12 * 60
sock = None
while time.time() < deadline:
    try:
        sock = socket.create_connection(("127.0.0.1", port), timeout=2)
        break
    except OSError:
        time.sleep(0.5)
if sock is None:
    sys.stderr.write("serial port never opened\n")
    sys.exit(1)

sock.settimeout(1)
buf = b""
sent_for = 0
cmd = (
    "echo MARKER=live-shell; "
    "echo SHELL=$SHELL; "
    "echo ENFORCE=$(cat /sys/fs/selinux/enforce 2>/dev/null || echo missing); "
    "echo TARGET=$(systemctl get-default); "
    "echo INSTALLER=$(ps -eo comm= | grep -E '^(anaconda|liveinst)$' || true); "
    "echo HOST=$(cat /etc/hostname); "
    "echo VI=$(type -P vi || true); "
    "echo VIM=$(type -P vim || true); "
    "for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do ip -4 -o addr show scope global | grep -q . && break; sleep 1; done; "
    "echo DHCP=$(ip -4 -o addr show scope global | awk '{print $4; exit}'); "
    "echo WL=$(find /lib/modules -name 'wl.ko*' -print -quit); "
    "echo PING=$(type -P ping || true); "
    "echo TRACEROUTE=$(type -P traceroute || true); "
    "echo ARP=$(type -P arp || true); "
    "echo NSLOOKUP=$(type -P nslookup || true); "
    "echo HOSTBIN=$(type -P host || true); "
    "echo NMTUI=$(type -P nmtui || true); "
    "echo IW=$(type -P iw || true); "
    "echo DMIDECODE=$(type -P dmidecode || true); "
    "echo HTOP=$(type -P htop || true); "
    "echo GIT=$(type -P git || true); "
    "echo WPA=$(type -P wpa_supplicant || true); "
    "echo UCODE15=$(find /usr/lib/firmware/b43 /lib/firmware/b43 -name ucode15.fw -print -quit 2>/dev/null || true); "
    "echo FASTFETCH=$(type -P fastfetch || true); "
    "echo BTOP=$(type -P btop || true); "
    "echo BOLT=$(type -P boltctl || true); "
    "echo EDITOR=$EDITOR; "
    "echo SYSTEMD_EDITOR=$SYSTEMD_EDITOR; "
    "echo TB=$(find /lib/modules -name 'thunderbolt.ko*' -print -quit); "
    "echo TG3=$(find /lib/modules -name 'tg3.ko*' -print -quit); "
    "echo TG3FW=$(find /usr/lib/firmware/tigon -name 'tg3.bin*' -print -quit); "
    "echo TURKS=$(find /usr/lib/firmware/radeon -name 'TURKS_pfp.bin*' -print -quit); "
    "echo MAN=$(man -w ls || true); "
    "echo BCM4360=$(grep -qx 'blacklist bcma' /usr/lib/modprobe.d/bcm4360.conf && ! grep -q '^blacklist b43' /usr/lib/modprobe.d/bcm4360.conf /usr/lib/modprobe.d/broadcom-wl-blacklist.conf && test ! -e /usr/lib/udev/bcm4360-wl.sh && echo yes); "
    "echo KMS=$(systemctl show -P ExecStart kmsconvt@tty1.service); "
    "cat /etc/os-release\n"
).encode()

with open(log_path, "wb") as log:
    while time.time() < deadline:
        try:
            data = sock.recv(8192)
        except socket.timeout:
            data = b""
        except OSError:
            break
        if data:
            log.write(data)
            log.flush()
            buf += data
        text = buf.decode("utf-8", "replace")
        prompts = text.count("root@live")
        if prompts > sent_for and "MARKER=live-shell" not in text:
            sock.sendall(cmd)
            sent_for = prompts
        if "MARKER=live-shell" in text and "ID=fedora" in text.split("MARKER=live-shell", 1)[1]:
            tail = text.split("MARKER=live-shell", 1)[1]
            ok = (
                "SHELL=/bin/bash" in tail
                and "ENFORCE=1" in tail
                and "TARGET=multi-user.target" in tail
                and "INSTALLER=" in tail
                and "INSTALLER=anaconda" not in tail
                and "INSTALLER=liveinst" not in tail
                and "HOST=live" in tail
                and re.search(r"VI=/\S+/vi(?:\s|$)", tail)
                and re.search(r"VIM=/\S+/vim(?:\s|$)", tail)
                and re.search(r"DHCP=\d+\.\d+\.\d+\.\d+", tail)
                and re.search(r"WL=/lib/modules/\S+/wl\.ko\S*", tail)
                and re.search(r"PING=/\S+/ping(?:\s|$)", tail)
                and re.search(r"TRACEROUTE=/\S+/traceroute(?:\s|$)", tail)
                and re.search(r"ARP=/\S+/arp(?:\s|$)", tail)
                and re.search(r"NSLOOKUP=/\S+/nslookup(?:\s|$)", tail)
                and re.search(r"HOSTBIN=/\S+/host(?:\s|$)", tail)
                and re.search(r"NMTUI=/\S+/nmtui(?:\s|$)", tail)
                and re.search(r"IW=/\S+/iw(?:\s|$)", tail)
                and re.search(r"DMIDECODE=/\S+/dmidecode(?:\s|$)", tail)
                and re.search(r"HTOP=/\S+/htop(?:\s|$)", tail)
                and re.search(r"GIT=/\S+/git(?:\s|$)", tail)
                and re.search(r"WPA=/\S+/wpa_supplicant(?:\s|$)", tail)
                and re.search(r"UCODE15=/(usr/lib|lib)/firmware/b43/ucode15\.fw(?:\s|$)", tail)
                and re.search(r"FASTFETCH=/\S+/fastfetch(?:\s|$)", tail)
                and re.search(r"BTOP=/\S+/btop(?:\s|$)", tail)
                and re.search(r"BOLT=/\S+/boltctl(?:\s|$)", tail)
                and re.search(r"EDITOR=/usr/bin/vim(?:\s|$)", tail)
                and re.search(r"SYSTEMD_EDITOR=/usr/bin/vim(?:\s|$)", tail)
                and re.search(r"TB=/lib/modules/\S+/thunderbolt\.ko\S*", tail)
                and re.search(r"TG3=/lib/modules/\S+/tg3\.ko\S*", tail)
                and re.search(r"TG3FW=/usr/lib/firmware/tigon/tg3\.bin\S*", tail)
                and re.search(r"TURKS=/usr/lib/firmware/radeon/TURKS_pfp\.bin\S*", tail)
                and re.search(r"MAN=/usr/share/man/man1/ls\.1\S*", tail)
                and "BCM4360=yes" in tail
                and "login -p -f root" in tail
                and "Fedora" in tail
            )
            sys.stdout.write(tail[:2000])
            sys.exit(0 if ok else 2)
        if not data:
            time.sleep(0.2)

sys.stderr.write("timed out waiting for the live shell\n")
sys.stderr.write(buf[-4000:].decode("utf-8", "replace"))
sys.exit(1)
PY
