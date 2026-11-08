#!/bin/bash
# shellcheck disable=SC2034,SC2016 # variables are read by the sourced code; patterns are literal
# immutable/build.sh: image identity and account seed lookup.
. "$(dirname "$0")/lib.sh"
T_NAME=build
PROGNAME=mkd77.sh
. "$REPO/immutable/build.sh"

identity() { # <release> -> the two lines appended to os-release
	INCLUDEDIR=$T_TMP/inc$RANDOM
	mkdir -p "$INCLUDEDIR/usr/lib"
	: >"$INCLUDEDIR/usr/lib/d77void-os-release"
	RELEASE=$1 DATE=20261004 d77_image_identity plasma &&
		cat "$INCLUDEDIR/usr/lib/d77void-os-release"
}
t_eq "release recorded" "$(printf 'IMAGE_ID="d77void-plasma"\nIMAGE_VERSION="20261103.2"')" "$(identity 20261103.2)"
t_eq "default is <date>.0" 'IMAGE_VERSION="20261004.0"' "$(identity '' | tail -n 1)"
for bad in 20261103.01 2026110.1 20261103 x 20261103.1x; do
	t_no "invalid release $bad refused" identity "$bad"
done

# d77_guard_host_boot: runs the build in a namespace and fails if grub.cfg changes.
guard() { # <id -u> <what the fake unshare does>
	local bin=$T_TMP/guard$RANDOM
	mkdir -p "$bin"
	printf '#!/bin/sh\necho %s\n' "$1" >"$bin/id"
	printf '#!/bin/sh\necho "ns=$D77_BUILD_NS args=$*"\n%s\n' "$2" >"$bin/unshare"
	chmod +x "$bin/id" "$bin/unshare"
	echo before >"$T_TMP/grub.cfg"
	touch -d '2026-01-01' "$T_TMP/grub.cfg"
	PATH=$bin:$PATH D77_HOST_GRUBCFG=$T_TMP/grub.cfg d77_guard_host_boot ./mkd77.sh -b plasma
}
t_ok "guard: already in the namespace, carries on" env D77_BUILD_NS=1 bash -c ". '$REPO/immutable/build.sh'; d77_guard_host_boot x"
t_no "guard: refuses without root" guard 1000 'exit 0'
t_ok "guard: a clean build passes" guard 0 'exit 0'
t_no "guard: a failed build fails" guard 0 'exit 3'
t_no "guard: a changed grub.cfg fails" guard 0 "echo changed >'$T_TMP/grub.cfg'"
t_eq "guard: re-runs mkd77.sh with its arguments" 1 "$(guard 0 'exit 0' | grep -c 'ns=1 .*./mkd77.sh -b plasma')"

cd "$T_TMP" && mkdir -p immutable/accounts/x86_64/plasma
t_eq "no seed, no directory" "" "$(d77_accounts_dir x86_64 plasma)"
echo 'root:x:0:0::/root:/bin/sh' >immutable/accounts/x86_64/plasma/passwd
t_eq "seed needs passwd and group" "" "$(d77_accounts_dir x86_64 plasma)"
echo 'root:x:0:' >immutable/accounts/x86_64/plasma/group
t_eq "seed found" "$(pwd -P)/immutable/accounts/x86_64/plasma" "$(d77_accounts_dir x86_64 plasma)"

# d77_include_updater puts d77-update, its configuration and the key in the image.
INCLUDEDIR=$T_TMP/upd
mkdir -p "$INCLUDEDIR"
warn=$(cd "$REPO" && d77_include_updater x86_64 plasma 2>&1)
t_ok "d77-update installed executable" test -x "$INCLUDEDIR/usr/bin/d77-update"
t_ok "d77-etc-diff installed executable" test -x "$INCLUDEDIR/usr/bin/d77-etc-diff"
t_eq "channel of the image" CHANNEL=x86_64/plasma "$(grep '^CHANNEL=' "$INCLUDEDIR/usr/share/d77/update.conf")"
t_eq "default policy" POLICY=stage "$(grep '^POLICY=' "$INCLUDEDIR/usr/share/d77/update.conf")"
t_ok "d77-boot-ok installed executable" test -x "$INCLUDEDIR/usr/libexec/d77-boot-ok"
t_ok "required.d checks directory" test -d "$INCLUDEDIR/usr/lib/d77/check/required.d"
t_ok "boot-ok service installed" test -x "$INCLUDEDIR/etc/sv/d77-boot-ok/run"
t_ok "boot-ok service logs" test -x "$INCLUDEDIR/etc/sv/d77-boot-ok/log/run"
t_eq "boot-ok service enabled" /etc/sv/d77-boot-ok "$(readlink "$INCLUDEDIR/etc/runit/runsvdir/default/d77-boot-ok")"
t_ok "update service installed" test -x "$INCLUDEDIR/etc/sv/d77-update/run"
t_eq "update service enabled" /etc/sv/d77-update "$(readlink "$INCLUDEDIR/etc/runit/runsvdir/default/d77-update")"
t_ok "update notifier installed" test -x "$INCLUDEDIR/usr/libexec/d77-update-notify"
t_ok "notifier started by the Plasma session" grep -qx 'Exec=/usr/libexec/d77-update-notify' "$INCLUDEDIR/etc/xdg/autostart/d77-update-notify.desktop"
t_eq "boot-ok runtime state in /run" /run/runit/supervise.d77-boot-ok "$(readlink "$INCLUDEDIR/etc/sv/d77-boot-ok/supervise")"
(cd "$REPO" && d77_include_zram)
t_eq "zram uses zstd" ZRAM_COMP_ALGORITHM=zstd "$(sed -n 's/^export //p' "$INCLUDEDIR/etc/sv/zramen/conf" | grep ALGORITHM)"
t_eq "zram: half the RAM" ZRAM_SIZE=50 "$(sed -n 's/^export //p' "$INCLUDEDIR/etc/sv/zramen/conf" | grep '^ZRAM_SIZE')"
t_eq "zram: at most 8 GiB" ZRAM_MAX_SIZE=8192 "$(sed -n 's/^export //p' "$INCLUDEDIR/etc/sv/zramen/conf" | grep MAX_SIZE)"
t_ok "zramen in the Plasma image" grep -q 'xorg-server zramen"' "$REPO/mkd77.sh"
t_ok "zramen service enabled" grep -q 'power-profiles-daemon zramen"' "$REPO/mkd77.sh"
mkdir -p "$INCLUDEDIR/etc/sv/acpi-gpe-guard/log"
d77_supervise_in_run acpi-gpe-guard missing-service
t_eq "inherited service's state in /run" /run/runit/supervise.acpi-gpe-guard "$(readlink "$INCLUDEDIR/etc/sv/acpi-gpe-guard/supervise")"
t_eq "and its log's" /run/runit/supervise.acpi-gpe-guard-log "$(readlink "$INCLUDEDIR/etc/sv/acpi-gpe-guard/log/supervise")"
t_no "services not in the image are skipped" test -e "$INCLUDEDIR/etc/sv/missing-service"
if [ -s "$REPO/immutable/keys/d77void-update.pub" ]; then
	t_ok "public key installed" test -s "$INCLUDEDIR/usr/share/d77/d77void-update.pub"
	t_ok "GitHub Actions' key installed too" cmp -s "$REPO/immutable/keys/d77void-update-ci.pub" "$INCLUDEDIR/usr/share/d77/d77void-update-ci.pub"
else
	t_ok "warns when the public key is missing" grep -q 'no immutable/keys/d77void-update.pub' <<<"$warn"
fi

t_done
