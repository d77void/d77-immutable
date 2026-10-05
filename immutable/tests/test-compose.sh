#!/bin/bash
# shellcheck disable=SC2034,SC2016 # variables are read by the sourced code; patterns are literal
# The root is composed in two places: at boot by the dracut module
# (d77-mount-root.sh) and for the installer by d77-install-slot mount-root.
# Both must mount the same things on the root. This runs each with a fake
# mount that only records its calls, and compares the mounts made on the root.
. "$(dirname "$0")/lib.sh"
T_NAME=compose

# Fake tools: mount and losetup record, the others answer what each script
# expects from a disk that is fine and not yet mounted.
bin=$T_TMP/bin LOG=$T_TMP/mount.log
mkdir -p "$bin"
printf '#!/bin/sh\necho "mount $*" >>"%s"\n' "$LOG" >"$bin/mount"
printf '#!/bin/sh\necho /dev/loop9\n' >"$bin/losetup"
printf '#!/bin/sh\nexit 0\n' >"$bin/e2fsck"
printf '#!/bin/sh\nexit 1\n' >"$bin/findmnt"
printf '#!/bin/sh\nexit 0\n' >"$bin/mountpoint"
chmod +x "$bin"/*

# Keeps the mounts whose target is the root or under it, with the paths of
# each script replaced by the same names: ROOT, BASE, TMP, STATE, DISK.
normalize() { # <log> <sed script>
	sed -e "$2" "$1" | awk '{ t = $NF } t == "ROOT" || t ~ /^ROOT\// { print }'
}

boot_mounts() { # <bios: yes|no>
	local d=$T_TMP/boot-$1 m=$T_TMP/boot-$1.sh
	rm -rf "$d"; mkdir -p "$d/run/disk/state/root" "$d/run/disk/slots/A" "$d/newroot"
	: >"$d/run/disk/slots/A/root.sqfs"
	[ "$1" = yes ] && mkdir -p "$d/run/disk/boot/grub"
	echo /dev/sda2 >"$d/d77.dev"
	# The module hardcodes /run/d77 and /tmp/d77.dev: point them at the test dir.
	sed -e "s|/run/d77|$d/run|g" -e "s|/tmp/d77.dev|$d/d77.dev|g" \
		-e "s|/lib/d77-etc-lib.sh|$REPO/immutable/dracut/90d77-immutable/d77-etc-lib.sh|" \
		"$REPO/immutable/dracut/90d77-immutable/d77-mount-root.sh" >"$m"
	: >"$LOG"
	NEWROOT=$d/newroot PATH="$bin:$PATH" sh -c '
		getarg() { [ "$1" = d77.slot= ] && echo A; }
		getargbool() { return 1; }
		die() { echo "die: $*" >&2; exit 1; }
		info() { :; }
		. "$1"' sh "$m" 2>"$T_TMP/boot-$1.err" || cat "$T_TMP/boot-$1.err" >&2
	normalize "$LOG" "s|$d/run/disk/state|STATE|g; s|$d/run/disk|DISK|g; s|$d/run/base|BASE|g; s|$d/run/tmp|TMP|g; s|$d/newroot|ROOT|g"
}

installer_mounts() { # <bios: yes|no>
	local d=$T_TMP/inst-$1
	rm -rf "$d"; mkdir -p "$d/target/slots/A" "$d/target/state/root"
	: >"$d/target/slots/A/root.sqfs"
	[ "$1" = yes ] && mkdir -p "$d/target/boot/grub"
	: >"$LOG"
	(
		PATH="$bin:$PATH"
		D77_SOURCED=1 . "$REPO/immutable/d77-install-slot"
		TARGET=$d/target ROOT=$d/root
		mount_root
	) 2>/dev/null
	normalize "$LOG" "s|$d/root.d77/base|BASE|g; s|$d/root.d77/tmp|TMP|g; s|$d/target/state|STATE|g; s|$d/target|DISK|g; s|$d/root|ROOT|g"
}

for bios in no yes; do
	b=$(boot_mounts $bios) i=$(installer_mounts $bios)
	label=UEFI; [ $bios = yes ] && label="Legacy BIOS"
	t_ok "$label: boot composes the root (mounts recorded)" test "$(wc -l <<<"$b")" -ge 9
	if [ "$b" = "$i" ]; then
		t_pass "$label: installer composes the same root as the boot"
	else
		t_fail "$label: installer composes the same root as the boot"
		diff <(echo "$b") <(echo "$i") | sed 's/^/      /'
	fi
done

t_done
