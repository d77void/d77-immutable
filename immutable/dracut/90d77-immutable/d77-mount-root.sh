#!/bin/sh
# Composes the root from the image in the booted slot:
#   /             overlay of the image with a tmpfs upper: writable, reset
#                 every boot (runit remounts / read-write and needs it)
#   /usr          read-only bind of the image
#   /etc, /var    overlays of the image with persistent uppers in /state
#   /var/db/xbps  read-only bind of the image, so the pkgdb always matches it
#   /home, /root  binds from the d77 partition
# d77.pristine keeps the /etc and /var uppers in tmpfs: a factory-state
# boot that leaves the persistent state untouched. User accounts and sudo
# rules are carried over, or nobody could log in to fix anything.
# The partition stays mounted at /run/d77/disk after switch_root.

[ -e /tmp/d77.dev ] || return 0
. /lib/d77-etc-lib.sh
findmnt --mountpoint "$NEWROOT" >/dev/null 2>&1 && return 0

dev=$(cat /tmp/d77.dev)
slot=$(getarg d77.slot=)
[ -n "$slot" ] || slot=A
d77=/run/d77

mkdir -p "$d77/disk" "$d77/base" "$d77/tmp"

e2fsck -p "$dev"
[ $? -ge 4 ] && die "d77: $dev has filesystem errors e2fsck can't fix, run it by hand"
mount -t ext4 -o rw,noatime "$dev" "$d77/disk" || die "d77: cannot mount $dev"

image="$d77/disk/slots/$slot/root.sqfs"
[ -f "$image" ] || die "d77: no image in slot $slot ($image)"
loopdev=$(losetup -f --show -r "$image") || die "d77: cannot attach $image"
mount -t squashfs -o ro "$loopdev" "$d77/base" || die "d77: cannot mount $image"

mount -t tmpfs -o mode=0755 d77-tmp "$d77/tmp"
mkdir -p "$d77/tmp/root/upper" "$d77/tmp/root/work"
mount -t overlay d77_root \
    -o "lowerdir=$d77/base,upperdir=$d77/tmp/root/upper,workdir=$d77/tmp/root/work" \
    "$NEWROOT" || die "d77: cannot mount the root overlay"

mount --bind "$d77/base/usr" "$NEWROOT/usr"
mount -o remount,bind,ro "$NEWROOT/usr"

if getargbool 0 d77.pristine; then
    info "d77: pristine boot, changes to /etc and /var won't be kept"
    state="$d77/tmp/state"
    mkdir -p "$state/etc/upper"
    for f in passwd group shadow gshadow subuid subgid sudoers.d; do
        [ -e "$d77/disk/state/etc/upper/$f" ] &&
            cp -a "$d77/disk/state/etc/upper/$f" "$state/etc/upper/"
    done
else
    state="$d77/disk/state"
fi

# Before the /etc overlay is mounted: drop copies identical to the image's,
# so a new image's changes to files the user never touched show through.
# Not in a pristine boot, whose upper is a throwaway tmpfs.
getargbool 0 d77.pristine || d77_etc_dedup "$state/etc/upper" "$d77/base/etc"
getargbool 0 d77.pristine || d77_etc_drop_supervise "$state/etc/upper" "$d77/base/etc"

for dir in etc var; do
    mkdir -p "$state/$dir/upper" "$state/$dir/work"
    mount -t overlay "d77_$dir" \
        -o "lowerdir=$d77/base/$dir,upperdir=$state/$dir/upper,workdir=$state/$dir/work" \
        "$NEWROOT/$dir" || die "d77: cannot mount the /$dir overlay"
done

# System accounts and groups a new image brings, added by name to the
# persistent passwd/group/shadow/gshadow through the mounted overlay.
d77_merge_accounts "$d77/base/etc" "$NEWROOT/etc" "$state/etc/upper"

mount --bind "$d77/base/var/db/xbps" "$NEWROOT/var/db/xbps"
mount -o remount,bind,ro "$NEWROOT/var/db/xbps"

[ -d "$state/root" ] || cp -a "$d77/base/root" "$state/root"
mount --bind "$state/root" "$NEWROOT/root"
mkdir -p "$d77/disk/home"
mount --bind "$d77/disk/home" "$NEWROOT/home"

# The root overlay is recreated on every boot. Ensure the ESP mount point
# exists before runit's mount-all step reads the installed fstab.
mkdir -p "$NEWROOT/boot/efi"

# BIOS GRUB keeps its configuration and grubenv on the ext4 storage disk.
# UEFI keeps them on the ESP, mounted by the installed /etc/fstab.
if [ -d "$d77/disk/boot/grub" ]; then
    mount --bind "$d77/disk/boot" "$NEWROOT/boot" || die "d77: cannot mount BIOS /boot"
fi

# The image carries the machine-id generated when it was built; give each
# system its own, kept in the /var upper from then on.
if [ ! -s "$state/var/upper/lib/dbus/machine-id" ]; then
    mkdir -p "$NEWROOT/var/lib/dbus"
    tr -d '-' < /proc/sys/kernel/random/uuid > "$NEWROOT/var/lib/dbus/machine-id"
fi
