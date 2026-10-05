#!/bin/bash
# shellcheck disable=SC2034 # variables are read by the sourced code
# immutable/tools/d77-trial-test.sh: the bare-metal trial boot test.
. "$(dirname "$0")/lib.sh"
T_NAME=trial
D77_SOURCED=1 . "$REPO/immutable/tools/d77-trial-test.sh"

log=$T_TMP/log
printf 'slot B on trial, waiting for SDDM\nslot B confirmed\n' >"$log"
t_ok "all good passes" trial_verdict B B B "" "$log"
t_ok "and says so" grep -q 'PASS  GRUB saved' <<<"$(trial_verdict B B B "" "$log")"

printf 'GRUB booted slot B on trial but did not save it, saving it now\nslot B confirmed\n' >"$log"
t_no "GRUB's lost save fails the test" trial_verdict B B B "" "$log"
t_ok "and is named" grep -q 'FAIL  GRUB did not save' <<<"$(trial_verdict B B B "" "$log")"

: >"$log"
t_no "wrong slot booted fails" trial_verdict A B A "" "$log"
trial_verdict B B A B "$log" >/dev/null
t_eq "boot-ok still waiting: exit 2" 2 "$?"
t_no "not confirmed fails" trial_verdict B B A "" "$log"

echo "BOOT_IMAGE=x root=d77:UUID=1 d77.slot=B quiet" >"$T_TMP/cmdline"
D77_CMDLINE=$T_TMP/cmdline
t_eq "booted slot read" B "$(cmdline_arg d77.slot)"
t_eq "other slot of A" B "$(other_slot A)"
t_eq "other slot of B" A "$(other_slot B)"

# prepare: copies the slot and asks for the trial, on a fake disk.
D77_DISK=$T_TMP/disk D77_STATE=$T_TMP/state/trial D77_BOOTOK_LOG=$T_TMP/bootok
mkdir -p "$D77_DISK/slots/A"
for f in vmlinuz initramfs root.sqfs manifest.json; do echo "$f" >"$D77_DISK/slots/A/$f"; done
printf 'old line\n' >"$D77_BOOTOK_LOG"
env=$T_TMP/grubenv; grub-editenv "$env" create; grub-editenv "$env" set d77_slot=A
(prepare A "$env") >/dev/null
t_eq "trial asked for slot B" B "$(env_get d77_try "$env")"
t_ok "slot copied" cmp -s "$D77_DISK/slots/A/root.sqfs" "$D77_DISK/slots/B/root.sqfs"
t_ok "manifest copied" test -f "$D77_DISK/slots/B/manifest.json"
t_eq "state recorded" "$(printf 'trial=B\nlines=1')" "$(cat "$D77_STATE")"
t_no "refuses a second trial while one is pending" bash -c "D77_SOURCED=1 . '$REPO/immutable/tools/d77-trial-test.sh'; prepare A '$env'"

t_done
