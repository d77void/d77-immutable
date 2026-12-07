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

# minisign 2.0 makes post-quantum keys by default (signatures in .minisig2);
# our update keys are Ed25519 (.minisig), which older minisign also reads.
keygen() { minisign -G -E -W -f -p "$1" -s "$2" >/dev/null 2>&1 || minisign -G -W -f -p "$1" -s "$2" >/dev/null; }
keygen "$T_TMP/k.pub" "$T_TMP/k.key"
keygen "$T_TMP/other.pub" "$T_TMP/other.key"
keygen "$T_TMP/ci.pub" "$T_TMP/ci.key"
# Everything below needs minisign to sign: say plainly if this one cannot.
echo probe >"$T_TMP/probe"
if sign_out=$(minisign -S -s "$T_TMP/k.key" -m "$T_TMP/probe" -t probe 2>&1) && [ -s "$T_TMP/probe.minisig" ]; then
	t_pass "minisign signs a file ($(minisign -v 2>&1 | head -n 1))"
else
	t_fail "minisign cannot sign here ($(minisign -v 2>&1 | head -n 1)): $sign_out $(find "$T_TMP" -maxdepth 1 -printf "%f ")"
	t_done
fi
D77_KEY="$T_TMP/k.pub $T_TMP/ci.pub"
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
publish 20261102.1 "" "$T_TMP/ci.key"
t_eq "the second trusted key is accepted too" "available 20261102.1" "$(check)"
( D77_KEY="$T_TMP/missing.pub $T_TMP/ci.pub"; t_eq "a missing key file is skipped" "available 20261102.1" "$(check)" )
( D77_KEY=$T_TMP/k.pub; t_no "a key not in the list is not trusted" check )
publish 20261102.1 "d77void x86_64/niri 20261102.1 latest"
t_no "latest.json signed for another channel refused" check
publish 20261102.1 "d77void x86_64/plasma 20261102.1 manifest"
t_no "manifest signature used as latest refused" check
publish 20261102.1 "d77void x86_64/plasma 20261102.1 latest" "" aarch64
t_no "latest.json for another architecture refused" check
rm -rf "${T_TMP:?}/srv"
t_no "unreachable server is an error" check

publish 20261102.1
echo 'POLICY=disabled' >"$D77_CONF_ETC"
t_eq "POLICY=disabled checks nothing" disabled "$(check)"
echo 'POLICY=sometimes' >"$D77_CONF_ETC"
t_no "unknown POLICY refused" check
echo 'CHANNEL=../../etc' >"$D77_CONF_ETC"
t_no "invalid CHANNEL refused" check
rm "$D77_CONF_ETC"
( D77_KEY="$T_TMP/missing.pub $T_TMP/missing2.pub"; t_no "missing key refused" check )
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

# stage: from what mkupdate.sh published in $T_TMP/pub (20261103.1) into a
# fake d77 partition, running 20261101.1 from slot A. Mounting needs root, so
# the image is opened with unsquashfs here.
# shellcheck disable=SC2317,SC2329 # called by extract_boot in d77-update
open_image() { rmdir "$2" && unsquashfs -q -d "$2" "$1" >/dev/null; }
# shellcheck disable=SC2317,SC2329
close_image() { :; }
printf 'URL=file://%s/pub\n' "$T_TMP" >"$D77_CONF_ETC"
D77_DISK=$T_TMP/disk D77_RUN=$T_TMP/run D77_CMDLINE=$T_TMP/cmdline D77_GRUBENVS=$T_TMP/disk/boot/grub/grubenv
genv=$D77_GRUBENVS
# fresh_disk: slot A installed and confirmed, slot B empty.
fresh_disk() {
	rm -rf "$D77_DISK" "$D77_RUN"
	mkdir -p "$D77_DISK/slots/A" "$D77_DISK/boot/grub"
	echo old >"$D77_DISK/slots/A/root.sqfs"
	grub-editenv "$genv" create; grub-editenv "$genv" set d77_slot=A
	echo "BOOT_IMAGE=/slots/A/vmlinuz root=d77:UUID=1 d77.slot=A quiet" >"$D77_CMDLINE"
}
# Output and errors; the "downloading" progress line is kept apart in
# $T_TMP/stage.note so the results compare exactly.
stage() {
	local rc
	# Under the same "set -euo pipefail" as the installed script: a command
	# whose failure is harmless must not end the update (20261109.1 died
	# after every whole-image download, on the wait for a killed job).
	# Not "(...) || rc=$?": bash ignores "set -e" in a command followed by ||.
	(set -euo pipefail; cmd_stage) 2>"$T_TMP/stage.err"
	rc=$?
	grep -v '^d77-update: downloading ' "$T_TMP/stage.err"
	grep '^d77-update: downloading ' "$T_TMP/stage.err" >"$T_TMP/stage.note"
	return "$rc"
}
genv_list() { grub-editenv "$genv" list | grep -v '=$' | tr '\n' ' '; }
B=$D77_DISK/slots/B pub=$T_TMP/pub/x86_64/plasma/20261103.1

