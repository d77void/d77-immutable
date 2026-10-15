#!/bin/bash
# Development only: installs d77void Immutable from an ISO onto a disk image
# in build/ (to boot in QEMU) or onto a USB stick (to boot real hardware
# without touching its internal disk). Does what Calamares will do:
# partitions (ESP + d77 ext4 for UEFI; with --bios, MBR and a single d77
# ext4 with GRUB in /boot, as Calamares does on a BIOS machine), runs
# d77-install-slot, then creates a user inside the composed root. Writes only
# to a file under build/ or to a whole USB disk with nothing mounted, which
# it wipes.
#
# Usage: sudo immutable/tools/mkslotdisk.sh [--bios] <iso> [size, default 24G]
#        sudo immutable/tools/mkslotdisk.sh --usb /dev/sdX [--bios] <iso>
# --bios is for SeaBIOS/Legacy machines, such as the T480s with Libreboot.
# Test user: anon / voidlinux (wheel, sudo), like the live session.

set -eu

USB='' BIOS=''
if [ "${1:-}" = "--usb" ]; then
	USB=${2:?usage: $0 --usb /dev/sdX [--bios] <iso>}
	shift 2
fi
if [ "${1:-}" = "--bios" ]; then
	BIOS=1
	shift
fi
ISO=$(readlink -f "${1:?usage: $0 [--bios] <iso> [size] | $0 --usb /dev/sdX [--bios] <iso>}")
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

# loop_parts <loop> <partition numbers...>: waits for the partitions' device
# nodes. In a container without udev (GitHub Actions) they can come late or
# not at all; then they are made from sysfs.
loop_parts() {
	local loop=$1 n _ sys
	shift
	for n in "$@"; do
		for _ in $(seq 20); do
			[ -b "${loop}p$n" ] && break
			sleep 0.5
		done
		[ -b "${loop}p$n" ] && continue
		sys=/sys/class/block/${loop##*/}p$n/dev
		[ -r "$sys" ] || partx -a "$loop" 2>/dev/null || true
		[ -r "$sys" ] || return 1
		mknod "${loop}p$n" b "$(cut -d: -f1 "$sys")" "$(cut -d: -f2 "$sys")" || return 1
	done
}

if [ -n "$USB" ]; then
	# Only a whole disk on USB with nothing mounted: never an internal one.
	# Not the "removable" flag: an SSD in a USB enclosure (the T480s's,
	# RTL9210 bridge) reports 0.
	if ! { [ -b "$USB" ] && [ "$(lsblk -dno TYPE "$USB")" = disk ] &&
		[ "$(lsblk -dno TRAN "$USB")" = usb ]; }; then
		echo "$USB is not a USB disk, refusing" >&2
		exit 1
	fi
	[ -z "$(lsblk -no MOUNTPOINTS "$USB" | tr -d '[:space:]')" ] ||
		{ echo "$USB has mounted partitions, unmount them first" >&2; exit 1; }
	TARGET=$USB
	case "$USB" in *[0-9]) PART=${USB}p ;; *) PART=$USB ;; esac
	wipefs -aq "$USB"
else
	rm -f "$DISK"
	truncate -s "$SIZE" "$DISK"
	TARGET=$DISK
fi
if [ -n "$BIOS" ]; then
	# MBR, one partition from 1 MiB: GRUB embeds core.img in the gap before it.
	sgdisk -Z "$TARGET" >/dev/null
	printf 'label: dos\nstart=2048, type=83, bootable\n' | sfdisk -q "$TARGET"
	D77N=1
else
	sgdisk -Z -n1:0:+512M -t1:ef00 -c1:ESP -n2:0:0 -t2:8300 -c2:d77 "$TARGET" >/dev/null
	D77N=2
fi
if [ -z "$USB" ]; then
	LOOP=$(losetup -fP --show "$DISK")
	# shellcheck disable=SC2046 # one partition number per word
	loop_parts "$LOOP" $(seq "$D77N")
	PART=${LOOP}p
	DEV=$LOOP
else
	blockdev --rereadpt "$USB"
	udevadm settle
	DEV=$USB
fi
[ -n "$BIOS" ] || mkfs.vfat -F32 -n ESP "${PART}1" >/dev/null
mkfs.ext4 -q -F -L d77 "${PART}$D77N"

mkdir -p "$WORK/iso" "$WORK/esp" "$WORK/d77" "$WORK/root"
mount -o loop,ro "$ISO" "$WORK/iso"
[ -n "$BIOS" ] || mount "${PART}1" "$WORK/esp"
mount "${PART}$D77N" "$WORK/d77"

if [ -n "$BIOS" ]; then
	boot_args=(--bios-disk "$DEV")
else
	boot_args=(--esp "$WORK/esp")
fi
"$INSTALL" install --image "$WORK/iso/LiveOS/squashfs.img" "${boot_args[@]}" --target "$WORK/d77"

"$INSTALL" mount-root --target "$WORK/d77" --root "$WORK/root"
mount -t proc proc "$WORK/root/proc"
mount --rbind /sys "$WORK/root/sys"
mount --rbind /dev "$WORK/root/dev"

groups=
for g in $GROUPS_WANTED; do
	chroot "$WORK/root" getent group "$g" >/dev/null && groups="$groups${groups:+,}$g"
done
chroot "$WORK/root" useradd -m -s /bin/bash -G "$groups" anon
# Without --crypt-method, chpasswd goes through PAM and in a chroot leaves
# the password unset while still exiting 0.
echo "anon:voidlinux" | chroot "$WORK/root" chpasswd --crypt-method SHA512
echo "%wheel ALL=(ALL:ALL) ALL" > "$WORK/root/etc/sudoers.d/10-wheel"
chmod 440 "$WORK/root/etc/sudoers.d/10-wheel"
echo d77void > "$WORK/root/etc/hostname"
# As d77-calamares writes it: on UEFI the ESP on /boot/efi, where GRUB keeps
# grubenv and d77-boot-ok confirms an updated slot; on BIOS grubenv is in
# /boot on the d77 partition, which the initramfs mounts.
{
	printf '# Root and persistent state are mounted by d77-immutable.\n'
	[ -n "$BIOS" ] ||
		printf 'UUID=%s /boot/efi vfat defaults,umask=0077 0 2\n' "$(blkid -s UUID -o value "${PART}1")"
} > "$WORK/root/etc/fstab"

[ -z "$USB" ] && [ -n "${SUDO_USER:-}" ] && chown "$SUDO_USER:" "$DISK"
echo "Disk ready: $TARGET (${BIOS:+BIOS, }user anon/voidlinux, groups $groups)"
