#!/bin/bash
# mkupdate.sh: turns a d77void Immutable ISO into a signed update.
#
#   mkupdate.sh -k <minisign secret key> [-a <arch>] [-o <dir>] [-u <rsync dest>]
#               [-n <versions to keep>] [-D <deltas>] <iso>
#
# The ISO's LiveOS/squashfs.img is the slot's root.sqfs. Its version and
# variant come from IMAGE_VERSION and IMAGE_ID in the image's os-release
# (mkd77.sh -R), never from the command line. Writes, under <dir> (default
# ./release-updates):
#
#   <arch>/<variant>/<version>/root.sqfs
#   <arch>/<variant>/<version>/delta-<older version>.xd3
#   <arch>/<variant>/<version>/manifest.json{,.minisig}
#   <arch>/<variant>/latest.json{,.minisig}
#
# and records the image's passwd and group in immutable/accounts/<arch>/<variant>/
# for the next build to keep the same system UIDs/GIDs; commit them.
# With -u, uploads with rsync in a safe order: the version directory first,
# latest.json last, so clients never see a version whose files are missing;
# a dropped upload is tried again, resuming (5 tries, 1 minute apart).
# Then keeps only the newest -n versions (default 3, 0 keeps all) of the
# channel, on the server and in <dir>: clients only download the newest one,
# and a rollback uses the other slot, already on disk.
#
# Deltas: for each of the newest -D (default 2, 0 for none) older versions,
# an xdelta3 file that turns that version's root.sqfs into this one, listed
# in the manifest. A machine running that version downloads the delta, about
# a tenth of the image, instead of root.sqfs (d77-update). The older images
# come from <dir> or, with -u, are fetched from the server. A delta that
# cannot be made, does not rebuild the image exactly or is over half its size
# is left out with a warning: the update is published all the same, and
# machines download the whole image. Only the newest version keeps its
# deltas; those of the older ones are removed, on the server and in <dir>.

die() {
	echo "mkupdate: $*" >&2
	exit 1
}

usage() {
	sed -n '2,35s/^# \{0,1\}//p' "$0"
	exit 1
}

