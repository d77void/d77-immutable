#!/bin/bash
# shellcheck disable=SC2016,SC2034,SC2317,SC2329 # variables are read by the sourced code; the stub is called by it
# immutable/strip-xbps.sh against a fake rootfs and a fake xbps-remove.
. "$(dirname "$0")/lib.sh"
T_NAME=stripxbps
. "$REPO/immutable/strip-xbps.sh"

root=$T_TMP/root
fresh() {
	rm -rf "$root"
	mkdir -p "$root/usr/bin" "$root/usr/share/xbps.d" "$root/etc/xbps.d" "$root/var/cache/xbps" \
		"$root/var/db/xbps/keys" "$root/var/db/xbps/https___repo_current" "$root/var/db/xbps/https___repo_aarch64"
	touch "$root"/usr/bin/xbps-{install,remove,query,reconfigure} "$root/usr/bin/other-tool"
	touch "$root/var/db/xbps/pkgdb-0.38.plist" "$root/var/db/xbps/.zlib-files.plist" "$root/var/db/xbps/lock"
	touch "$root/usr/share/xbps.d/90-d77void-os-release.conf" "$root/etc/xbps.d/mklive-ignore.conf" "$root/var/db/xbps/keys/key.plist"
}
# The stub removes the programs like the real package removal would, and records its arguments.
xbps-remove() { echo "$*" >"$T_TMP/args"; [ "${STUB_FAIL:-}" = 1 ] && return 1; rm -f "$root"/usr/bin/xbps-*; }
XBPS_REMOVE_CMD=xbps-remove

fresh
t_ok "a normal rootfs is stripped" d77_strip_xbps "$root"
t_eq "xbps-remove is told the rootfs and the three packages" "-r $root -y -F -f xbps libxbps xbps-triggers" "$(cat "$T_TMP/args")"
t_no "the programs are gone" test -e "$root/usr/bin/xbps-install"
t_ok "other tools are untouched" test -e "$root/usr/bin/other-tool"
t_ok "the package database is kept" test -e "$root/var/db/xbps/pkgdb-0.38.plist"
t_ok "with the per-package file lists" test -e "$root/var/db/xbps/.zlib-files.plist"
t_ok "and the directory the initramfs binds" test -d "$root/var/db/xbps"
t_no "the repository indexes are gone" test -e "$root/var/db/xbps/https___repo_current"
t_no "and the repository keys" test -e "$root/var/db/xbps/keys"
t_no "the cache" test -e "$root/var/cache/xbps"
t_no "xbps configuration is gone" test -e "$root/etc/xbps.d" -o -e "$root/usr/share/xbps.d"

fresh
t_no "a failing xbps-remove fails the step" bash -c "$(declare -f d77_strip_xbps xbps-remove); root=$root; XBPS_REMOVE_CMD=xbps-remove; STUB_FAIL=1; d77_strip_xbps $root"

fresh
xbps-remove() { :; }   # removes nothing: the programs stay
t_no "programs that are still there fail the step" d77_strip_xbps "$root"

fresh
xbps-remove() { rm -f "$root"/usr/bin/xbps-*; rm -f "$root"/var/db/xbps/pkgdb-*.plist; }
t_no "a lost package database fails the step: the image would not boot" d77_strip_xbps "$root"

rm -rf "$root"; mkdir -p "$root"
xbps-remove() { :; }
t_no "a rootfs with no package database is refused before anything is removed" d77_strip_xbps "$root"

# Wiring: the build asks for it, and the step comes after everything that uses xbps in the rootfs.
t_ok "mkd77.sh asks mklive.sh for it" grep -q -- '-J "\$LIVE_INCLUDEDIR" -X' "$REPO/mkd77.sh"
t_ok "mklive.sh sources the step" grep -q '^\. \./immutable/strip-xbps.sh' "$REPO/mklive.sh"
t_ok "after the initramfs, the locales and the live layer, before the squashfs" bash -c "
	f='$REPO/mklive.sh'
	a=\$(grep -n '^prepare_immutable_locales\$' \"\$f\" | tail -1 | cut -d: -f1)
	b=\$(grep -n '^    generate_live_layer\$' \"\$f\" | tail -1 | cut -d: -f1)
	c=\$(grep -n 'd77_strip_xbps \"\\\$ROOTFS\"' \"\$f\" | cut -d: -f1)
	d=\$(grep -n '^generate_squashfs\$' \"\$f\" | tail -1 | cut -d: -f1)
	[ -n \"\$a\" ] && [ \"\$a\" -lt \"\$c\" ] && [ \"\$b\" -lt \"\$c\" ] && [ \"\$c\" -lt \"\$d\" ]"

t_done
