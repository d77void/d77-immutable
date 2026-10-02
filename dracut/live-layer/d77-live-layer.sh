#!/bin/sh

command -v getargbool > /dev/null || . /lib/dracut-lib.sh

layer=/run/initramfs/live/LiveOS/live-layer.sqfs
[ -f "$layer" ] || return 0
[ -e /run/rootfsbase ] || die "d77 live layer: base root is unavailable"

mkdir -p /run/d77-base /run/d77-live-layer
mount --move /run/rootfsbase /run/d77-base ||
    die "d77 live layer: cannot preserve the installable base"

# RAM mode must release the boot medium. Keep the extra layer in RAM beside
# dmsquash-live's copy of the base image before attaching its loop device.
if getargbool 0 rd.live.ram; then
    cp "$layer" /run/initramfs/d77-live-layer.sqfs ||
        die "d77 live layer: cannot copy the layer to RAM"
    layer=/run/initramfs/d77-live-layer.sqfs
fi

loopdev=$(losetup -f --show -r "$layer") ||
    die "d77 live layer: cannot allocate a loop device"
mount -t squashfs -o ro "$loopdev" /run/d77-live-layer ||
    die "d77 live layer: cannot mount live-layer.sqfs"

# Present the package layer and the installable base as one read-only lower.
# Dracut then adds its normal temporary writable overlay on top of this mount.
mount -t overlay d77-live-base -o ro,lowerdir=/run/d77-live-layer:/run/d77-base \
    /run/rootfsbase || die "d77 live layer: cannot compose the live root"
