#!/bin/bash
# shellcheck disable=SC2034,SC2016 # variables are read by the sourced code; the stub's $ are literal
# immutable/d77-boot-ok: confirming a slot booted on trial.
. "$(dirname "$0")/lib.sh"
T_NAME=boot-ok
D77_SOURCED=1 . "$REPO/immutable/d77-boot-ok"

D77_CMDLINE=$T_TMP/cmdline D77_GRUBENVS="$T_TMP/esp/grubenv $T_TMP/bios/grubenv"
D77_CHECKS="$T_TMP/usr-checks $T_TMP/etc-checks" D77_RUN=$T_TMP/run
D77_POLL=0 D77_SDDM_UP=15
env=$T_TMP/esp/grubenv
mkdir -p "$T_TMP/esp" "$T_TMP/usr-checks" "$T_TMP/etc-checks"
# d77-install-slot refresh-grub-cfg, recorded instead of run.
D77_INSTALL_SLOT=$T_TMP/install-slot
printf '#!/bin/sh\necho "$*" >>"%s/refreshes"\necho "${REFRESH_OUT:-unchanged}"\nexit "${REFRESH_RC:-0}"\n' "$T_TMP" >"$D77_INSTALL_SLOT"
chmod +x "$D77_INSTALL_SLOT"
refreshes() { cat "$T_TMP/refreshes" 2>/dev/null; rm -f "$T_TMP/refreshes"; }

# sv status sddm, as root sees it: SDDM up for $SDDM seconds, or down.
SDDM=60
sv() { if [ "$SDDM" = down ]; then echo "down: sddm: 2s, normally up"; else echo "run: sddm: (pid 900) ${SDDM}s; run: log: (pid 899) 99s"; fi; }

# setup <cmdline> <grubenv assignments...>
setup() {
	echo "BOOT_IMAGE=/slots/x/vmlinuz root=d77:UUID=1 $1 quiet" >"$D77_CMDLINE"
	shift
	rm -rf "$D77_RUN"; grub-editenv "$env" create; grub-editenv "$env" set "$@"
}
envs() { grub-editenv "$env" list | grep -v '=$' | sort | tr '\n' ' '; }

setup d77.slot=B d77_slot=A d77_trying=B
boot_ok >"$T_TMP/log"
t_eq "trial with SDDM up: slot confirmed" "d77_slot=B " "$(envs)"
t_ok "and logged" grep -q 'slot B confirmed' "$T_TMP/log"
t_eq "confirmed: grub.cfg refreshed next to grubenv" "refresh-grub-cfg --grub-dir $T_TMP/esp" "$(refreshes)"

setup d77.slot=B d77_slot=A d77_try=B
boot_ok >"$T_TMP/log"
t_ok "GRUB's lost save is noticed" grep -q 'did not save it' "$T_TMP/log"
t_eq "and the trial goes on to confirmation" "d77_slot=B " "$(envs)"
refreshes >/dev/null

# The safety net is written before waiting for SDDM: a boot that hangs
# after it must not see d77_try again.
setup d77.slot=B d77_slot=A d77_try=B
D77_CHECKS=$T_TMP/failing; mkdir -p "$D77_CHECKS"; printf '#!/bin/sh\nexit 1\n' >"$D77_CHECKS/10-fail"; chmod +x "$D77_CHECKS/10-fail"
boot_ok >"$T_TMP/log"
t_eq "failed check: d77_try cleared, still on trial, not confirmed" "d77_slot=A d77_trying=B " "$(envs)"
t_ok "failed check is logged" grep -q 'check 10-fail failed' "$T_TMP/log"
t_ok "with the slot the next boot uses" grep -q 'next boot goes back to A' "$T_TMP/log"
t_eq "not confirmed: grub.cfg left alone" "" "$(refreshes)"
D77_CHECKS="$T_TMP/usr-checks $T_TMP/etc-checks"

setup d77.slot=A d77_slot=A d77_trying=B
boot_ok >"$T_TMP/log"
t_eq "failed trial: back on the confirmed slot, trial cleared" "d77_slot=A " "$(envs)"
t_eq "failed trial recorded for the notification" B "$(cat "$D77_RUN/update-failed" 2>/dev/null)"
t_eq "failed trial: grub.cfg left alone" "" "$(refreshes)"