fresh_disk
echo 'POLICY=check' >>"$D77_CONF_ETC"
t_eq "POLICY=check only reports" "available 20261103.1" "$(stage)"
t_no "and downloads nothing" test -e "$B/root.sqfs"
t_eq "and leaves the version for the Plasma notice" 20261103.1 "$(cat "$D77_RUN/update-available" 2>/dev/null)"
t_eq "stage --now downloads even so" "staged 20261103.1" "$(D77_NOW=1 stage)"
t_no "and the notice is no longer needed" test -e "$D77_RUN/update-available"
fresh_disk
printf 'URL=file://%s/pub\n' "$T_TMP" >"$D77_CONF_ETC"
t_ok "stage --now is accepted (then needs root)" grep -q 'must run as root' <<<"$(bash "$REPO/immutable/d77-update" stage --now 2>&1)"
t_no "stage with another option is refused" bash "$REPO/immutable/d77-update" stage --bogus

t_eq "stage downloads the new version" "staged 20261103.1" "$(stage)"
t_ok "the download is logged when it starts" grep -qx 'd77-update: downloading 20261103.1: [0-9]* MiB' "$T_TMP/stage.note"
t_ok "image in the inactive slot" cmp -s "$pub/root.sqfs" "$B/root.sqfs"
t_eq "kernel extracted from the image" k "$(cat "$B/vmlinuz" 2>/dev/null)"
t_eq "initramfs extracted from the image" i "$(cat "$B/initramfs" 2>/dev/null)"
t_ok "manifest written to the slot" cmp -s "$pub/manifest.json" "$B/manifest.json"
t_eq "GRUB asked to try slot B once" "d77_slot=A d77_try=B " "$(genv_list)"
t_eq "update-ready left for the notification" 20261103.1 "$(cat "$D77_RUN/update-ready" 2>/dev/null)"
t_eq "no partial files left" "" "$(cd "$B" && ls -- *.part *.new 2>/dev/null)"
t_eq "the running slot is untouched" old "$(cat "$D77_DISK/slots/A/root.sqfs")"
touch -d '2000-01-01' "$B/root.sqfs"
t_eq "a second run sees it is staged" "staged 20261103.1" "$(stage)"
t_eq "and downloads nothing again" 2000 "$(date -r "$B/root.sqfs" +%Y)"

# Never over the slot to fall back to.
fresh_disk
grub-editenv "$genv" set d77_slot=B d77_trying=A
t_no "refused while the running slot is on trial" stage
t_no "and the other slot is left alone" test -e "$B/manifest.json"

# A newer version replaces one staged and not booted yet.
fresh_disk
mkdir -p "$B"; echo '{"version": "20261102.1"}' >"$B/manifest.json"; grub-editenv "$genv" set d77_try=B
t_eq "an older staged version is replaced" "staged 20261103.1" "$(stage)"
t_ok "with the new image" cmp -s "$pub/root.sqfs" "$B/root.sqfs"