# 0 when version $1 is newer than $2 (AAAAMMDD.N, compared as numbers).
newer() {
	local d1=${1%.*} n1=${1#*.} d2=${2%.*} n2=${2#*.}
	[ "$d1" -gt "$d2" ] || { [ "$d1" -eq "$d2" ] && [ "$n1" -gt "$n2" ]; }
}

# Version names among the lines of stdin that are older than the newest
# $KEEP, oldest first. Never prints $VERSION, the one being published.
to_prune() {
	grep -E '^[0-9]{8}\.(0|[1-9][0-9]*)$' | sort -t. -k1,1n -k2,2n |
		head -n -"$KEEP" | grep -vxF "$VERSION" || true
}

# Value of KEY in an os-release file, without quotes; the file is not sourced.
osrel() {
	sed -n "s/^$1=\"\{0,1\}\([^\"]*\)\"\{0,1\}\$/\1/p" "$2" | tail -n 1
}

# rsync, again on failure: SourceForge can drop a long transfer. Each try
# keeps what arrived in a hidden --partial-dir on the server, so the next one
# sends only the rest, and a file only gets its final name once complete;
# --timeout gives up on a stalled connection instead of hanging.
: "${D77_UPLOAD_TRIES:=5}" "${D77_UPLOAD_DELAY:=60}"
upload() {
	local try=1
	until rsync --partial-dir=.rsync-partial --timeout=300 "$@"; do
		[ "$try" -lt "$D77_UPLOAD_TRIES" ] || return 1
		echo "mkupdate: upload failed (try $try of $D77_UPLOAD_TRIES), trying again in $D77_UPLOAD_DELAY s" >&2
		sleep "$D77_UPLOAD_DELAY"
		try=$((try + 1))
	done
}

# xdelta3 looks for matches only inside a window of the old image around the
# position it is at, 64 MiB by default. A package removed or grown by more than
# that shifts the rest of the image beyond the window, and the delta becomes
# almost the whole image: removing the 118 MiB kmail stack made it 2414 MiB
# instead of 37 MiB (PLANO.md, "Deltas"). 512 MiB covers it; the decoder does
# not need it (it rebuilt such deltas with 85 MB of RAM and no option).
: "${D77_DELTA_WINDOW:=536870912}"
# make_xdelta <old image> <new image> <delta file>: the options measured on
# real images, also used by check-xdelta-window.sh.
make_xdelta() {
	xdelta3 -e -f -0 -S none -B "$D77_DELTA_WINDOW" -s "$1" "$2" "$3"
}

# Among the version names on stdin, the newest $NDELTA older than $VERSION:
# the versions to make deltas from.
delta_bases() {
	grep -E '^[0-9]{8}\.(0|[1-9][0-9]*)$' | sort -u -t. -k1,1n -k2,2n |
		while read -r v; do
			if newer "$VERSION" "$v"; then echo "$v"; fi
		done | tail -n "$NDELTA"
}

# Makes $DIR/delta-<base version>.xd3, from that version's root.sqfs to
# $DIR/root.sqfs (whose SHA-256 is $sha and size $size), and prints its
# manifest entry. The base image comes from $OUT or, failing that, from
# $DEST, and must match the SHA-256 in its own manifest: a delta from other
# bytes would be useless to the machines. Fails, leaving no file, when the
# delta cannot be made, does not rebuild the image or saves under half of it.
make_delta() { # <base version>
	local bdir=$OUT/$CHANNEL/$1 name=delta-$1.xd3 bsha dsize
	if [ ! -s "$bdir/root.sqfs" ] || [ ! -s "$bdir/manifest.json" ]; then
		[ -n "$DEST" ] || return 1
		mkdir -p "$bdir"
		upload -a "$DEST/$CHANNEL/$1/manifest.json" "$DEST/$CHANNEL/$1/root.sqfs" "$bdir/" >&2 || return 1
	fi
	bsha=$(sed -n 's/.*"sha256": *"\([0-9a-f]\{64\}\)".*/\1/p' "$bdir/manifest.json" | head -n 1)
	[ -n "$bsha" ] && [ "$(sha256sum "$bdir/root.sqfs" | cut -d' ' -f1)" = "$bsha" ] || return 1
	# No compression: the image is compressed already (make_xdelta).
	if make_xdelta "$bdir/root.sqfs" "$DIR/root.sqfs" "$DIR/$name" >&2 &&
		[ "$(xdelta3 -d -c -s "$bdir/root.sqfs" "$DIR/$name" | sha256sum | cut -d' ' -f1)" = "$sha" ]; then
		dsize=$(stat -c %s "$DIR/$name")
		if [ $((dsize * 2)) -lt "$size" ]; then
			printf '{ "from": "%s", "name": "%s", "size": %s, "sha256": "%s" }' \
				"$1" "$name" "$dsize" "$(sha256sum "$DIR/$name" | cut -d' ' -f1)"
			return 0
		fi
		echo "mkupdate: the delta from $1 is over half the image" >&2
	fi
	rm -f "$DIR/$name"
	return 1
}

# Removes delta-*.xd3 from version <version> of the channel on $DEST and
# nothing else: the version's folder exists in the (otherwise empty) source,
# so it stays, and everything but the deltas is excluded, so it is protected.
drop_remote_deltas() { # <version>
	mkdir -p "$WORK/keep/$1"
	rsync -r --delete --include="/$1/" --include="/$1/delta-*.xd3" --exclude='*' \
		"$WORK/keep/" "$DEST/$CHANNEL/"
}

# Tests source this file with D77_SOURCED=1 to get only the functions.
[ "${D77_SOURCED:-}" = 1 ] && return 0
set -eu

KEY='' ARCH=x86_64 OUT=./release-updates DEST='' KEEP=3 NDELTA=2
while getopts "k:a:o:u:n:D:h" opt; do
	case $opt in
		k) KEY=$OPTARG ;;
		a) ARCH=$OPTARG ;;
		o) OUT=$OPTARG ;;
		u) DEST=$OPTARG ;;
		n) KEEP=$OPTARG ;;
		D) NDELTA=$OPTARG ;;
		*) usage ;;
	esac