setup d77.slot=A d77_slot=A
boot_ok >"$T_TMP/log"
t_eq "normal boot: grubenv untouched" "d77_slot=A " "$(envs)"
t_no "normal boot: no failure recorded" test -e "$D77_RUN/update-failed"
t_no "normal boot: no previous-version notice" test -e "$D77_RUN/previous-version"
t_ok "normal boot: logged as the confirmed slot" grep -q 'slot A is the confirmed slot' "$T_TMP/log"
t_eq "normal boot: grub.cfg refreshed" "refresh-grub-cfg --grub-dir $T_TMP/esp" "$(refreshes)"
t_no "an unchanged grub.cfg is not logged" grep -q 'grub.cfg' "$T_TMP/log"
REFRESH_OUT=updated boot_ok >"$T_TMP/log"; refreshes >/dev/null
t_ok "a refreshed one is" grep -q 'grub.cfg refreshed from this version' "$T_TMP/log"
REFRESH_OUT="the new grub.cfg did not pass its checks" REFRESH_RC=1 boot_ok >"$T_TMP/log"; rc=$?; refreshes >/dev/null
t_eq "a failed refresh does not fail the boot" 0 "$rc"
t_ok "and is logged with the reason" grep -q 'grub.cfg not refreshed: the new grub.cfg did not pass its checks' "$T_TMP/log"

setup d77.slot=A d77_slot=B
boot_ok >"$T_TMP/log"
t_eq "previous version from the menu: grubenv untouched" "d77_slot=B " "$(envs)"
t_ok "and logged as such, not as the confirmed slot" grep -q 'slot A booted, not the confirmed slot B' "$T_TMP/log"
t_eq "left for the Plasma notice" "A B" "$(cat "$D77_RUN/previous-version" 2>/dev/null)"
t_eq "previous version: grub.cfg left alone" "" "$(refreshes)"

setup "d77.slot=B d77.pristine" d77_slot=A d77_try=B
boot_ok >"$T_TMP/log"
t_eq "factory boot: nothing written" "d77_slot=A d77_try=B " "$(envs)"
setup "root=live:CDLABEL=x" d77_slot=A d77_try=B
boot_ok >"$T_TMP/log"
t_eq "live session: nothing written" "d77_slot=A d77_try=B " "$(envs)"
t_eq "factory boot and live session: grub.cfg left alone" "" "$(refreshes)"

# Checks: executables in both directories, all must pass; others ignored.
printf '#!/bin/sh\nexit 0\n' >"$T_TMP/usr-checks/10-ok"; chmod +x "$T_TMP/usr-checks/10-ok"
printf '#!/bin/sh\nexit 1\n' >"$T_TMP/usr-checks/README"
printf '#!/bin/sh\nexit 0\n' >"$T_TMP/etc-checks/20-ok"; chmod +x "$T_TMP/etc-checks/20-ok"
t_ok "passing checks pass, non-executables ignored" run_checks
printf '#!/bin/sh\nexit 3\n' >"$T_TMP/etc-checks/30-bad"; chmod +x "$T_TMP/etc-checks/30-bad"
t_no "one failing check fails them all" run_checks
rm "$T_TMP/etc-checks/30-bad"
D77_CHECK_TIMEOUT=1; printf '#!/bin/sh\nsleep 5\n' >"$T_TMP/etc-checks/40-hang"; chmod +x "$T_TMP/etc-checks/40-hang"
t_no "a hanging check fails after the timeout" run_checks
rm "$T_TMP/etc-checks/40-hang"; D77_CHECK_TIMEOUT=60

# SDDM uptime and the wait for it.
SDDM=42; t_eq "SDDM uptime read" 42 "$(sddm_uptime)"
SDDM=down; t_eq "SDDM down reads as 0" 0 "$(sddm_uptime)"
# sddm_uptime runs in a subshell, so the poll count lives in a file.
echo 0 >"$T_TMP/polls"
# shellcheck disable=SC2317,SC2329 # called by wait_for_sddm in the bash -c below
sddm_uptime() { local n; n=$(($(cat "$T_TMP/polls") + 1)); echo "$n" >"$T_TMP/polls"; [ "$n" -ge 3 ] && echo 20 || echo 4; }
timeout 10 bash -c "$(declare -f sddm_uptime wait_for_sddm); T_TMP=$T_TMP D77_POLL=0 D77_SDDM_UP=15 wait_for_sddm"
t_eq "waits until SDDM has been up long enough" 3 "$(cat "$T_TMP/polls")"
unset -f sddm_uptime
D77_SOURCED=1 . "$REPO/immutable/d77-boot-ok"

# grubenv: ESP first, then BIOS /boot.
mkdir -p "$T_TMP/bios"; grub-editenv "$T_TMP/bios/grubenv" create
t_eq "UEFI grubenv preferred" "$env" "$(find_grubenv)"
rm "$env"
t_eq "BIOS grubenv otherwise" "$T_TMP/bios/grubenv" "$(find_grubenv)"
rm "$T_TMP/bios/grubenv"
echo "BOOT_IMAGE=x d77.slot=B" >"$D77_CMDLINE"
t_no "no grubenv: reported as a failure" boot_ok
t_ok "and logged" grep -q 'no grubenv' <<<"$(boot_ok)"

t_done