# Interrupted download: resumed, then verified.
fresh_disk
mkdir -p "$B"; head -c 1000 "$pub/root.sqfs" >"$B/root.sqfs.20261103.1.part"; echo 1000 >"$B/root.sqfs.20261103.1.part.ok"
echo stale >"$B/root.sqfs.20261020.1.part"
t_eq "a partial download is resumed" "staged 20261103.1" "$(stage)"
t_ok "the resumed download is logged with where it starts" grep -qx 'd77-update: downloading 20261103.1: resuming at 0 of [0-9]* MiB' "$T_TMP/stage.note"
t_ok "and the result is the published image" cmp -s "$pub/root.sqfs" "$B/root.sqfs"
t_no "parts of other versions removed" test -e "$B/root.sqfs.20261020.1.part"

# A forced reboot left garbage past what was on disk: cut back, then resumed.
damaged_part() { # <good bytes> <garbage bytes>
	fresh_disk
	mkdir -p "$B"
	{ head -c "$1" "$pub/root.sqfs"; head -c "$2" /dev/zero | tr '\000' 'x'; } >"$B/root.sqfs.20261103.1.part"
}
t_ok "the test image is big enough" test "$(stat -c %s "$pub/root.sqfs")" -gt 3000
damaged_part 2000 500; echo 2000 >"$B/root.sqfs.20261103.1.part.ok"
t_eq "garbage past the recorded size is dropped" "staged 20261103.1" "$(stage)"
t_ok "and the result is the published image" cmp -s "$pub/root.sqfs" "$B/root.sqfs"
t_ok "the cut is logged" grep -q 'dropping 0 MiB not known to be on disk' "$T_TMP/stage.note"
t_no "the record is removed once downloaded" test -e "$B/root.sqfs.20261103.1.part.ok"
damaged_part 2000 500
t_eq "without a record, the download starts over" "staged 20261103.1" "$(stage)"
t_ok "from the start" grep -qx 'd77-update: downloading 20261103.1: [0-9]* MiB' "$T_TMP/stage.note"
t_ok "and the result is the published image" cmp -s "$pub/root.sqfs" "$B/root.sqfs"
damaged_part 2000 500; echo 2500 >"$B/root.sqfs.20261103.1.part.ok"
t_no "a record that trusts the garbage fails the SHA-256 (the cut is what helps)" stage
damaged_part "$(stat -c %s "$pub/root.sqfs")" 500; echo 99999 >"$B/root.sqfs.20261103.1.part.ok"
t_eq "a part longer than the image starts over" "staged 20261103.1" "$(stage)"
t_ok "and the result is the published image" cmp -s "$pub/root.sqfs" "$B/root.sqfs"
fresh_disk; mkdir -p "$B"; cp "$pub/root.sqfs" "$B/root.sqfs.20261103.1.part"; stat -c %s "$pub/root.sqfs" >"$B/root.sqfs.20261103.1.part.ok"
t_eq "a part already complete is only verified" "staged 20261103.1" "$(stage)"
t_ok "the trap of the work folder runs only in its own process" grep -q 'BASHPID' <<<"$(declare -f cmd_stage)"
echo 'junk' >"$T_TMP/p.ok"; head -c 100 /dev/zero >"$T_TMP/p"
t_eq "a damaged record counts as nothing" 0 "$(durable_size "$T_TMP/p")"
echo 999 >"$T_TMP/p.ok"
t_eq "a record bigger than the file keeps the file" 100 "$(durable_size "$T_TMP/p")"
t_eq "no file, nothing kept" 0 "$(durable_size "$T_TMP/missing")"
( D77_DURABLE_EVERY=0.2; keep_durable "$T_TMP/p" & kd=$!; sleep 1; kill "$kd"; wait "$kd" 2>/dev/null )
t_eq "the background record follows the file" 100 "$(cat "$T_TMP/p.ok")"
rm -f "$T_TMP/p" "$T_TMP/p.ok"

