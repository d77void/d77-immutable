#!/bin/bash
# vm-delta-case.sh: the pieces of the delta update case of vm-failure-tests.sh,
# sourced by it and by immutable/tests/test-vmdelta.sh.
#
# The case runs the update client of the image under test, inside the VM, on a
# local signed "server" on the d77 partition (file:// URL, a throwaway key):
#   - the running system claims to be an older version (DELTA_FROM), so the
#     version the ISO carries counts as an update;
#   - the server offers no root.sqfs at all, only a delta from DELTA_FROM:
#     if d77-update does not rebuild the image through it, the update fails;
#   - the delta is between two identical images (the one in slot A), so it is
#     tiny and the case is quick; what it proves is the integration inside the
#     real image: its d77-update, its xdelta3, loop mounts, the slot swap.
# What a delta of a real size does is tested elsewhere (PLANO.md, "Deltas").

DELTA_FROM=20200101.1
DELTA_SVC=d77-delta-test

# delta_server_build <root.sqfs> <server dir> <key dir>: writes the signed
# server tree for the image's own version and test.pub in <server dir>;
# prints the version.
delta_server_build() {
	local img=$1 srv=$2 keys=$3 ver size sha dsize dsha d
	ver=$(unsquashfs -cat "$img" usr/lib/d77void-os-release 2>/dev/null |
		sed -n 's/^IMAGE_VERSION="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' | tail -n 1)
	[[ $ver =~ ^[0-9]{8}\.[1-9][0-9]*$ ]] || { echo "no IMAGE_VERSION in $img" >&2; return 1; }
	d=$srv/x86_64/plasma/$ver
	mkdir -p "$d" "$keys"
	# -E: Ed25519 key (minisign 2.0 defaults to post-quantum keys, signatures in .minisig2)
	{ minisign -G -E -W -f -p "$srv/test.pub" -s "$keys/test.key" ||
		minisign -G -W -f -p "$srv/test.pub" -s "$keys/test.key"; } >/dev/null 2>&1 || return 1
	xdelta3 -e -f -0 -S none -s "$img" "$img" "$d/delta-$DELTA_FROM.xd3" || return 1
	size=$(stat -c %s "$img") sha=$(sha256sum "$img" | cut -d' ' -f1)
	dsize=$(stat -c %s "$d/delta-$DELTA_FROM.xd3") dsha=$(sha256sum "$d/delta-$DELTA_FROM.xd3" | cut -d' ' -f1)
	cat >"$d/manifest.json" <<-JSON
	{
	  "schema": 1,
	  "version": "$ver",
	  "published": "2026-01-01T00:00:00Z",
	  "arch": "x86_64",
	  "variant": "plasma",
	  "files": {
	    "root": { "name": "root.sqfs", "size": $size, "sha256": "$sha" }
	  },
	  "deltas": [
	    { "from": "$DELTA_FROM", "name": "delta-$DELTA_FROM.xd3", "size": $dsize, "sha256": "$dsha" }
	  ]
	}
	JSON
	printf '{ "schema": 1, "version": "%s", "arch": "x86_64", "variant": "plasma" }\n' "$ver" >"$srv/x86_64/plasma/latest.json"
	minisign -S -s "$keys/test.key" -m "$d/manifest.json" -t "d77void x86_64/plasma $ver manifest" >/dev/null &&
		minisign -S -s "$keys/test.key" -m "$srv/x86_64/plasma/latest.json" -t "d77void x86_64/plasma $ver latest" >/dev/null || return 1
	echo "$ver"
}

# delta_guest_install <mounted d77 partition>: makes the next boot run the
# update once, 30 s after boot, with the test key, and log to the partition
# (delta-test.log). All in the persistent /etc upper, as a user's changes
# would be; delta_guest_remove undoes it.
delta_guest_install() {
	local u=$1/state/etc/upper
	mkdir -p "$u/d77" "$u/sv/$DELTA_SVC" "$u/runit/runsvdir/default"
	printf 'URL=file:///run/d77/disk/testsrv\n' >"$u/d77/update.conf"
	printf 'NAME="d77void"\nID=void\nIMAGE_ID="d77void-plasma"\nIMAGE_VERSION="%s"\n' "$DELTA_FROM" >"$u/os-release"
	cat >"$u/sv/$DELTA_SVC/run" <<-'RUN'
	#!/bin/sh
	exec >/run/d77/disk/delta-test.log 2>&1
	sleep 30
	echo "start $(date)"
	D77_KEY=/run/d77/disk/testsrv/test.pub /usr/bin/d77-update stage
	echo "exit=$?"
	echo "end $(date)"
	sync
	exec sleep 86400
	RUN
	chmod 755 "$u/sv/$DELTA_SVC/run"
	ln -sf "/etc/sv/$DELTA_SVC" "$u/runit/runsvdir/default/$DELTA_SVC"
}

delta_guest_remove() { # <mounted d77 partition>
	local u=$1/state/etc/upper
	rm -rf "$u/sv/$DELTA_SVC" "$u/runit/runsvdir/default/$DELTA_SVC" "$u/d77/update.conf" "$u/os-release" \
		"$1/testsrv" "$1/delta-test.log"
	# Directories this case created, if nothing else is in them.
	rmdir "$u/d77" "$u/sv" "$u/runit/runsvdir/default" "$u/runit/runsvdir" "$u/runit" 2>/dev/null || true
}
