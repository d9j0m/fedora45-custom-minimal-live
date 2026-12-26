#!/bin/bash
# Runs in the image chroot after packages are installed.
set -euxo pipefail

printf 'live\n' > /etc/hostname
printf 'LANG=C.UTF-8\n' > /etc/locale.conf
ln -sfn /usr/share/zoneinfo/UTC /etc/localtime

# Live shell: root on the consoles, no password prompt.
# The password in config.xml exists only because the schema requires one.
passwd -d root
usermod -s /bin/bash root

systemctl set-default multi-user.target
systemctl mask systemd-firstboot.service
systemctl enable NetworkManager.service
# core installs openssh-server. Root has an empty password, so sshd stays off.
systemctl disable sshd.service 2>/dev/null || true

install -d /etc/systemd/system/getty@tty1.service.d
cat > /etc/systemd/system/getty@tty1.service.d/autologin.conf << 'EOF'
[Service]
ExecStart=
ExecStart=-/sbin/agetty --autologin root --noclear %I $TERM
EOF

install -d /etc/systemd/system/serial-getty@ttyS0.service.d
cat > /etc/systemd/system/serial-getty@ttyS0.service.d/autologin.conf << 'EOF'
[Service]
ExecStart=
ExecStart=-/sbin/agetty --autologin root --keep-baud 115200,57600,38400,9600 %I $TERM
EOF

# Fedora 45 starts kmscon on the screen, not getty@tty1. kmscon runs
# /bin/login -p unless told otherwise, so the laptop shows a login prompt
# while the serial console autologins. The getty drop-in above is only
# the fallback if kmscon fails.
install -d /etc/systemd/system/kmsconvt@.service.d
cat > /etc/systemd/system/kmsconvt@.service.d/autologin.conf << 'EOF'
[Service]
ExecStart=
ExecStart=kmscon --vt=%I --no-switchvt --login -- /bin/login -p -f root
EOF

# akmods defaults to the builder's uname -r. Build wl for the kernel
# that was installed into this image. Kiwi removes akmod-wl afterwards.
kvers=$(rpm -q kernel-core --qf '%{version}-%{release}.%{arch}\n')
for kver in $kvers; do
    /usr/sbin/akmods --force --kernel "$kver"
    if ! find "/lib/modules/${kver}" -name 'wl.ko*' | grep -q .; then
        echo "wl.ko missing for ${kver}" >&2
        exit 1
    fi
done

# The STA package blacklists brcmfmac, brcmsmac, and b43. Those drivers
# cover chips wl does not. wl still autoloads for ids only it claims.
cat > /usr/lib/modprobe.d/broadcom-wl-blacklist.conf << 'EOF'
# In-tree Broadcom drivers stay enabled.
# wl is installed for the STA chips those drivers do not support.
# To force wl for this boot:
#   modprobe -r brcmfmac brcmsmac b43 b43legacy bcma ssb
#   modprobe wl
EOF

# BCM4360 (14e4:43a0), the 2015 MacBook Air wifi chip, is claimed by bcma.
# bcma does not run that chip. wl does. Hand this ID to wl and leave every
# other Broadcom chip on the in-tree driver.
install -d /usr/lib/udev
cat > /usr/lib/udev/bcm4360-wl.sh << 'EOF'
#!/bin/bash
dev=$1
/sbin/modprobe wl || exit 0
sys=/sys/bus/pci/devices/$dev
if [[ -e $sys/driver ]]; then
    drv=$(basename "$(readlink "$sys/driver")")
    if [[ $drv != wl ]]; then
        echo "$dev" > "$sys/driver/unbind"
    fi
fi
if [[ ! -e /sys/bus/pci/drivers/wl/$dev ]]; then
    echo wl > "$sys/driver_override"
    echo "$dev" > /sys/bus/pci/drivers/wl/bind
fi
EOF
chmod 755 /usr/lib/udev/bcm4360-wl.sh
cat > /usr/lib/udev/rules.d/90-bcm4360-wl.rules << 'EOF'
ACTION=="add", SUBSYSTEM=="pci", ATTR{vendor}=="0x14e4", ATTR{device}=="0x43a0", RUN+="/usr/lib/udev/bcm4360-wl.sh %k"
EOF

if [[ -f /etc/selinux/config ]]; then
    sed -i 's/^SELINUX=.*/SELINUX=enforcing/' /etc/selinux/config
    sed -i 's/^SELINUXTYPE=.*/SELINUXTYPE=targeted/' /etc/selinux/config
fi

rm -f /etc/machine-id
touch /etc/machine-id

# systemctl edit tries SYSTEMD_EDITOR, then EDITOR, then the editor
# command, then nano. nano-default-editor sets EDITOR when it is empty,
# so this assignment has to win.
printf '%s\n' 'EDITOR=/usr/bin/vim' 'SYSTEMD_EDITOR=/usr/bin/vim' >> /etc/environment
cat > /etc/profile.d/zz-editor.sh << 'EOF'
export EDITOR=/usr/bin/vim
export SYSTEMD_EDITOR=/usr/bin/vim
EOF

# Authorize Thunderbolt devices as they appear. bolt itself only
# auto-authorizes when the firmware enables IOMMU protection.
install -d /etc/udev/rules.d
cat > /etc/udev/rules.d/90-thunderbolt-authorize.rules << 'EOF'
ACTION=="add", SUBSYSTEM=="thunderbolt", ATTR{authorized}=="0", ATTR{authorized}="1"
EOF

printf '%s\n\n' 'Fedora 45 custom live' > /etc/issue
printf '%s\n' 'Fedora 45 custom live shell.' > /etc/motd

# image/root overlays b43 firmware cut from Broadcom driver 5.100.138.
# b43-openfwwf does not ship ucode15, which LP-PHY cards need.
if command -v restorecon >/dev/null 2>&1; then
    restorecon -RF \
        /etc/hostname /etc/locale.conf /etc/issue /etc/motd \
        /etc/selinux/config /etc/machine-id \
        /etc/systemd/system/getty@tty1.service.d \
        /etc/systemd/system/serial-getty@ttyS0.service.d \
        /etc/systemd/system/kmsconvt@.service.d \
        /usr/lib/modprobe.d/broadcom-wl-blacklist.conf \
        /usr/lib/udev/bcm4360-wl.sh \
        /usr/lib/udev/rules.d/90-bcm4360-wl.rules \
        /usr/lib/firmware/b43 \
        /etc/environment /etc/profile.d/zz-editor.sh \
        /etc/udev/rules.d/90-thunderbolt-authorize.rules \
        /lib/modules || true
fi