# A damaged image on the server is refused and nothing is left to boot.
fresh_disk
cp -R "$T_TMP/pub" "$T_TMP/bad"
printf 'URL=file://%s/bad\n' "$T_TMP" >"$D77_CONF_ETC"
img=$T_TMP/bad/x86_64/plasma/20261103.1/root.sqfs
printf '%s' "$(head -c 100 "$img" | tail -c 1 | tr '\000-\377' '\001-\377\000')" |
	dd of="$img" bs=1 seek=99 conv=notrunc status=none
t_eq "damaged image keeps its size" "$(stat -c %s "$pub/root.sqfs")" "$(stat -c %s "$img")"
t_no "damaged image refused" stage
t_ok "for its SHA-256" grep -q 'does not match its SHA-256' <<<"$(stage)"
head -c 1000 "$pub/root.sqfs" >"$img"
t_ok "a truncated image refused for its size" grep -q 'has the wrong size' <<<"$(stage)"
t_no "no manifest, so the slot is not offered" test -e "$B/manifest.json"
t_eq "GRUB not asked to try anything" "d77_slot=A " "$(genv_list)"
t_eq "the damaged download is deleted" "" "$(cd "$B" && ls -- *.part 2>/dev/null)"

# An image whose own os-release names another version is refused.
fresh_disk
rm -rf "$T_TMP/bad"; cp -R "$T_TMP/pub" "$T_TMP/bad"
( D77_SOURCED=1; extract_boot "$pub/root.sqfs" "$T_TMP" 20261199.1 ) 2>"$T_TMP/err"
t_ok "image claiming another version refused" grep -q "says it is version '20261103.1'" "$T_TMP/err"

# A manifest that breaks the rules is refused even when signed.
d=$T_TMP/bad/x86_64/plasma/20261103.1
jq '.files.root.name = "../../etc/passwd"' "$pub/manifest.json" >"$d/manifest.json"
rm -f "$d/manifest.json.minisig"
minisign -S -s "$T_TMP/k.key" -m "$d/manifest.json" -t "d77void x86_64/plasma 20261103.1 manifest" >/dev/null
t_no "signed manifest with another file name refused" stage
cp "$pub/manifest.json" "$d/manifest.json"; rm -f "$d/manifest.json.minisig"
minisign -S -s "$T_TMP/k.key" -m "$d/manifest.json" -t "d77void x86_64/plasma 20261102.1 manifest" >/dev/null
t_no "manifest signed for another version refused" stage

# stage_awake: stage runs again under an elogind inhibitor, once.
mkdir -p "$T_TMP/bin"
printf '#!/bin/sh\nprintf "%%s\\n" "$@" >"%s/inhibit-args"; echo "D77_INHIBITED=$D77_INHIBITED" >>"%s/inhibit-args"\n' "$T_TMP" "$T_TMP" >"$T_TMP/bin/elogind-inhibit"
chmod +x "$T_TMP/bin/elogind-inhibit"
# shellcheck disable=SC2030,SC2031 # PATH changed only inside the test subshell
( PATH=$T_TMP/bin:$PATH; unset D77_INHIBITED; stage_awake /usr/bin/d77-update; echo "not reached" >"$T_TMP/reached" )
t_ok "stage re-runs under elogind-inhibit" test -s "$T_TMP/inhibit-args"
t_no "and does not go on in the first run" test -e "$T_TMP/reached"
t_ok "blocking sleep and idle" grep -qx -- '--what=sleep:idle' "$T_TMP/inhibit-args"
t_ok "as a block, not a delay" grep -qx -- '--mode=block' "$T_TMP/inhibit-args"
t_ok "running this script's stage" grep -qx '/usr/bin/d77-update' "$T_TMP/inhibit-args"
t_ok "marked as inhibited, so only once" grep -qx 'D77_INHIBITED=1' "$T_TMP/inhibit-args"
rm -f "$T_TMP/inhibit-args"
# shellcheck disable=SC2030,SC2031
( PATH=$T_TMP/bin:$PATH; D77_INHIBITED=1; stage_awake /usr/bin/d77-update; echo yes >"$T_TMP/reached" )
t_ok "already inhibited: goes on" test -s "$T_TMP/reached"
t_no "without inhibiting again" test -e "$T_TMP/inhibit-args"

