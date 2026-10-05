#!/bin/bash
# validar-passo1.sh: runs immutable/tools/VALIDAR-PASSO1.md, steps 2 to 6,
# unattended, on the build machine.
#
#   immutable/tools/validar-passo1.sh [-d AAAAMMDD]
#
# Two real Plasma builds ($D.1 without an account seed, $D.2 with the seed
# the first one produced), mkupdate.sh on both, its refusal to republish,
# and what the image carries for d77-update. Needs passwordless sudo and the
# update key without a password (~/.minisign/d77void-update.key). Writes the
# logs and a summary under build/validar-passo1/<date>/ and prints one PASS
# or FAIL line per check; exits 1 if any failed. Leaves the account seed in
# immutable/accounts/ for review and commit. Step 1 (creating the key),
# step 7 (uploading to SourceForge) and booting the image are not done here.

set -u

KEY=${KEY:-$HOME/.minisign/d77void-update.key}
PUB=immutable/keys/d77void-update.pub
D77REPO=https://sourceforge.net/projects/d77void/files/d77void-repo
CHANNEL=x86_64/plasma
SEED=immutable/accounts/$CHANNEL

failed=0
pass() { echo "PASS  $*"; }
fail() { echo "FAIL  $*"; failed=1; }

# preflight <repo dir>: what has to hold before the first build. One line
# per problem on stdout; nothing when all is well.
preflight() {
	local repo=$1
	[ -r "$KEY" ] || echo "no readable update key at $KEY"
	[ -s "$repo/$PUB" ] || echo "no public key at $PUB"
	[ ! -e "$repo/$SEED" ] || echo "an account seed already exists in $SEED; the first build must run without one"
	local free
	free=$(df -Pk "$repo" | awk 'NR == 2 { print int($4 / 1048576) }')
	[ "${free:-0}" -ge 20 ] || echo "only ${free:-0} GB free, at least 20 GB needed"
}

# updater_checks <unpacked image root> <public key>: what the image carries
# for d77-update (runbook step 6, without booting).
updater_checks() {
	local root=$1 pub=$2
	[ -x "$root/usr/bin/d77-update" ] && pass "image: d77-update installed" ||
		fail "image: no executable /usr/bin/d77-update"
	local ch
	ch=$(sed -n 's/^CHANNEL=//p' "$root/usr/share/d77/update.conf" 2>/dev/null)
	[ "$ch" = "$CHANNEL" ] && pass "image: CHANNEL=$ch" || fail "image: CHANNEL is '$ch', not $CHANNEL"
	cmp -s "$root/usr/share/d77/d77void-update.pub" "$pub" &&
		pass "image: carries the update public key" ||
		fail "image: public key missing or different from $pub"
}

# latest_version <latest.json>: the version it points to.
latest_version() { jq -r '.version // empty' "$1" 2>/dev/null; }

# build <release> <log>: one Plasma build; prints the ISO's path.
build() {
	local release=$1 log=$2 iso
	# shellcheck disable=SC2024 # the log is meant to belong to the user, not root
	sudo ./mkd77.sh -d "${release%%.*}" -R "$release" -r "$D77REPO" -b plasma -- -T d77void \
		>"$log" 2>&1 </dev/null ||
		return 1
	iso=d77void-live-x86_64-${release%%.*}-plasma.iso
	[ -f "$iso" ] || return 1
	sudo mv "$iso" "${iso%.iso}-${release##*.}.iso" || return 1
	echo "${iso%.iso}-${release##*.}.iso"
}

# Tests source this file with D77_SOURCED=1 to get only the functions.
[ "${D77_SOURCED:-}" = 1 ] && return 0

D=$(date -u +%Y%m%d)
while getopts d: opt; do
	case $opt in
		d) D=$OPTARG ;;
		*) sed -n '2,15s/^# \{0,1\}//p' "$0"; exit 2 ;;
	esac
done
cd "$(dirname "$0")/../.." || exit 2
OUT=build/validar-passo1/$D
mkdir -p "$OUT"
SUMMARY=$OUT/summary.txt
exec > >(tee "$SUMMARY") 2>&1

echo "validar-passo1: $D, commit $(git rev-parse --short HEAD), $(date -u '+%F %T UTC')"

problems=$(preflight "$PWD")
if [ -n "$problems" ]; then
	while IFS= read -r p; do fail "preflight: $p"; done <<<"$problems"
	exit 1
fi
pass "preflight: key, public key, no seed, free space"

