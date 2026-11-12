#!/bin/bash
# check.sh: fast checks of the immutable tooling, no build and no root needed.
#
#   immutable/tools/check.sh
#
# Runs shellcheck and a syntax check on every script of the immutable system,
# then the tests in immutable/tests/. Prints one PASS or FAIL line per check
# and a summary; exits 1 if anything failed. Takes a few seconds: run it
# before every commit. Needs shellcheck, minisign, jq, curl, xorriso,
# squashfs-tools, xdelta3 and grub-editenv (sudo xbps-install shellcheck
# minisign jq curl xorriso squashfs-tools xdelta3 grub).

set -u
cd "$(dirname "$0")/../.." || exit 2
failed=0
pass() { echo "PASS  $*"; }
fail() { echo "FAIL  $*"; failed=1; }

# Scripts of the immutable system: shebang scripts under immutable/ and the
# live-layer dracut module, plus the bash libraries sourced by mkd77/mklive.
mapfile -t scripts < <(
	{
		grep -rlE '^#!/bin/(ba)?sh' immutable dracut/live-layer
		printf '%s\n' immutable/accounts.sh immutable/build.sh immutable/tests/lib.sh
	} | sort -u
)

if command -v shellcheck >/dev/null; then
	for f in "${scripts[@]}"; do
		shell=bash
		head -n 1 "$f" | grep -q '^#!/bin/sh' && shell='sh'
		if out=$(shellcheck -s "$shell" "$f" 2>&1); then
			pass "shellcheck $f"
		else
			fail "shellcheck $f"
			printf '%s\n' "$out" | sed 's/^/      /'
		fi
	done
else
	fail "shellcheck is not installed (sudo xbps-install shellcheck)"
fi

for f in "${scripts[@]}"; do
	shell=bash
	head -n 1 "$f" | grep -q '^#!/bin/sh' && shell='sh'
	if out=$("$shell" -n "$f" 2>&1); then pass "syntax $f"; else fail "syntax $f: $out"; fi
done
# Inherited build scripts the immutable tooling hooks into.
for f in mkd77.sh lib.sh; do
	if out=$(bash -n "$f" 2>&1); then pass "syntax $f"; else fail "syntax $f: $out"; fi
done
if out=$(bash -O extglob -n mklive.sh 2>&1); then pass "syntax mklive.sh"; else fail "syntax mklive.sh: $out"; fi

for t in immutable/tests/test-*.sh; do
	out=$(bash "$t" 2>&1)
	status=$?
	printf '%s\n' "$out"
	[ "$status" -eq 0 ] || failed=1
done

echo
if [ "$failed" -eq 0 ]; then
	echo "ALL CHECKS PASSED"
else
	echo "SOME CHECKS FAILED"
fi
exit "$failed"