# A mirror that drops the connection is retried, resuming.
fb=$(declare -f fetch_big)
t_ok "large downloads retry any error" grep -q -- '--retry-all-errors' <<<"$fb"
t_ok "and resume where they stopped" grep -q -- '-C -' <<<"$fb"
t_ok "for about 5 minutes (10 tries, 30 s apart)" grep -q -- '--retry 10 .*--retry-delay 30' <<<"$fb"
# The progress meter shows on a terminal (or when asked), never in the service's log.
# shellcheck disable=SC2317,SC2329 # called by fetch_big
curl() { echo "$*" >"$T_TMP/curl-args"; }
D77_PROGRESS=always fetch_big https://example/img "$T_TMP/f"
t_ok "progress asked for: curl is not silent" grep -q -- '^-fSL ' "$T_TMP/curl-args"
D77_PROGRESS=never fetch_big https://example/img "$T_TMP/f"
t_ok "progress refused: curl is silent" grep -q -- '^-fsSL ' "$T_TMP/curl-args"
D77_PROGRESS=auto fetch_big https://example/img "$T_TMP/f" 2>/dev/null
t_ok "automatic, stderr not a terminal (the service's log): silent" grep -q -- '^-fsSL ' "$T_TMP/curl-args"
fetch_big https://example/img "$T_TMP/f" 2>/dev/null
t_ok "the default is automatic" grep -q -- '^-fsSL ' "$T_TMP/curl-args"
t_ok "the retries, resume and stall limit are unchanged" grep -q -- '--retry 10 --retry-all-errors --retry-delay 30 --speed-limit 1024 --speed-time 120 -C -' "$T_TMP/curl-args"
unset -f curl
curl_help=$(curl --help all 2>/dev/null)
[[ $curl_help == *--retry-all-errors* ]] &&
	t_pass "this curl knows --retry-all-errors" || t_fail "this curl lacks --retry-all-errors"

# Deltas: mkupdate.sh publishes them, d77-update uses them. Three versions
# sharing a large file, as real images share most of their blocks.
head -c 300000 /dev/urandom >"$T_TMP/big"
mkiso() { # <version>: $T_TMP/d-<version>.iso
	local r=$T_TMP/d-root-$1 i=$T_TMP/d-iso-$1
	mkdir -p "$r/usr/lib" "$r/etc" "$r/boot" "$i/LiveOS"
	printf 'NAME="d77void"\nIMAGE_ID="d77void-plasma"\nIMAGE_VERSION="%s"\n' "$1" >"$r/usr/lib/d77void-os-release"
	printf 'root:x:0:0::/root:/bin/sh\n' >"$r/etc/passwd"
	printf 'root:x:0:\n' >"$r/etc/group"
	echo "k$1" >"$r/boot/vmlinuz-6.12.1_1"; echo "i$1" >"$r/boot/initramfs-6.12.1_1.img"
	cp "$T_TMP/big" "$r/usr/lib/big"
	mksquashfs "$r" "$i/LiveOS/squashfs.img" -quiet -noappend >/dev/null
	xorriso -as mkisofs -quiet -o "$T_TMP/d-$1.iso" -V T "$i" 2>/dev/null
}
mkupdate() { "$T_TMP/repo/immutable/tools/mkupdate.sh" -k "$T_TMP/k.key" "$@" 2>&1; }
if ! command -v xdelta3 >/dev/null; then
	t_fail "xdelta3 is not installed (sudo xbps-install xdelta3)"
	t_done
fi
for v in 20261110.1 20261117.1 20261124.1 20261201.1; do mkiso "$v"; done
dch=$T_TMP/dpub/x86_64/plasma
v1=$dch/20261110.1 v2=$dch/20261117.1 v3=$dch/20261124.1

