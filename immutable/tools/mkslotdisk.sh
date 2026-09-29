#!/bin/bash
# Development only: builds a disk image in build/ with d77void Immutable
# installed from an ISO, to boot in QEMU. Does what Calamares will do:
# partitions (ESP + d77 ext4), runs d77-install-slot, then creates a user
# inside the composed root. Only ever writes to a file under build/.
#
# Usage: sudo immutable/tools/mkslotdisk.sh <iso> [size, default 24G]
# Test user: d77 / d77 (wheel, sudo).

set -eu

ISO=$(readlink -f "${1:?usage: $0 <iso> [size]}")
SIZE=${2:-24G}
REPO=$(cd "$(dirname "$0")/../.." && pwd -P)
DISK="$REPO/build/slotdisk.raw"
WORK="$REPO/build/slotdisk.mnt"
INSTALL="$REPO/immutable/d77-install-slot"
GROUPS_WANTED="users lp video network storage wheel audio power log optical scanner kvm input dbus _flatpak"

[ "$(id -u)" -eq 0 ] || { echo "must be run as root" >&2; exit 1; }
[ -f "$ISO" ] || { echo "no ISO at $ISO" >&2; exit 1; }
[ -d "$REPO/build" ] || { echo "no build/ directory, run mkd77.sh once first" >&2; exit 1; }

LOOP=
cleanup() {
	set +e
	for m in "$WORK/root/proc" "$WORK/root/sys" "$WORK/root/dev"; do
		mountpoint -q "$m" && umount -R "$m"
	done
	mountpoint -q "$WORK/root" && "$INSTALL" umount-root --root "$WORK/root"
	for m in "$WORK/esp" "$WORK/d77" "$WORK/iso"; do
		mountpoint -q "$m" && umount "$m"
	done
	[ -n "$LOOP" ] && losetup -d "$LOOP"
}
trap cleanup EXIT

rm -f "$DISK"
truncate -s "$SIZE" "$DISK"
sgdisk -Z -n1:0:+512M -t1:ef00 -c1:ESP -n2:0:0 -t2:8300 -c2:d77 "$DISK" >/dev/null
LOOP=$(losetup -fP --show "$DISK")
mkfs.vfat -F32 -n ESP "${LOOP}p1" >/dev/null
mkfs.ext4 -q -L d77 "${LOOP}p2"

mkdir -p "$WORK/iso" "$WORK/esp" "$WORK/d77" "$WORK/root"
mount -o loop,ro "$ISO" "$WORK/iso"
mount "${LOOP}p1" "$WORK/esp"
mount "${LOOP}p2" "$WORK/d77"

"$INSTALL" install --image "$WORK/iso/LiveOS/squashfs.img" --esp "$WORK/esp" --target "$WORK/d77"

"$INSTALL" mount-root --target "$WORK/d77" --root "$WORK/root"
mount -t proc proc "$WORK/root/proc"
mount --rbind /sys "$WORK/root/sys"
mount --rbind /dev "$WORK/root/dev"

groups=
for g in $GROUPS_WANTED; do
	chroot "$WORK/root" getent group "$g" >/dev/null && groups="$groups${groups:+,}$g"
done
chroot "$WORK/root" useradd -m -s /bin/bash -G "$groups" d77
# Without --crypt-method, chpasswd goes through PAM and in a chroot leaves
# the password unset while still exiting 0.
echo "d77:d77" | chroot "$WORK/root" chpasswd --crypt-method SHA512
echo "%wheel ALL=(ALL:ALL) ALL" > "$WORK/root/etc/sudoers.d/10-wheel"
chmod 440 "$WORK/root/etc/sudoers.d/10-wheel"
echo d77void > "$WORK/root/etc/hostname"

[ -n "${SUDO_USER:-}" ] && chown "$SUDO_USER:" "$DISK"
echo "Disk ready: $DISK (user d77/d77, groups $groups)"
