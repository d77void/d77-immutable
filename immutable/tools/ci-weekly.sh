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

set -eu

REPO=$(cd "$(dirname "$0")/../.." && pwd -P)
PKGS="bash sudo git curl jq minisign rsync openssh xz squashfs-tools xorriso
grub grub-x86_64-efi grub-i386-efi gptfdisk dosfstools e2fsprogs util-linux
eudev qemu-system-amd64 qemu-firmware python3 shellcheck"

[ "$(id -u)" -eq 0 ] || { echo "run it as root, inside the container" >&2; exit 1; }

xbps-install -Syu xbps
xbps-install -yu
# shellcheck disable=SC2086 # one package per word
xbps-install -y $PKGS

uid=$(stat -c %u "$REPO")
id builder >/dev/null 2>&1 || useradd -m -u "$uid" -U builder
echo 'builder ALL=(ALL) NOPASSWD: ALL' >/etc/sudoers.d/builder
git config --system --add safe.directory '*'

exec sudo -u builder -H "$REPO/immutable/tools/weekly-release.sh" "$@"
