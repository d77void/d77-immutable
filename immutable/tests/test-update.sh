#!/bin/bash
# shellcheck disable=SC2034,SC2016 # variables are read by the sourced code; patterns are literal
# immutable/d77-update check, against servers built here and, end to end,
# against what immutable/tools/mkupdate.sh publishes.
. "$(dirname "$0")/lib.sh"
T_NAME=update
D77_SOURCED=1 . "$REPO/immutable/d77-update"

for tool in curl jq minisign xorriso mksquashfs unsquashfs; do
	command -v "$tool" >/dev/null || { t_fail "$tool is not installed"; t_done; }
done

minisign -G -W -p "$T_TMP/k.pub" -s "$T_TMP/k.key" >/dev/null
minisign -G -W -p "$T_TMP/other.pub" -s "$T_TMP/other.key" >/dev/null
D77_KEY=$T_TMP/k.pub
D77_CONF_SYS=$T_TMP/sys.conf D77_CONF_ETC=$T_TMP/etc.conf D77_OS_RELEASE=$T_TMP/os-release
printf 'IMAGE_ID="d77void-plasma"\nIMAGE_VERSION="20261101.1"\n' >"$D77_OS_RELEASE"
printf 'URL=file://%s/srv\nCHANNEL=x86_64/plasma\nPOLICY=stage\n' "$T_TMP" >"$D77_CONF_SYS"

# publish <version> [comment] [key] [arch]: a signed latest.json in $T_TMP/srv.
publish() {
	local d=$T_TMP/srv/x86_64/plasma
	mkdir -p "$d"
	printf '{"schema": 1, "version": "%s", "arch": "%s", "variant": "plasma"}\n' "$1" "${4:-x86_64}" >"$d/latest.json"
	rm -f "$d/latest.json.minisig"
	minisign -S -s "${3:-$T_TMP/k.key}" -m "$d/latest.json" \
		-t "${2:-d77void x86_64/plasma $1 latest}" >/dev/null
}
check() { cmd_check 2>&1; }

# Pure helpers.
t_ok "20261101.10 newer than 20261101.9" newer 20261101.10 20261101.9
t_no "same version not newer" newer 20261101.1 20261101.1
t_eq "configuration read from /usr/share" x86_64/plasma "$(conf CHANNEL)"
echo 'CHANNEL="x86_64/niri"' >"$D77_CONF_ETC"
t_eq "/etc overrides /usr/share" x86_64/niri "$(conf CHANNEL)"
t_eq "keys not set in /etc still come from /usr/share" stage "$(conf POLICY)"
rm "$D77_CONF_ETC"
t_eq "running version" 20261101.1 "$(current_version)"

publish 20261102.1
t_eq "newer version available" "available 20261102.1" "$(check)"
publish 20261101.1
t_eq "same version is current" "current 20261101.1" "$(check)"
publish 20261020.5
t_eq "older published version is current" "current 20261101.1" "$(check)"

publish 20261102.1
sed -i 's/20261102.1/20261109.1/' "$T_TMP/srv/x86_64/plasma/latest.json"
t_no "edited latest.json refused" check
publish 20261102.1 "" "$T_TMP/other.key"
t_no "latest.json signed with another key refused" check
publish 20261102.1 "d77void x86_64/niri 20261102.1 latest"
t_no "latest.json signed for another channel refused" check
publish 20261102.1 "d77void x86_64/plasma 20261102.1 manifest"
t_no "manifest signature used as latest refused" check
publish 20261102.1 "d77void x86_64/plasma 20261102.1 latest" "" aarch64
t_no "latest.json for another architecture refused" check
rm -rf "$T_TMP/srv"
t_no "unreachable server is an error" check

publish 20261102.1
echo 'POLICY=disabled' >"$D77_CONF_ETC"
t_eq "POLICY=disabled checks nothing" disabled "$(check)"
echo 'POLICY=sometimes' >"$D77_CONF_ETC"
t_no "unknown POLICY refused" check
echo 'CHANNEL=../../etc' >"$D77_CONF_ETC"
t_no "invalid CHANNEL refused" check
rm "$D77_CONF_ETC"
( D77_KEY=$T_TMP/missing.pub; t_no "missing key refused" check )
printf 'IMAGE_VERSION="20261101.0x"\n' >"$T_TMP/bad-os-release"
( D77_OS_RELEASE=$T_TMP/bad-os-release; t_no "invalid running version refused" check )

# End to end: what mkupdate.sh publishes is what d77-update accepts.
r=$T_TMP/iso-root
mkdir -p "$r/usr/lib" "$r/etc" "$r/boot" "$T_TMP/iso/LiveOS"
printf 'NAME="d77void"\nIMAGE_ID="d77void-plasma"\nIMAGE_VERSION="20261103.1"\n' >"$r/usr/lib/d77void-os-release"
printf 'root:x:0:0::/root:/bin/sh\n' >"$r/etc/passwd"
printf 'root:x:0:\n' >"$r/etc/group"
echo k >"$r/boot/vmlinuz-6.12.1_1"; echo i >"$r/boot/initramfs-6.12.1_1.img"
mksquashfs "$r" "$T_TMP/iso/LiveOS/squashfs.img" -quiet -noappend >/dev/null
xorriso -as mkisofs -quiet -o "$T_TMP/test.iso" -V T "$T_TMP/iso" 2>/dev/null
# mkupdate.sh records the account seed in its repository: run a copy.
mkdir -p "$T_TMP/repo/immutable/tools"
cp "$REPO/immutable/tools/mkupdate.sh" "$T_TMP/repo/immutable/tools/"
if "$T_TMP/repo/immutable/tools/mkupdate.sh" -k "$T_TMP/k.key" -o "$T_TMP/pub" "$T_TMP/test.iso" >/dev/null 2>&1; then
	t_pass "mkupdate.sh publishes the test ISO"
else
	t_fail "mkupdate.sh publishes the test ISO"
fi
printf 'URL=file://%s/pub\n' "$T_TMP" >"$D77_CONF_ETC"
t_eq "d77-update accepts what mkupdate.sh published" "available 20261103.1" "$(check)"

# Upload (-u) to a destination laid out like SourceForge's: the project
# folder exists, immutable/ and everything below it do not yet.
mkdir -p "$T_TMP/sf"
if "$T_TMP/repo/immutable/tools/mkupdate.sh" -k "$T_TMP/k.key" -o "$T_TMP/pub2" \
	-u "$T_TMP/sf/immutable" "$T_TMP/test.iso" >/dev/null 2>&1; then
	t_pass "mkupdate.sh uploads to a destination without the channel folders"
else
	t_fail "mkupdate.sh uploads to a destination without the channel folders"
fi
printf 'URL=file://%s/sf/immutable\n' "$T_TMP" >"$D77_CONF_ETC"
t_eq "d77-update accepts what mkupdate.sh uploaded" "available 20261103.1" "$(check)"
t_ok "root.sqfs uploaded" test -s "$T_TMP/sf/immutable/x86_64/plasma/20261103.1/root.sqfs"
# SourceForge's rsync 3.1.4 refuses --mkpath, and a newer local rsync would
# hide the problem from the upload test above.
code=$(grep -v '^[[:space:]]*#' "$REPO/immutable/tools/mkupdate.sh")
t_no "the upload never uses --mkpath" grep -q -- '--mkpath' <<<"$code"

t_done
