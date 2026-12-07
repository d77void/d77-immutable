#!/bin/bash
# weekly-release.sh: the weekly test release of the x86_64/plasma channel
# (PLANO.md, "versões semanais até janeiro"). Run as the developer, not root
# (it uses sudo where needed, the SourceForge SSH key and git):
#
#   immutable/tools/weekly-release.sh [-n]
#
# In order, stopping at the first failure:
#   1. check.sh                     fast checks of the tooling
#      check-xdelta-window.sh       this machine's xdelta3 handles shifted data
#   2. mkd77.sh -R <version>        build, version <today>.<N>
#   3. check-update-build.sh        version, kernel, initramfs, accounts
#   4. vm-failure-tests.sh          install, boot, confirm, fall back (QEMU)
#   5. mkupdate.sh -u <SourceForge> sign and publish, with deltas from the
#                                   two versions before (skipped with -n)
#   6. d77-update check             the public address offers the new version
# With D77_MIN_DAYS=<n> (GitHub Actions' scheduled runs) it does nothing
# when the published version is less than <n> days old.
# Then commits the account seed if mkupdate.sh changed it. Logs and a
# PASS/FAIL summary go to build/weekly/<version>/; exits 1 on any failure.
# Publishing needs nothing else: Daniel gave a standing authorization for
# this channel when every check passes (CLAUDE.md).

REPO=$(cd "$(dirname "$0")/../.." && pwd -P)
CHANNEL=x86_64/plasma
D77REPO=https://sourceforge.net/projects/d77void/files/d77void-repo
DEST=dani-77@frs.sourceforge.net:/home/frs/project/d77void/immutable
PUBLIC=https://downloads.sourceforge.net/project/d77void/immutable
# The build machine's key; GitHub Actions passes its own (ci-weekly.sh).
KEY=${D77_SIGN_KEY:-$HOME/.minisign/d77void-update.key}