mkupdate -o "$T_TMP/dpub" "$T_TMP/d-20261110.1.iso" >/dev/null
t_eq "a first version has no deltas" 0 "$(jq '.deltas | length' "$v1/manifest.json")"
out=$(mkupdate -o "$T_TMP/dpub" "$T_TMP/d-20261117.1.iso")
t_ok "the second version gets a delta from the first" test -s "$v2/delta-20261110.1.xd3"
t_eq "listed in its manifest" "20261110.1 delta-20261110.1.xd3" "$(jq -r '.deltas[] | "\(.from) \(.name)"' "$v2/manifest.json")"
t_eq "with its real size" "$(stat -c %s "$v2/delta-20261110.1.xd3")" "$(jq '.deltas[0].size' "$v2/manifest.json")"
t_eq "and SHA-256" "$(sha256sum "$v2/delta-20261110.1.xd3" | cut -d' ' -f1)" "$(jq -r '.deltas[0].sha256' "$v2/manifest.json")"
t_ok "the delta is much smaller than the image" test "$(($(stat -c %s "$v2/delta-20261110.1.xd3") * 4))" -lt "$(stat -c %s "$v2/root.sqfs")"
t_ok "the delta rebuilds the published image exactly" cmp -s "$v2/root.sqfs" <(xdelta3 -d -c -s "$v1/root.sqfs" "$v2/delta-20261110.1.xd3")
t_ok "a client without delta support still accepts the manifest" jq -e '.schema == 1 and (.files | keys) == ["root"]' "$v2/manifest.json"
cp -R "$T_TMP/dpub" "$T_TMP/dpub2"   # two versions, the newest with its delta
cp "$v1/root.sqfs" "$T_TMP/v1.sqfs"

# The machine: running 20261110.1 from slot A, 20261117.1 published.
delta_disk() { fresh_disk; cp "$T_TMP/v1.sqfs" "$D77_DISK/slots/A/root.sqfs"; }
running() { printf 'IMAGE_ID="d77void-plasma"\nIMAGE_VERSION="%s"\n' "$1" >"$T_TMP/os-release"; }
serve() { printf 'URL=file://%s\n' "$1" >"$D77_CONF_ETC"; }
running 20261110.1
t_eq "the delta listed for the running version" "delta-20261110.1.xd3" "$(manifest_delta "$v2/manifest.json" 20261110.1 | cut -d' ' -f1)"
t_eq "no delta listed for another version" "" "$(manifest_delta "$v2/manifest.json" 20261101.1)"
jq '.deltas[0].name = "../../../etc/passwd"' "$v2/manifest.json" >"$T_TMP/m.json"
t_eq "a delta with another file name is ignored" "" "$(manifest_delta "$T_TMP/m.json" 20261110.1)"
jq '.deltas[0].size = "big"' "$v2/manifest.json" >"$T_TMP/m.json"
t_eq "a delta with a bad size is ignored" "" "$(manifest_delta "$T_TMP/m.json" 20261110.1)"
jq '.deltas = "none"' "$v2/manifest.json" >"$T_TMP/m.json"
t_eq "a deltas list that is not a list is ignored" "" "$(manifest_delta "$T_TMP/m.json" 20261110.1)"

serve "$T_TMP/dpub2"; pub2=$T_TMP/dpub2/x86_64/plasma/20261117.1
delta_disk
t_eq "stage updates through the delta" "staged 20261117.1" "$(stage)"
t_ok "the log says a delta is being downloaded" grep -q '^d77-update: downloading 20261117.1: delta from 20261110.1, ' "$T_TMP/stage.note"
t_no "and the whole image is not" grep -qx 'd77-update: downloading 20261117.1: [0-9]* MiB' "$T_TMP/stage.note"
t_ok "the rebuilt image is the published one" cmp -s "$v2/root.sqfs" "$B/root.sqfs"
t_eq "kernel taken from the rebuilt image" k20261117.1 "$(cat "$B/vmlinuz" 2>/dev/null)"
t_ok "manifest written to the slot" cmp -s "$pub2/manifest.json" "$B/manifest.json"
t_eq "GRUB asked to try slot B once" "d77_slot=A d77_try=B " "$(genv_list)"
t_eq "nothing of the delta is left in the slot" "" "$(cd "$B" && ls -- delta.* *.part 2>/dev/null)"
t_ok "the running slot's image is untouched" cmp -s "$T_TMP/v1.sqfs" "$D77_DISK/slots/A/root.sqfs"

