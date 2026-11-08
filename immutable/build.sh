# Helpers for mkd77.sh that only the immutable images need.

# Keeps the build away from the host's boot files. mklive.sh installs memtest86+
# into a helper root that has no /bin/sh, so XBPS runs the package's post-install
# script on the host, and that script runs the host's grub-mkconfig on
# /boot/grub/grub.cfg (os-prober included). Re-runs mkd77.sh in a private mount
# namespace with an empty tmpfs over /boot: the script then finds no /boot/grub
# and does nothing, and build mounts stay inside the namespace. Fails if the
# host's grub.cfg changes anyway. Does not return, except inside the namespace.
d77_guard_host_boot() { # <mkd77.sh> <its arguments...>
	[ -z "${D77_BUILD_NS:-}" ] || return 0
	if [ "$(id -u)" -ne 0 ]; then
		echo "$PROGNAME: must be run as root" >&2
		exit 1
	fi
	local grubcfg=${D77_HOST_GRUBCFG:-/boot/grub/grub.cfg} before rc=0
	before=$(stat -c '%Y %s' "$grubcfg" 2>/dev/null || echo absent)
	# shellcheck disable=SC2016 # expanded by the inner sh, not here
	D77_BUILD_NS=1 unshare --mount --propagation private -- \
		sh -c 'mount -t tmpfs -o mode=0755,size=16m tmpfs /boot && exec "$0" "$@"' "$@" || rc=$?
	if [ "$(stat -c '%Y %s' "$grubcfg" 2>/dev/null || echo absent)" != "$before" ]; then
		echo "$PROGNAME: ERROR: the host's $grubcfg changed during the build" >&2
		rc=1
	fi
	exit "$rc"
}

# Appends the image identity d77-update reads to the os-release that
# _include_identity installed: IMAGE_ID names the variant and IMAGE_VERSION
# the release, AAAAMMDD.N. N=0 marks a build that is never published (the
# default without -R); mkupdate.sh refuses it.
d77_image_identity() { # <variant>
	local version=${RELEASE:-$DATE.0}
	# Not lib.sh's die: it expects mklive.sh's ROOTFS, unset here under set -u.
	if ! [[ $version =~ ^[0-9]{8}\.(0|[1-9][0-9]*)$ ]]; then
		echo "$PROGNAME: invalid release '$version', expected AAAAMMDD.N" >&2
		exit 1
	fi
	printf 'IMAGE_ID="d77void-%s"\nIMAGE_VERSION="%s"\n' "$1" "$version" \
		>> "$INCLUDEDIR"/usr/lib/d77void-os-release
}

# Prints the account seed of a channel, if one was recorded by mkupdate.sh
# (see immutable/accounts.sh).
d77_accounts_dir() { # <arch> <variant>
	local dir
	dir="$(pwd -P)/immutable/accounts/$1/$2"
	[ -s "$dir/passwd" ] && [ -s "$dir/group" ] && echo "$dir"
	return 0
}

# Installs d77-update with what it reads: the default configuration, with the
# channel of this image (<arch>/<variant>), and the public key that signs
# updates. Without the key d77-update refuses every update.
d77_include_updater() { # <arch> <variant>
	install -Dm755 ./immutable/d77-update "$INCLUDEDIR"/usr/bin/d77-update
	# Lists what differs in the persistent /etc from the image, and resets it.
	install -Dm755 ./immutable/d77-etc-diff "$INCLUDEDIR"/usr/bin/d77-etc-diff
	install -d "$INCLUDEDIR"/usr/share/d77
	cat >"$INCLUDEDIR"/usr/share/d77/update.conf <<-CONF
	# d77-update defaults. Set any key in /etc/d77/update.conf to override it.
	# POLICY: stage (download and prepare the next boot), check or disabled.
	URL=https://downloads.sourceforge.net/project/d77void/immutable
	CHANNEL=$1/$2
	POLICY=stage
	CONF
	# d77-boot-ok confirms a slot booted on trial (d77_try in grubenv); the
	# required.d directories hold the checks a slot must pass first.
	install -Dm755 ./immutable/d77-boot-ok "$INCLUDEDIR"/usr/libexec/d77-boot-ok
	install -d "$INCLUDEDIR"/usr/lib/d77/check/required.d
	d77_include_service d77-boot-ok
	# The periodic check (d77-update stage every 6 hours) and the session's
	# notifications of a staged or failed update.
	d77_include_service d77-update
	install -Dm755 ./immutable/d77-update-notify "$INCLUDEDIR"/usr/libexec/d77-update-notify
	install -Dm644 ./immutable/autostart/d77-update-notify.desktop \
		"$INCLUDEDIR"/etc/xdg/autostart/d77-update-notify.desktop
	# Both update keys, each a backup of the other: the build machine's and
	# GitHub Actions' (d77void-update-ci.pub).
	if [ -s ./immutable/keys/d77void-update.pub ]; then
		install -m644 ./immutable/keys/d77void-update*.pub "$INCLUDEDIR"/usr/share/d77/
	else
		echo "$PROGNAME: WARNING: no immutable/keys/d77void-update.pub," \
			"d77-update in this image will refuse every update" >&2
	fi
}

# Installs and enables runit service <name> from immutable/sv/<name>, with its
# runtime state in /run as xbps-installed services have it, not in the
# persistent /etc.
d77_include_service() { # <name>
	local sv=$INCLUDEDIR/etc/sv/$1
	install -Dm755 "./immutable/sv/$1/run" "$sv/run"
	install -Dm755 "./immutable/sv/$1/log/run" "$sv/log/run"
	ln -sf "/run/runit/supervise.$1" "$sv/supervise"
	ln -sf "/run/runit/supervise.$1-log" "$sv/log/supervise"
	mkdir -p "$INCLUDEDIR"/etc/runit/runsvdir/default
	ln -sf "/etc/sv/$1" "$INCLUDEDIR/etc/runit/runsvdir/default/$1"
}

# Swap compressed in RAM (zramen, enabled in mkd77.sh) with desktop settings;
# replaces the package's commented-out conf, as the include step runs after
# the packages are installed.
d77_include_zram() {
	install -Dm644 ./immutable/zram/zramen.conf "$INCLUDEDIR"/etc/sv/zramen/conf
}

# Points the runit runtime state of services the image ships outside xbps
# (<name>: /etc/sv/<name>) to /run, as xbps-installed services have it: in
# the persistent /etc a supervise/ directory would carry lock and pid files
# across boots. d77_include_service does this for our own services.
d77_supervise_in_run() { # <name>...
	local name
	for name in "$@"; do
		[ -d "$INCLUDEDIR/etc/sv/$name" ] || continue
		ln -sfn "/run/runit/supervise.$name" "$INCLUDEDIR/etc/sv/$name/supervise"
		[ -d "$INCLUDEDIR/etc/sv/$name/log" ] &&
			ln -sfn "/run/runit/supervise.$name-log" "$INCLUDEDIR/etc/sv/$name/log/supervise"
	done
	return 0
}
