FROM fedora:45

# QEMU for booting the finished ISO. The ISO itself is built by kiwi-ng
# in a KVM box, not from this image.
RUN dnf install -y --setopt=install_weak_deps=False \
        qemu-kvm \
        qemu-img \
    && dnf clean all