delta_disk
mkdir -p "$B"; head -c 1000 "$pub2/delta-20261110.1.xd3" >"$B/delta.20261117.1.part"; echo 1000 >"$B/delta.20261117.1.part.ok"
echo stale >"$B/delta.20261103.1.part"
t_eq "an interrupted delta download is resumed" "staged 20261117.1" "$(stage)"
t_ok "from where it stopped" grep -q 'delta from 20261110.1, resuming at 0 of' "$T_TMP/stage.note"
t_ok "and gives the published image" cmp -s "$v2/root.sqfs" "$B/root.sqfs"

delta_disk
running 20261101.1
t_eq "a machine on a version with no delta downloads the whole image" "staged 20261117.1" "$(stage)"
t_ok "as before" grep -qx 'd77-update: downloading 20261117.1: [0-9]* MiB' "$T_TMP/stage.note"
t_ok "and gets the published image" cmp -s "$v2/root.sqfs" "$B/root.sqfs"
running 20261110.1

delta_disk
mkdir -p "$B"; head -c 1000 "$pub2/root.sqfs" >"$B/root.sqfs.20261117.1.part"; echo 1000 >"$B/root.sqfs.20261117.1.part.ok"
t_eq "a whole-image download already under way goes on" "staged 20261117.1" "$(stage)"
t_no "without the delta" grep -q 'delta' "$T_TMP/stage.note"

# Every way a delta can fail ends in the whole image, never in a bad slot.
delta_disk; echo "not the published image" >"$D77_DISK/slots/A/root.sqfs"
t_eq "a running image that is not the published one: whole image" "staged 20261117.1" "$(stage)"
t_ok "said in the log" grep -q 'the delta did not give the published image' "$T_TMP/stage.note"
t_ok "and the result is the published image" cmp -s "$v2/root.sqfs" "$B/root.sqfs"

cp -R "$T_TMP/dpub2" "$T_TMP/dbad"; serve "$T_TMP/dbad"; bad=$T_TMP/dbad/x86_64/plasma/20261117.1
rm "$bad/delta-20261110.1.xd3"
delta_disk
t_eq "a delta no longer on the server: whole image" "staged 20261117.1" "$(stage)"
t_ok "said in the log" grep -q 'no delta from 20261110.1 on the server' "$T_TMP/stage.note"
t_ok "and the result is the published image" cmp -s "$v2/root.sqfs" "$B/root.sqfs"

cp "$pub2/delta-20261110.1.xd3" "$bad/"
printf 'XXXX' | dd of="$bad/delta-20261110.1.xd3" bs=1 seek=200 conv=notrunc status=none
delta_disk
t_eq "a damaged delta: whole image, in the same run" "staged 20261117.1" "$(stage)"
t_ok "said in the log" grep -q 'the delta arrived damaged' "$T_TMP/stage.note"
t_ok "and the result is the published image" cmp -s "$v2/root.sqfs" "$B/root.sqfs"

head -c 1000 "$pub2/root.sqfs" >"$bad/root.sqfs"
delta_disk
t_no "damaged delta and damaged image: nothing staged" stage
t_no "no manifest, so the slot is not offered" test -e "$B/manifest.json"
t_eq "GRUB not asked to try anything" "d77_slot=A " "$(genv_list)"
t_ok "the failed delta is remembered" test -e "$B/delta.20261117.1.failed"
cp "$pub2/delta-20261110.1.xd3" "$pub2/root.sqfs" "$bad/"
t_eq "the next run goes straight to the whole image" "staged 20261117.1" "$(stage)"
t_no "without trying the delta again" grep -q 'delta' "$T_TMP/stage.note"
t_no "and the reminder is gone once staged" test -e "$B/delta.20261117.1.failed"