done
shift $((OPTIND - 1))
if [ $# -ne 1 ] || [ -z "$KEY" ]; then usage; fi
ISO=$1
[ -f "$ISO" ] || die "no ISO at '$ISO'"
[ -f "$KEY" ] || die "no minisign secret key at '$KEY'"
[[ $ARCH =~ ^[a-z0-9_-]+$ ]] || die "invalid architecture '$ARCH'"
[[ $KEEP =~ ^[0-9]+$ ]] || die "invalid number of versions to keep '$KEEP'"
[[ $NDELTA =~ ^[0-9]+$ ]] || die "invalid number of deltas '$NDELTA'"
for tool in xorriso unsquashfs sha256sum minisign; do
	command -v "$tool" >/dev/null || die "$tool is required"
done
[ -z "$DEST" ] || command -v rsync >/dev/null || die "rsync is required for -u"

REPO=$(cd "$(dirname "$0")/../.." && pwd -P)
WORK=$(mktemp -d)
CREATED='' DONE=''
# A version directory left half-written would block a retry, as versions are
# never republished: remove it unless everything succeeded.
trap 'rm -rf "$WORK"; [ -z "$CREATED" ] || [ -n "$DONE" ] || rm -rf "$DIR"' EXIT

echo "Extracting the image from $ISO..."
xorriso -osirrox on -indev "$ISO" -extract /LiveOS/squashfs.img "$WORK/root.sqfs" \
	>/dev/null 2>&1 || die "no LiveOS/squashfs.img in '$ISO'"
chmod 644 "$WORK/root.sqfs"

unsquashfs -no-progress -no-xattrs -d "$WORK/x" "$WORK/root.sqfs" \
	usr/lib/d77void-os-release etc/passwd etc/group >/dev/null ||
	die "cannot read the image"
for f in usr/lib/d77void-os-release etc/passwd etc/group; do
	[ -s "$WORK/x/$f" ] || die "the image has no /$f"
done
# d77-update takes the kernel and initramfs from the image, as the installer does.
unsquashfs -l -no-progress "$WORK/root.sqfs" 'boot/*' >"$WORK/boot.list"
grep -q '^squashfs-root/boot/vmlinuz-' "$WORK/boot.list" || die "the image has no kernel"
grep -q '^squashfs-root/boot/initramfs-.*\.img$' "$WORK/boot.list" || die "the image has no initramfs"

VERSION=$(osrel IMAGE_VERSION "$WORK/x/usr/lib/d77void-os-release")
IMAGE_ID=$(osrel IMAGE_ID "$WORK/x/usr/lib/d77void-os-release")
[[ $VERSION =~ ^[0-9]{8}\.(0|[1-9][0-9]*)$ ]] ||
	die "the image has no valid IMAGE_VERSION ('$VERSION'); build it with mkd77.sh -R"
[ "${VERSION#*.}" != 0 ] ||
	die "version $VERSION is an unpublished build; rebuild with mkd77.sh -R ${VERSION%.*}.1"
VARIANT=${IMAGE_ID#d77void-}
[[ $IMAGE_ID == d77void-* && $VARIANT =~ ^[a-z0-9-]+$ ]] ||
	die "the image has no valid IMAGE_ID ('$IMAGE_ID')"

CHANNEL=$ARCH/$VARIANT
DIR=$OUT/$CHANNEL/$VERSION
[ ! -e "$DIR" ] || die "$DIR already exists; a version is never republished"
if [ -f "$OUT/$CHANNEL/latest.json" ]; then
	current=$(sed -n 's/.*"version": *"\([^"]*\)".*/\1/p' "$OUT/$CHANNEL/latest.json")
	[ -z "$current" ] || newer "$VERSION" "$current" ||
		die "version $VERSION is not newer than the published $current"
fi

echo "Writing $CHANNEL $VERSION..."
mkdir -p "$DIR"
CREATED=1
mv "$WORK/root.sqfs" "$DIR/root.sqfs"
size=$(stat -c %s "$DIR/root.sqfs")
sha=$(sha256sum "$DIR/root.sqfs" | cut -d' ' -f1)

# Deltas from the older versions still published (see the top of this file).
DELTAS=''
if [ "$NDELTA" -gt 0 ] && ! command -v xdelta3 >/dev/null; then
	echo "mkupdate: WARNING: xdelta3 is not installed, publishing without deltas" >&2
elif [ "$NDELTA" -gt 0 ]; then
	if [ -n "$DEST" ]; then
		bases=$(rsync --list-only "$DEST/$CHANNEL/" 2>/dev/null | awk '{ print $NF }' | delta_bases)
	else
		bases=$(find "$OUT/$CHANNEL" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | delta_bases)
	fi
	for base in $bases; do
		echo "Making the delta from $base..."
		if entry=$(make_delta "$base"); then
			DELTAS="$DELTAS${DELTAS:+,}
    $entry"
		else
			echo "mkupdate: WARNING: no delta from $base; machines on it download the whole image" >&2
		fi
	done
	[ -z "$DELTAS" ] || DELTAS="$DELTAS
  "
fi

cat >"$DIR/manifest.json" <<-EOF
{
  "schema": 1,
  "version": "$VERSION",
  "published": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "arch": "$ARCH",
  "variant": "$VARIANT",
  "files": {
    "root": {
      "name": "root.sqfs",
      "size": $size,
      "sha256": "$sha"
    }
  },
  "deltas": [$DELTAS]
}
EOF

cat >"$WORK/latest.json" <<-EOF
{
  "schema": 1,
  "version": "$VERSION",
  "arch": "$ARCH",
  "variant": "$VARIANT"
}
EOF

echo "Signing (minisign may ask for the key's password)..."
minisign -S -s "$KEY" -m "$DIR/manifest.json" -t "d77void $CHANNEL $VERSION manifest"
minisign -S -s "$KEY" -m "$WORK/latest.json" -t "d77void $CHANNEL $VERSION latest"
mv "$WORK/latest.json" "$WORK/latest.json.minisig" "$OUT/$CHANNEL/"
DONE=1

install -Dm644 "$WORK/x/etc/passwd" "$REPO/immutable/accounts/$CHANNEL/passwd"
install -Dm644 "$WORK/x/etc/group" "$REPO/immutable/accounts/$CHANNEL/group"

if [ -n "$DEST" ]; then
	echo "Uploading to $DEST/$CHANNEL..."
	# --relative with the /./ marker creates <DEST>/<arch>/<variant>/<version>,
	# parents included. Not --mkpath: SourceForge runs rsync 3.1.4, which
	# refuses it ("--mkpath: unknown option").
	upload -av --relative "$OUT/./$CHANNEL/$VERSION" "$DEST/"
	# --checksum: a new latest.json often has the same size as the old one,
	# and rsync's size+mtime check would then skip it.
	upload -av --checksum "$OUT/$CHANNEL/latest.json" "$OUT/$CHANNEL/latest.json.minisig" \
		"$DEST/$CHANNEL/"

	if [ "$KEEP" -gt 0 ]; then
		# Only after latest.json points at the new version. An empty source
		# with --delete and a single include removes just that directory.
		mkdir "$WORK/empty"
		rsync --list-only "$DEST/$CHANNEL/" | awk '{ print $NF }' | to_prune |
			while read -r old; do
				echo "Removing $CHANNEL $old from $DEST..."
				rsync -r --delete --include="/$old/***" --exclude='*' \
					"$WORK/empty/" "$DEST/$CHANNEL/"
			done
	fi
	# Machines only update to the newest version: the deltas of the others
	# would never be downloaded again.
	rsync --list-only "$DEST/$CHANNEL/" | awk '{ print $NF }' |
		grep -E '^[0-9]{8}\.(0|[1-9][0-9]*)$' | grep -vxF "$VERSION" |
		while read -r old; do
			drop_remote_deltas "$old" ||
				echo "mkupdate: WARNING: could not remove the deltas of $old from $DEST" >&2
		done
fi
find "$OUT/$CHANNEL" -mindepth 2 -maxdepth 2 -name 'delta-*.xd3' ! -path "$DIR/*" -delete

if [ "$KEEP" -gt 0 ]; then
	find "$OUT/$CHANNEL" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | to_prune |
		while read -r old; do
			echo "Removing $CHANNEL $old from $OUT..."
			rm -rf "${OUT:?}/$CHANNEL/$old"
		done
fi

cat <<-EOF

	Update $CHANNEL $VERSION ready in $DIR.
	Commit the account seed so the next build keeps these UIDs/GIDs:
	  git add immutable/accounts/$CHANNEL && git commit -m "accounts: $CHANNEL $VERSION"
EOF
