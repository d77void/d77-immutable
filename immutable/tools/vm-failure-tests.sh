#!/bin/bash
# vm-failure-tests.sh: the update failure tests of PLANO.md (December), in
# QEMU, unattended. Prints one PASS or FAIL line per check.
#
#   sudo immutable/tools/vm-failure-tests.sh <iso>
#
# Installs the ISO on build/slotdisk.raw (mkslotdisk.sh), then for each case
# prepares the disk from the host, boots the VM (UEFI, with its own NVRAM),
# powers it off and reads on the disk what the system did:
#   1. a good update in the other slot is booted once and confirmed, and
#      refreshes a grub.cfg written by an older version;
#   2. an update whose initramfs is broken does not boot; after a reset, as a
#      person would do, the machine is back on the confirmed slot by itself;
#   3. the same with a broken image (root.sqfs);
#   4. an update offered as a delta only (vm-delta-case.sh): the image's own
#      d77-update, inside the VM, rebuilds the broken slot from the running
#      one, and the rebuilt slot is booted once and confirmed.
# Takes about 20 minutes. Needs qemu-system-x86_64 with KVM, python3 and the
# edk2 firmware in /usr/share/qemu.

REPO=$(cd "$(dirname "$0")/../.." && pwd -P)
# shellcheck source=immutable/tools/vm-delta-case.sh
. "$REPO/immutable/tools/vm-delta-case.sh"
WORK=$REPO/build/vm-failure
DISK=$REPO/build/slotdisk.raw
CODE=/usr/share/qemu/edk2-x86_64-code.fd
VARS=/usr/share/qemu/edk2-i386-vars.fd
BOOT_SECONDS=150    # boot, SDDM, and boot-ok's 15 s with margin
HANG_SECONDS=90     # a broken boot is stuck by then
DELTA_SECONDS=330   # boot, 30 s wait, a 2.7 GB image rebuilt and verified (virtio disk)
FAILED=0

pass() { echo "PASS  $*"; }
fail() { echo "FAIL  $*"; FAILED=1; }
step() { echo; echo "== $*"; }

# check <description> <command...>
check() {
	local d=$1; shift
	if "$@" >/dev/null 2>&1; then pass "$d"; else fail "$d"; fi
}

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

# The disk's partitions, mounted under $WORK while preparing or reading it.
attach() {
	LOOP=$(losetup -fP --show "$DISK") || return 1
	loop_parts "$LOOP" 1 2 || return 1
	mount "${LOOP}p1" "$WORK/esp" && mount "${LOOP}p2" "$WORK/d77"
}
detach() {
	sync
	umount "$WORK/esp" "$WORK/d77"
	losetup -d "$LOOP"
}
env_list() { grub-editenv "$WORK/esp/boot/grub/grubenv" list | grep -v '=$' | sort | tr '\n' ' '; }
env_set() { grub-editenv "$WORK/esp/boot/grub/grubenv" set "$@"; }
# d77-boot-ok's log, emptied before each case and read whole after it:
# after a hard power-off svlogd starts a new "current" and keeps the old
# one as @<time>.u, so a case's lines may be in either file.
BOOTOK_LOG=state/var/upper/log/d77-boot-ok
bootok_clear() { rm -f "$WORK/d77/$BOOTOK_LOG"/@* "$WORK/d77/$BOOTOK_LOG/current"; }
bootok_log() { cat "$WORK/d77/$BOOTOK_LOG"/@* "$WORK/d77/$BOOTOK_LOG/current" 2>/dev/null; }

monitor() { # <command>: to the running VM's QEMU monitor
	python3 - "$WORK/mon.sock" "$1" <<-'EOF'
	import socket, sys, time
	s = socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); time.sleep(0.3); s.recv(4096)
	s.send((sys.argv[2] + "\n").encode()); time.sleep(0.5); s.close()
	EOF
}

# vm <seconds> [reset <seconds after reset>]: boots, waits, powers off hard.
vm() {
	rm -f "$WORK/mon.sock"
	qemu-system-x86_64 -enable-kvm -m 4G -smp 2 -cpu host -machine q35 \
		-drive if=pflash,format=raw,readonly=on,file="$CODE" \
		-drive if=pflash,format=raw,file="$WORK/vars.fd" \
		-drive file="$DISK",format=raw,if=virtio \
		-vga virtio -display none -nic none \
		-monitor unix:"$WORK/mon.sock",server,nowait >"$WORK/qemu.log" 2>&1 &
	local pid=$!
	sleep "$1"
	if [ "${2:-}" = reset ]; then
		monitor system_reset
		sleep "$3"
	fi
	monitor quit
	wait "$pid" 2>/dev/null
}