# Publishing, continued: two deltas at most, only on the newest version.
out=$(mkupdate -o "$T_TMP/dpub" "$T_TMP/d-20261124.1.iso")
t_eq "the third version has deltas from the two before" "20261110.1 20261117.1 " "$(jq -r '.deltas[].from' "$v3/manifest.json" | tr '\n' ' ')"
t_no "and the second version's delta is removed" test -e "$v2/delta-20261110.1.xd3"
t_ok "but not its image" test -s "$v2/root.sqfs"
out=$(mkupdate -D 0 -o "$T_TMP/dpub" "$T_TMP/d-20261201.1.iso")
t_eq "-D 0 publishes no deltas" 0 "$(jq '.deltas | length' "$dch/20261201.1/manifest.json")"

# With -u the older images come from the server when they are not here, and
# the server keeps deltas only on the newest version.
mkdir -p "$T_TMP/dsf"
mkupdate -o "$T_TMP/o1" -u "$T_TMP/dsf" "$T_TMP/d-20261110.1.iso" >/dev/null
mkupdate -o "$T_TMP/o1" -u "$T_TMP/dsf" "$T_TMP/d-20261117.1.iso" >/dev/null
sf=$T_TMP/dsf/x86_64/plasma
t_ok "the delta is uploaded with the version" test -s "$sf/20261117.1/delta-20261110.1.xd3"
out=$(mkupdate -o "$T_TMP/o2" -u "$T_TMP/dsf" "$T_TMP/d-20261124.1.iso")
t_eq "deltas made from images fetched from the server" "20261110.1 20261117.1 " "$(jq -r '.deltas[].from' "$sf/20261124.1/manifest.json" | tr '\n' ' ')"
t_ok "both uploaded" test -s "$sf/20261124.1/delta-20261110.1.xd3" -a -s "$sf/20261124.1/delta-20261117.1.xd3"
t_no "the older version's delta is removed from the server" test -e "$sf/20261117.1/delta-20261110.1.xd3"
t_ok "and nothing else of it" test -s "$sf/20261117.1/root.sqfs" -a -s "$sf/20261117.1/manifest.json" -a -s "$sf/20261117.1/manifest.json.minisig"
t_ok "the first version is untouched too" test -s "$sf/20261110.1/root.sqfs"
serve "$T_TMP/dsf"; running 20261110.1
delta_disk
t_eq "a machine two versions behind updates through its delta" "staged 20261124.1" "$(stage)"
t_ok "from its own version" grep -q 'delta from 20261110.1, ' "$T_TMP/stage.note"
t_ok "to the published image" cmp -s "$sf/20261124.1/root.sqfs" "$B/root.sqfs"

# An older image that is not what its manifest says gives no delta, and the
# version is published all the same.
echo "bit rot" >>"$T_TMP/o2/x86_64/plasma/20261124.1/root.sqfs"
out=$(mkupdate -D 1 -o "$T_TMP/o2" -u "$T_TMP/dsf" "$T_TMP/d-20261201.1.iso")
t_ok "a damaged older image gives a warning" grep -q 'WARNING: no delta from 20261124.1' <<<"$out"
t_eq "and no delta" 0 "$(jq '.deltas | length' "$sf/20261201.1/manifest.json")"
t_ok "but the version is published" grep -q '"version": "20261201.1"' "$sf/latest.json"
running 20261101.1

# Not an installed system.
fresh_disk
echo "BOOT_IMAGE=/boot/vmlinuz root=live:CDLABEL=x" >"$D77_CMDLINE"
printf 'URL=file://%s/pub\n' "$T_TMP" >"$D77_CONF_ETC"
t_no "live session refused" stage

t_done
