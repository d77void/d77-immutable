# Stable system UIDs/GIDs across image builds, sourced by mklive.sh.
#
# Most Void packages create their system accounts with the next free UID/GID,
# in install order, so a fresh build can renumber an account. An installed
# system keeps the old numbers in its persistent /etc, while files in the new
# image and in /var would disagree. Building on top of the passwd and group of
# the previous published image (immutable/accounts/<arch>/<variant>/) keeps
# every existing account on its number: the system-accounts trigger leaves an
# existing name alone, and only new accounts get new numbers. shadow and
# gshadow are not kept: base-files generates them with pwconv/grpconv.

# Puts the seed in the rootfs before the packages are unpacked.
accounts_seed() { # <rootfs> <seed dir>
	local f
	for f in passwd group; do
		[ -s "$2/$f" ] || die "accounts: no $f in '$2'"
	done
	mkdir -p "$1/etc"
	install -m644 "$2/passwd" "$2/group" "$1/etc/"
}

# base-files ships passwd and group as configuration files, so with the seed
# in place xbps keeps it and unpacks base-files' copy as <file>.new-<version>.
# Appends the entries of that copy the seed lacks, then removes the copy.
accounts_merge_new() { # <rootfs>
	local f new missing
	for f in passwd group; do
		for new in "$1/etc/$f".new-*; do
			[ -e "$new" ] || continue
			# Collected first: awk must not read the file it appends to.
			missing=$(awk -F: 'NR == FNR { seen[$1] = 1; next } $1 != "" && !($1 in seen)' \
				"$1/etc/$f" "$new")
			[ -z "$missing" ] || printf '%s\n' "$missing" >> "$1/etc/$f"
			rm -f "$new"
		done
	done
}

# Fails the build when an account of the seed is gone or changed number.
accounts_check() { # <rootfs> <seed dir>
	local bad
	bad=$(
		# passwd: name:x:uid:gid:...   group: name:x:gid:...
		awk -F: -v file=passwd 'NR == FNR { id[$1] = $3 ":" $4; next }
			$1 in id { if (id[$1] != $3 ":" $4) print file ": " $1 " " id[$1] " -> " $3 ":" $4; delete id[$1] }
			END { for (n in id) print file ": " n " missing" }' \
			"$2/passwd" "$1/etc/passwd"
		awk -F: -v file=group 'NR == FNR { id[$1] = $3; next }
			$1 in id { if (id[$1] != $3) print file ": " $1 " " id[$1] " -> " $3; delete id[$1] }
			END { for (n in id) print file ": " n " missing" }' \
			"$2/group" "$1/etc/group"
	)
	[ -z "$bad" ] && return 0
	printf '%s\n' "$bad" >&2
	die "accounts: the image changed system accounts of the seed in '$2'"
}