main() {
	[ "$(id -u)" -eq 0 ] || { echo "run it with sudo" >&2; exit 1; }
	local iso=${1:?usage: sudo $0 <iso>} t
	for t in qemu-system-x86_64 python3 grub-editenv; do
		command -v "$t" >/dev/null || { echo "$t is required" >&2; exit 1; }
	done
	[ -f "$CODE" ] && [ -f "$VARS" ] || { echo "edk2 firmware missing in /usr/share/qemu" >&2; exit 1; }
	mkdir -p "$WORK/esp" "$WORK/d77"
	cp "$VARS" "$WORK/vars.fd"

	step "Installing $iso on a test disk"
	"$REPO/immutable/tools/mkslotdisk.sh" "$iso" | tail -n 1

	step "1. A good update is booted once and confirmed"
	attach || exit 1
	cp -a "$WORK/d77/slots/A/." "$WORK/d77/slots/B/"
	env_set d77_try=B
	bootok_clear
	# As installed by an older version (no "# d77-" lines): once the update
	# is confirmed, d77-boot-ok rewrites it, and cases 2 and 3 then boot
	# with the rewritten one.
	sed -i '/^# d77-/d' "$WORK/esp/boot/grub/grub.cfg"
	rm -f "$WORK/esp/boot/grub/grub.cfg.old"
	detach
	vm "$BOOT_SECONDS"
	attach || exit 1
	check "slot B is now the confirmed slot" test "$(env_list)" = "d77_slot=B "
	check "d77-boot-ok confirmed it" grep -q 'slot B confirmed' <<<"$(bootok_log)"
	check "and refreshed grub.cfg from it" grep -q '^# d77-uuid: ' "$WORK/esp/boot/grub/grub.cfg"
	check "keeping the old one as grub.cfg.old" test -f "$WORK/esp/boot/grub/grub.cfg.old"
	detach

	step "2. An update with a broken initramfs falls back by itself"
	attach || exit 1
	cp "$WORK/d77/slots/A/initramfs" "$WORK/initramfs.good"
	head -c 1048576 /dev/urandom >"$WORK/d77/slots/A/initramfs"
	env_set d77_try=A
	bootok_clear
	detach
	vm "$HANG_SECONDS" reset "$BOOT_SECONDS"
	attach || exit 1
	check "back on slot B, still the confirmed slot" test "$(env_list)" = "d77_slot=B "
	check "d77-boot-ok saw the failed trial" grep -q 'slot A failed its trial' <<<"$(bootok_log)"
	cp "$WORK/initramfs.good" "$WORK/d77/slots/A/initramfs"
	rm -f "$WORK/initramfs.good"
	detach

	step "3. An update with a broken image falls back by itself"
	attach || exit 1
	# Overwrites the SquashFS superblock: the slot's image can't be mounted.
	dd if=/dev/urandom of="$WORK/d77/slots/A/root.sqfs" bs=4096 count=1 conv=notrunc status=none
	env_set d77_try=A
	bootok_clear
	detach
	vm "$HANG_SECONDS" reset "$BOOT_SECONDS"
	attach || exit 1
	check "back on slot B, still the confirmed slot" test "$(env_list)" = "d77_slot=B "
	check "d77-boot-ok saw the failed trial" grep -q 'slot A failed its trial' <<<"$(bootok_log)"
	# Slot A is left broken on the throwaway test disk; case 4 repairs it.
	detach

	step "4. An update offered as a delta is rebuilt in the VM and confirmed"
	attach || exit 1
	local dver dsha
	dver=$(delta_server_build "$WORK/d77/slots/B/root.sqfs" "$WORK/d77/testsrv" "$WORK/deltakeys") ||
		{ fail "could not build the test server for the delta case"; detach; exit 1; }
	dsha=$(jq -r .files.root.sha256 "$WORK/d77/testsrv/x86_64/plasma/$dver/manifest.json")
	delta_guest_install "$WORK/d77"
	rm -f "$WORK/d77/delta-test.log"
	bootok_clear
	detach
	vm "$DELTA_SECONDS"
	attach || exit 1
	sed 's/^/      /' "$WORK/d77/delta-test.log" 2>/dev/null
	check "the VM's d77-update staged the update" grep -q "^staged $dver\$" "$WORK/d77/delta-test.log"
	check "through the delta, not the whole image" grep -q "delta from $DELTA_FROM" "$WORK/d77/delta-test.log"
	check "and exited cleanly" grep -qx 'exit=0' "$WORK/d77/delta-test.log"
	check "the rebuilt image is the published one" test "$(sha256sum "$WORK/d77/slots/A/root.sqfs" | cut -d' ' -f1)" = "$dsha"
	check "its manifest is written, so GRUB offers the slot" test -s "$WORK/d77/slots/A/manifest.json"
	check "GRUB is asked to try it once" test "$(env_list)" = "d77_slot=B d77_try=A "
	delta_guest_remove "$WORK/d77"
	bootok_clear
	detach
	vm "$BOOT_SECONDS"
	attach || exit 1
	check "the rebuilt slot A boots and is confirmed" test "$(env_list)" = "d77_slot=A "
	check "d77-boot-ok confirmed it" grep -q 'slot A confirmed' <<<"$(bootok_log)"
	detach

	echo
	if [ "$FAILED" -eq 0 ]; then echo "ALL FAILURE TESTS PASSED"; else echo "SOME FAILURE TESTS FAILED"; fi
	exit "$FAILED"
}

[ -n "${D77_SOURCED:-}" ] && return 0
main "$@"
