#!/bin/sh
# ci-weekly.sh: runs weekly-release.sh inside a Void container, for the
# GitHub Actions workflow .github/workflows/weekly.yml (so the weekly release
# does not depend on the build machine being on). Run as root in a
# privileged ghcr.io/void-linux/void-glibc-full container, with the
# repository and the host's /dev mounted (loop devices and KVM):
#
#   immutable/tools/ci-weekly.sh [-n]
#
# Installs what the build and the tests need, creates a "builder" user owning
# the checkout with passwordless sudo (weekly-release.sh runs as a user and
# uses sudo), and runs weekly-release.sh as that user with the same options.
# To publish (no -n) it needs, from the workflow's secrets:
#   D77_UPDATE_KEY  GitHub Actions' minisign key (d77void-update-ci.key)
#   SF_SSH_KEY      its SSH key for SourceForge
# SourceForge's host keys are pinned in immutable/keys/sourceforge-known_hosts.

set -eu

REPO=$(cd "$(dirname "$0")/../.." && pwd -P)
PKGS="bash sudo git curl jq minisign rsync openssh xz xdelta3 squashfs-tools xorriso
grub grub-x86_64-efi grub-i386-efi gptfdisk dosfstools e2fsprogs util-linux
eudev qemu-system-amd64 qemu-firmware python3 shellcheck"
HOME_B=/home/builder

[ "$(id -u)" -eq 0 ] || { echo "run it as root, inside the container" >&2; exit 1; }
if [ "${1:-}" != -n ]; then
	[ -n "${D77_UPDATE_KEY:-}" ] && [ -n "${SF_SSH_KEY:-}" ] ||
		{ echo "publishing needs the D77_UPDATE_KEY and SF_SSH_KEY secrets" >&2; exit 1; }
fi

xbps-install -Syu xbps
xbps-install -yu
# shellcheck disable=SC2086 # one package per word
xbps-install -y $PKGS

uid=$(stat -c %u "$REPO")
id builder >/dev/null 2>&1 || useradd -m -u "$uid" -U builder
echo 'builder ALL=(ALL) NOPASSWD: ALL' >/etc/sudoers.d/builder
git config --system --add safe.directory '*'
git config --system user.name 'd77void weekly (GitHub Actions)'
git config --system user.email 'noreply@github.com'

# The secrets, readable only by builder, never printed.
umask 077
mkdir -p "$HOME_B/.minisign" "$HOME_B/.ssh"
if [ -n "${D77_UPDATE_KEY:-}" ]; then
	printf '%s\n' "$D77_UPDATE_KEY" >"$HOME_B/.minisign/d77void-update-ci.key"
fi
if [ -n "${SF_SSH_KEY:-}" ]; then
	printf '%s\n' "$SF_SSH_KEY" >"$HOME_B/.ssh/id_ed25519"
fi
cp "$REPO/immutable/keys/sourceforge-known_hosts" "$HOME_B/.ssh/known_hosts"
chown -R builder:builder "$HOME_B/.minisign" "$HOME_B/.ssh"
umask 022

# With the secrets present (also with -n), check them before the long build:
# the signing key matches immutable/keys/d77void-update-ci.pub, and the SSH
# key logs in to SourceForge (a listing only, nothing is sent).
if [ -n "${D77_UPDATE_KEY:-}" ]; then
	t=$HOME_B/key-test
	echo key-test >"$t"
	if sudo -u builder minisign -S -s "$HOME_B/.minisign/d77void-update-ci.key" -m "$t" -t key-test >/dev/null &&
		minisign -V -p "$REPO/immutable/keys/d77void-update-ci.pub" -m "$t" >/dev/null; then
		echo "PASS  D77_UPDATE_KEY matches d77void-update-ci.pub"
	else
		echo "FAIL  D77_UPDATE_KEY does not match d77void-update-ci.pub"; exit 1
	fi
	rm -f "$t" "$t.minisig"
fi
if [ -n "${SF_SSH_KEY:-}" ]; then
	if sudo -u builder -H rsync -e 'ssh -o BatchMode=yes' --list-only \
		dani-77@frs.sourceforge.net:/home/frs/project/d77void/immutable/ >/dev/null; then
		echo "PASS  SF_SSH_KEY logs in to SourceForge"
	else
		echo "FAIL  SF_SSH_KEY does not log in to SourceForge"; exit 1
	fi
fi

exec sudo -u builder -H env D77_SIGN_KEY="$HOME_B/.minisign/d77void-update-ci.key" \
	D77_MIN_DAYS="${D77_MIN_DAYS:-}" \
	"$REPO/immutable/tools/weekly-release.sh" "$@"
