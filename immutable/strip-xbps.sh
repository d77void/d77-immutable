#!/bin/bash
# strip-xbps.sh: takes xbps out of the finished rootfs, sourced by mklive.sh
# (option -X). The installed system never installs packages, so the package
# manager has no business in the image. Not done earlier because the build
# runs xbps inside the rootfs until the very end (xbps-reconfigure, and the
# triggers of the live-only layer); it goes just before the squashfs.
#
# The package database (/var/db/xbps) stays: the initramfs binds it read-only
# over /var at every boot (d77-mount-root.sh, d77-install-slot), and it is
# the image's inventory of packages and files, readable from outside.

# d77_strip_xbps <rootfs>: 0 when xbps is gone and the database is intact.
d77_strip_xbps() {
	local root=$1 db
	db=$root/var/db/xbps
	[ -d "$db" ] || { echo "strip-xbps: no package database at $db" >&2; return 1; }

	# Through the package database, so it stays consistent. -F: base-system
	# depends on xbps; -f: also files that were changed.
	"${XBPS_REMOVE_CMD:-xbps-remove}" -r "$root" -y -F -f xbps libxbps xbps-triggers ||
		{ echo "strip-xbps: xbps-remove failed" >&2; return 1; }

	# What the packages did not own: repository indexes and keys cached while
	# building, and configuration that only xbps read.
	rm -rf "$db"/https___* "$db/keys" "$db/lock" "$db/triggers" "$root/var/cache/xbps" \
		"$root/etc/xbps.d"
	rm -f "$root"/usr/share/xbps.d/*.conf
	rmdir "$root/usr/share/xbps.d" 2>/dev/null || true

	local f
	for f in usr/bin/xbps-install usr/bin/xbps-remove usr/bin/xbps-query usr/bin/xbps-reconfigure; do
		[ ! -e "$root/$f" ] || { echo "strip-xbps: /$f is still there" >&2; return 1; }
	done
	compgen -G "$db/pkgdb-*.plist" >/dev/null ||
		{ echo "strip-xbps: the package database is gone: the image would not boot" >&2; return 1; }
}
