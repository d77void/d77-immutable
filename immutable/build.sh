# Helpers for mkd77.sh that only the immutable images need.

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