# next_version <date> <published versions...>: <date>.<N>, one past the
# highest N already used that day (published or built here).
next_version() {
	local date=$1 v n=0
	shift
	for v in "$@"; do
		[[ $v == "$date".* ]] || continue
		[ "${v#*.}" -gt "$n" ] && n=${v#*.}
	done
	echo "$date.$((n + 1))"
}

# Versions already used: built here (release-updates/) and published.
used_versions() {
	ls "$REPO/release-updates/$CHANNEL" 2>/dev/null
	curl -fsSL --max-time 30 "$PUBLIC/$CHANNEL/latest.json" 2>/dev/null | jq -r '.version // empty' 2>/dev/null
}

# days_since <YYYYMMDD> <YYYYMMDD>: whole days from the first date to the
# second.
days_since() {
	echo $(( ($(date -ud "$2" +%s) - $(date -ud "$1" +%s)) / 86400 ))
}

# recent_release <published version> <today>: 0 when that version (its
# date, YYYYMMDD.N) is less than D77_MIN_DAYS days old. GitHub Actions'
# scheduled runs set D77_MIN_DAYS: they come several times a week as
# backups for each other (GitHub delays them by hours, or drops them), and
# only the first one publishes.
recent_release() {
	[ -n "${D77_MIN_DAYS:-}" ] && [ -n "$1" ] || return 1
	[[ $D77_MIN_DAYS =~ ^[0-9]+$ ]] || { echo "ignoring D77_MIN_DAYS='$D77_MIN_DAYS': not a number" >&2; return 1; }
	[ "$(days_since "${1%%.*}" "$2")" -lt "$D77_MIN_DAYS" ]
}

# delta_summary <manifest.json>: one line for the summary saying which
# versions can update to this one through a delta, and how big each is.
# Without deltas the update still works: machines download the whole image.
delta_summary() {
	local list
	list=$(jq -r '[.deltas[]? | "\(.from) (\(.size / 1048576 | floor) MiB)"] | join(", ")' "$1" 2>/dev/null)
	if [ -n "$list" ]; then
		echo "PASS  deltas from $list"
	else
		echo "WARN  no deltas: every machine downloads the whole image (see publish.log)"
	fi
}

# network_failure <log>: 0 when the end of the log says a download failed for
# a network reason (a timeout, a reset, no DNS), and prints that line. The
# build fetches packages from SourceForge, which drops connections now and
# then (12/11/2026: "failed to download calamares signature ... Connection
# timed out" stopped a build after 22 minutes); xbps does not try again. Only
# the last lines count, so an early harmless error does not.
network_failure() {
	tail -n 60 "$1" | grep -m 1 -i -E 'connection timed out|connection reset|operation timed out|could not resolve|temporary failure in name resolution|network is unreachable|connection refused|unexpected eof'
}

# say <text>: to the screen and to the summary ($summary, set by main).
say() { echo "$*" | tee -a "$summary"; }

# run <name> <command...>: logs to $out/<name>.log, PASS or FAIL line,
# stops everything on FAIL. With D77_NET_RETRY=1 in front, a step that
# failed for a network reason (network_failure) is tried once more after
# D77_RETRY_DELAY seconds (default 60); the first log is kept as
# <name>-1.log and the summary says so.
run() {
	local name=$1 line; shift
	if "$@" >"$out/$name.log" 2>&1; then
		say "PASS  $name"
		return 0
	fi
	if [ -n "${D77_NET_RETRY:-}" ] && line=$(network_failure "$out/$name.log"); then
		say "RETRY $name: network error ($line), trying again in ${D77_RETRY_DELAY:-60} s"
		mv "$out/$name.log" "$out/$name-1.log"
		sleep "${D77_RETRY_DELAY:-60}"
		if "$@" >"$out/$name.log" 2>&1; then
			say "PASS  $name (second try)"
			return 0
		fi
	fi
	say "FAIL  $name (see $out/$name.log)"
	say "--- first lines of $name.log (without PASS) ---"
	grep -v '^PASS' "$out/$name.log" | head -n 40 | tee -a "$summary" || true
	say "STOPPED: $version was not published."
	exit 1
}

main() {
	local publish=1 date version out iso summary published
	[ "${1:-}" = -n ] && publish=0
	[ "$(id -u)" -ne 0 ] || { echo "run it as yourself, not root" >&2; exit 1; }
	cd "$REPO" || exit 1
	date=$(date +%Y%m%d)
	published=$(curl -fsSL --max-time 30 "$PUBLIC/$CHANNEL/latest.json" 2>/dev/null | jq -r '.version // empty' 2>/dev/null)
	if recent_release "$published" "$date"; then
		echo "SKIPPED: $published was published $(days_since "${published%%.*}" "$date") day(s) ago (less than $D77_MIN_DAYS)."
		exit 0
	fi
	# shellcheck disable=SC2046 # one version per line
	version=$(next_version "$date" $(used_versions))
	out=$REPO/build/weekly/$version
	mkdir -p "$out"
	summary=$out/summary.txt
	iso=$REPO/d77void-live-x86_64-$date-plasma.iso
	: >"$summary"

	say "Weekly release $version ($(date '+%Y-%m-%d %H:%M'))"
	[ "$publish" -eq 0 ] || [ -s "$KEY" ] || { say "FAIL  no update key at $KEY"; exit 1; }
	run check immutable/tools/check.sh
	run xdelta-window immutable/tools/check-xdelta-window.sh
	D77_NET_RETRY=1 run build sudo ./mkd77.sh -d "$date" -R "$version" -r "$D77REPO" -b plasma -- -T d77void
	run check-build immutable/tools/check-update-build.sh "$iso" "$version" "immutable/accounts/$CHANNEL"
	run vm-failure-tests sudo immutable/tools/vm-failure-tests.sh "$iso"
	if [ "$publish" -eq 0 ]; then
		say "Not published (-n)."
		exit 0
	fi
	run publish env RSYNC_RSH="ssh -o BatchMode=yes" immutable/tools/mkupdate.sh -k "$KEY" -u "$DEST" "$iso"
	say "$(delta_summary "release-updates/$CHANNEL/$version/manifest.json")"
	printf 'URL=%s\nCHANNEL=%s\nPOLICY=check\n' "$PUBLIC" "$CHANNEL" >"$out/public.conf"
	printf 'IMAGE_ID="d77void-plasma"\nIMAGE_VERSION="%s.0"\n' "$date" >"$out/os-release"
	run public-check bash -c "D77_CONF_SYS='$out/public.conf' D77_CONF_ETC=/nonexistent \
		D77_KEY='$REPO/immutable/keys/d77void-update.pub $REPO/immutable/keys/d77void-update-ci.pub' D77_OS_RELEASE='$out/os-release' \
		immutable/d77-update check | grep -qx 'available $version'"

	if ! git diff --quiet -- "immutable/accounts/$CHANNEL"; then
		git add "immutable/accounts/$CHANNEL" &&
			git commit -q -m "accounts: $CHANNEL $version" -m "Recorded by weekly-release.sh after publishing $version." &&
			git push -q origin main && say "PASS  account seed committed" ||
			say "FAIL  account seed changed but could not be committed: do it by hand"
	fi
	say "PUBLISHED $version"
}

[ -n "${D77_SOURCED:-}" ] && return 0
main "$@"