# Step 2: first build, without a seed.
if ISO1=$(build "$D.1" "$OUT/build-1.log"); then
	pass "step 2: build $D.1 ($ISO1)"
else
	fail "step 2: build $D.1 failed, see $OUT/build-1.log"; exit 1
fi
immutable/tools/check-update-build.sh "$ISO1" "$D.1" >"$OUT/check-1.txt" 2>&1 &&
	pass "step 2: check-update-build $D.1" || fail "step 2: check-update-build $D.1, see $OUT/check-1.txt"

# Step 3: the update for $D.1, its signatures and the account seed.
REL=release-updates/$CHANNEL
if immutable/tools/mkupdate.sh -k "$KEY" "$ISO1" >"$OUT/mkupdate-1.log" 2>&1; then
	pass "step 3: mkupdate $D.1"
else
	fail "step 3: mkupdate $D.1 failed, see $OUT/mkupdate-1.log"; exit 1
fi
for f in "$REL/$D.1/manifest.json" "$REL/latest.json"; do
	minisign -Vqm "$f" -p "$PUB" && pass "step 3: signature of $f" || fail "step 3: signature of $f"
done
[ -s "$SEED/passwd" ] && [ -s "$SEED/group" ] && pass "step 3: account seed written" ||
	fail "step 3: no account seed in $SEED"
xorriso -osirrox on -indev "$ISO1" -extract /LiveOS/squashfs.img "$OUT/r1.sqfs" >/dev/null 2>&1
cmp -s "$OUT/r1.sqfs" "$REL/$D.1/root.sqfs" && pass "step 3: published root.sqfs is the ISO's" ||
	fail "step 3: published root.sqfs differs from the ISO's"
rm -f "$OUT/r1.sqfs"

# Step 4: second build, with the seed: every account must keep its number.
if ISO2=$(build "$D.2" "$OUT/build-2.log"); then
	pass "step 4: build $D.2 with the seed ($ISO2)"
else
	grep -q 'accounts: the image changed system accounts' "$OUT/build-2.log" &&
		fail "step 4: the build changed system accounts, see $OUT/build-2.log" ||
		fail "step 4: build $D.2 failed, see $OUT/build-2.log"
	exit 1
fi
immutable/tools/check-update-build.sh "$ISO2" "$D.2" "$SEED" >"$OUT/check-2.txt" 2>&1 &&
	pass "step 4: check-update-build $D.2 with the seed" ||
	fail "step 4: check-update-build $D.2, see $OUT/check-2.txt"
new=$(grep -o '(new: [^)]*)' "$OUT/check-2.txt" | tr '\n' ' ')
[ -n "$new" ] && echo "      accounts new in $D.2: $new"

# Step 5: a published version is never republished; the newer one is.
if immutable/tools/mkupdate.sh -k "$KEY" "$ISO1" >"$OUT/mkupdate-again.log" 2>&1; then
	fail "step 5: mkupdate republished $D.1"
else
	grep -q 'already exists' "$OUT/mkupdate-again.log" && pass "step 5: $D.1 not republished" ||
		fail "step 5: mkupdate $D.1 failed for another reason, see $OUT/mkupdate-again.log"
fi
immutable/tools/mkupdate.sh -k "$KEY" "$ISO2" >"$OUT/mkupdate-2.log" 2>&1 &&
	pass "step 5: mkupdate $D.2" || fail "step 5: mkupdate $D.2, see $OUT/mkupdate-2.log"
v=$(latest_version "$REL/latest.json")
[ "$v" = "$D.2" ] && pass "step 5: latest.json points to $v" || fail "step 5: latest.json points to '$v'"

# Step 6, without booting: what the image carries for d77-update.
xorriso -osirrox on -indev "$ISO2" -extract /LiveOS/squashfs.img "$OUT/r2.sqfs" >/dev/null 2>&1
rm -rf "$OUT/r2"
unsquashfs -no-progress -no-xattrs -d "$OUT/r2" "$OUT/r2.sqfs" \
	usr/bin/d77-update usr/share/d77 >/dev/null 2>&1
updater_checks "$OUT/r2" "$PUB"
rm -rf "$OUT/r2" "$OUT/r2.sqfs"

echo
for iso in "$ISO1" "$ISO2"; do
	echo "      $(sha256sum "$iso" | cut -d' ' -f1)  $(stat -c %s "$iso") bytes  $iso"
done
[ "$failed" = 0 ] && echo "ALL STEPS PASSED" || echo "SOME STEPS FAILED"
exit "$failed"
