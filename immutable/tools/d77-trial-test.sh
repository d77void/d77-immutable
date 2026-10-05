#!/bin/sh
# Development only: tests the trial boot of an update on an installed
# d77void Immutable machine (real hardware), without publishing anything.
# Run twice, as root, from a terminal:
#
#   sudo sh d77-trial-test.sh    1st run: copies the running slot to the other
#                                one and asks GRUB to try it once (d77_try)
#   (reboot, log in, wait a minute)
#   sudo sh d77-trial-test.sh    2nd run: PASS/FAIL for each step
#
# What it answers: did GRUB boot the slot on trial, did GRUB itself save that
# it took the trial (in QEMU, OVMF's NvVars file on the ESP undid that save),
# and did d77-boot-ok confirm the slot.

# Overridable by tests.
: "${D77_CMDLINE:=/proc/cmdline}"
: "${D77_DISK:=/run/d77/disk}"
: "${D77_STATE:=/var/lib/d77void/trial-test}"
: "${D77_BOOTOK_LOG:=/var/log/d77-boot-ok/current}"
: "${D77_GRUBENVS:=/boot/efi/boot/grub/grubenv /boot/grub/grubenv}"

say() { echo "$*"; }
die() { echo "ERROR: $*" >&2; exit 1; }

cmdline_arg() { tr ' ' '\n' <"$D77_CMDLINE" | sed -n "s/^$1=//p" | head -n 1; }

find_grubenv() {
	for f in $D77_GRUBENVS; do
		[ -f "$f" ] && { echo "$f"; return 0; }
	done
	return 1
}

env_get() { grub-editenv "$2" list | sed -n "s/^$1=//p"; }

other_slot() { [ "$1" = A ] && echo B || echo A; }

# trial_verdict <booted slot> <slot on trial> <d77_slot> <d77_trying> <new boot-ok log lines file>
# Prints one PASS/FAIL line per step; returns 0 when all passed, 2 when
# boot-ok has not finished yet.
trial_verdict() {
	booted=$1 trial=$2 slot=$3 trying=$4 log=$5 failed=0
	if [ "$booted" = "$trial" ]; then
		say "PASS  GRUB booted slot $trial, the one on trial"
	else
		say "FAIL  GRUB booted slot $booted, not slot $trial on trial"
		return 1
	fi
	if grep -q 'did not save it' "$log"; then
		say "FAIL  GRUB did not save that it took the trial (d77-boot-ok fixed it)"
		failed=1
	else
		say "PASS  GRUB saved that it took the trial by itself"
	fi
	if [ "$slot" = "$trial" ] && [ -z "$trying" ]; then
		say "PASS  d77-boot-ok confirmed slot $trial"
	elif [ "$trying" = "$trial" ]; then
		say "WAIT  d77-boot-ok has not confirmed slot $trial yet: wait a minute at the desktop and run this again"
		return 2
	else
		say "FAIL  slot $trial not confirmed (d77_slot=$slot, d77_trying=$trying)"
		failed=1
	fi
	return "$failed"
}

prepare() {
	booted=$1 env=$2
	trial=$(other_slot "$booted")
	[ -z "$(env_get d77_try "$env")" ] && [ -z "$(env_get d77_trying "$env")" ] ||
		die "grubenv already has a trial pending: $(grub-editenv "$env" list | tr '\n' ' ')"
	src=$D77_DISK/slots/$booted dst=$D77_DISK/slots/$trial
	need=$(($(stat -c %s "$src/root.sqfs") / 1024 + 102400))
	free=$(df -Pk "$D77_DISK" | awk 'NR == 2 { print $4 }')
	[ "$free" -ge "$need" ] || die "not enough free space in $D77_DISK for a copy of slot $booted"

	say "Copying slot $booted to slot $trial (a few minutes)..."
	mkdir -p "$dst"
	rm -f "$dst/manifest.json"
	for f in vmlinuz initramfs root.sqfs; do
		cp "$src/$f" "$dst/$f.new" && mv "$dst/$f.new" "$dst/$f" || die "cannot copy $f"
	done
	[ -f "$src/manifest.json" ] && cp "$src/manifest.json" "$dst/manifest.json"
	sync

	mkdir -p "${D77_STATE%/*}"
	lines=0
	[ -f "$D77_BOOTOK_LOG" ] && lines=$(wc -l <"$D77_BOOTOK_LOG")
	printf 'trial=%s\nlines=%s\n' "$trial" "$lines" >"$D77_STATE"
	grub-editenv "$env" set "d77_try=$trial" || die "cannot write $env"
	sync
	say ""
	say "Ready: the next boot tries slot $trial once."
	say "Reboot, log in, wait a minute at the desktop and run this script again."
}

result() {
	booted=$1 env=$2
	trial=$(sed -n 's/^trial=//p' "$D77_STATE")
	lines=$(sed -n 's/^lines=//p' "$D77_STATE")
	new=$(mktemp)
	[ -f "$D77_BOOTOK_LOG" ] && tail -n +"$((lines + 1))" "$D77_BOOTOK_LOG" >"$new"
	say "d77-boot-ok since the test was prepared:"
	sed 's/^/      /' "$new"
	say ""
	trial_verdict "$booted" "$trial" "$(env_get d77_slot "$env")" "$(env_get d77_trying "$env")" "$new"
	status=$?
	rm -f "$new"
	[ "$status" -eq 2 ] && exit 2
	rm -f "$D77_STATE"
	say ""
	if [ "$status" -eq 0 ]; then
		say "ALL PASSED. The machine now boots slot $trial (same version); slot $(other_slot "$trial") is the previous version."
	else
		say "SOME STEPS FAILED. Send a photo of this screen."
	fi
	exit "$status"
}

main() {
	[ "$(id -u)" -eq 0 ] || die "run it with sudo"
	booted=$(cmdline_arg d77.slot)
	[ -n "$booted" ] || die "not an installed d77void Immutable (no d77.slot in the kernel command line)"
	grep -qw d77.pristine "$D77_CMDLINE" && die "factory boot (d77.pristine): boot the normal entry"
	env=$(find_grubenv) || die "no grubenv found (is the ESP mounted on /boot/efi?)"
	if [ -f "$D77_STATE" ]; then
		result "$booted" "$env"
	else
		prepare "$booted" "$env"
	fi
}

[ -n "${D77_SOURCED:-}" ] && return 0
main
