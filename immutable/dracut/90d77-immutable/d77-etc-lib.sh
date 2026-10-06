# shellcheck shell=sh
# d77-etc-lib.sh: keeps the persistent /etc in step with a new image. Sourced
# by d77-mount-root.sh in the initramfs (installed as /lib/d77-etc-lib.sh);
# POSIX sh, and only the tools module-setup.sh installs.

d77_etc_warn() {
	if command -v warn >/dev/null 2>&1; then warn "d77: $*"; else echo "d77: $*" >&2; fi
}

# d77_etc_dedup <upper etc> <image etc>
# Before the /etc overlay is mounted (the upper must not change under a
# mounted overlay): removes from the persistent upper every regular file that
# is identical to the image's, in content, mode and owner. Such a copy only
# hides the image's file: when a new image changes that file, the user would
# keep seeing the old one. A file the user changed is never identical and
# stays. /etc/.d77-no-dedup (in the upper) turns this off.
d77_etc_dedup() {
	_upper=$1 _image=$2
	[ -d "$_upper" ] || return 0
	[ -e "$_upper/.d77-no-dedup" ] && return 0
	find "$_upper" -type f | while IFS= read -r _f; do
		_img=$_image/${_f#"$_upper"/}
		[ -f "$_img" ] && [ ! -L "$_img" ] || continue
		[ "$(stat -c '%a %u %g' "$_f")" = "$(stat -c '%a %u %g' "$_img")" ] || continue
		cmp -s "$_f" "$_img" && rm -f "$_f"
	done
	return 0
}

# d77_etc_drop_supervise <upper etc> <image etc>
# Before the /etc overlay is mounted: removes from the persistent upper the
# runit supervise/ directories (sv/<name>/supervise, sv/<name>/log/supervise)
# that the image replaces with a link to /run. They hold only runtime state
# (lock, pid, status) that should never have been kept, and a directory in
# the upper hides the image's link.
d77_etc_drop_supervise() {
	_upper=$1 _image=$2
	[ -d "$_upper/sv" ] || return 0
	for _d in "$_upper"/sv/*/supervise "$_upper"/sv/*/log/supervise; do
		[ -d "$_d" ] && [ ! -L "$_d" ] || continue
		[ -L "$_image/${_d#"$_upper"/}" ] && rm -rf "$_d"
	done
	return 0
}

# d77_etc_append <file> <lines file>: appends, starting on a new line.
d77_etc_append() {
	[ -s "$2" ] || return 0
	[ -s "$1" ] && [ -n "$(tail -c 1 "$1")" ] && echo >>"$1"
	cat "$2" >>"$1"
}

# d77_merge_ids <name> <image etc> <etc> <tmp>: passwd or group. Appends to
# <etc>/<name> every entry of the image whose name it lacks; an entry whose
# UID/GID is already used by another name is left out, with a warning.
d77_merge_ids() {
	awk -F: '
		FNR == NR { name[$1] = 1; id[$3] = $1; next }
		$1 in name { next }
		$3 in id { printf "%s %s: number %s is used by %s, not added\n", FILENAME, $1, $3, id[$3] > "/dev/stderr"; next }
		{ print; name[$1] = 1; id[$3] = $1 }
	' "$3/$1" "$2/$1" >"$4" || return 1
	d77_etc_append "$3/$1" "$4"
}

# d77_merge_names <name> <ids file> <image etc> <etc> <tmp>: shadow or
# gshadow. Appends the image's entries for names that <ids file> (passwd or
# group, already merged) has and <etc>/<name> lacks.
d77_merge_names() {
	awk -F: '
		FILENAME == ARGV[1] { known[$1] = 1; next }
		FILENAME == ARGV[2] { have[$1] = 1; next }
		($1 in known) && !($1 in have) { print; have[$1] = 1 }
	' "$4/$2" "$4/$1" "$3/$1" >"$5" || return 1
	d77_etc_append "$4/$1" "$5"
}

# d77_merge_accounts <image etc> <etc> <upper etc>
# After the /etc overlay is mounted, writing through it (<etc>): adds the
# system accounts and groups a new image brings, by name, to the persistent
# passwd, group, shadow and gshadow. Only for files in the upper: without a
# copy there, the image's file is the one in use already. Never changes or
# removes an entry.
d77_merge_accounts() {
	_image=$1 _etc=$2 _upper=$3 _tmp=${TMPDIR:-/tmp}/d77-accounts.$$
	for _pair in passwd:shadow group:gshadow; do
		_ids=${_pair%:*} _sec=${_pair#*:}
		if [ -f "$_upper/$_ids" ] && [ -f "$_image/$_ids" ]; then
			d77_merge_ids "$_ids" "$_image" "$_etc" "$_tmp" 2>"$_tmp.err" ||
				d77_etc_warn "cannot merge $_ids"
			while IFS= read -r _w; do d77_etc_warn "$_w"; done <"$_tmp.err"
		fi
		if [ -f "$_upper/$_sec" ] && [ -f "$_image/$_sec" ]; then
			d77_merge_names "$_sec" "$_ids" "$_image" "$_etc" "$_tmp" ||
				d77_etc_warn "cannot merge $_sec"
		fi
	done
	rm -f "$_tmp" "$_tmp.err"
	return 0
}
