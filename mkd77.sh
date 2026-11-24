#!/bin/bash
# Builds the d77void Immutable live ISO (Plasma, x86_64, glibc) around
# mklive.sh. Derived from d77void's mkd77.sh, cut down on 15/10/2026 to the
# one image this repository builds: the other variants, musl and the
# no-Calamares installer live on in d77void/d77void.

set -eu

. ./lib.sh
. ./immutable/build.sh

PROGNAME=$(basename "$0")
ARCH=x86_64
VARIANT=plasma
DATE=$(date -u +%Y%m%d)
RELEASE=
REPO=

usage() {
	cat <<-EOH
	Usage: $PROGNAME [options ...] [-- mklive options ...]

	Builds the d77void Immutable live ISO (KDE Plasma, x86_64, glibc).

	OPTIONS
	 -b plasma     The image to build; plasma is the only one
	 -d <date>     Override the datestamp on the generated image (YYYYMMDD format)
	 -R <release>  Release recorded in the image for updates (AAAAMMDD.N);
	               defaults to <date>.0, a build that is never published
	 -r <repo>     Use this XBPS repository. May be specified multiple times
	 -h            Show this help and exit
	 -V            Show version and exit

	Other options can be passed directly to mklive.sh by specifying them after the --.
	See mklive.sh -h for more details.
	EOH
}

ORIG_ARGS=("$@")
while getopts "b:d:R:hr:V" opt; do
case $opt in
	b) VARIANT="$OPTARG";;
	d) DATE="$OPTARG";;
	R) RELEASE="$OPTARG";;
	r) REPO="-r $OPTARG $REPO";;
	V) version; exit 0;;
	h) usage; exit 0;;
	*) usage >&2; exit 1;;
esac
done
shift $((OPTIND - 1))

d77_guard_host_boot "$0" "${ORIG_ARGS[@]+"${ORIG_ARGS[@]}"}"

if [ "$VARIANT" != plasma ]; then
	echo "Unknown variant $VARIANT: this repository only builds plasma" >&2
	exit 1
fi

INCLUDEDIR=$(mktemp -d)
LIVE_INCLUDEDIR=$(mktemp -d)
trap "cleanup" INT TERM

cleanup() {
	rm -rf "$INCLUDEDIR" "$LIVE_INCLUDEDIR"
}

setup_pipewire() {
	PKGS="$PKGS pipewire alsa-pipewire"
	mkdir -p "$INCLUDEDIR"/etc/xdg/autostart
	ln -sf /usr/share/applications/pipewire.desktop "$INCLUDEDIR"/etc/xdg/autostart/
	mkdir -p "$INCLUDEDIR"/etc/pipewire/pipewire.conf.d
	ln -sf /usr/share/examples/wireplumber/10-wireplumber.conf "$INCLUDEDIR"/etc/pipewire/pipewire.conf.d/
	ln -sf /usr/share/examples/pipewire/20-pipewire-pulse.conf "$INCLUDEDIR"/etc/pipewire/pipewire.conf.d/
	mkdir -p "$INCLUDEDIR"/etc/alsa/conf.d
	ln -sf /usr/share/alsa/alsa.conf.d/50-pipewire.conf "$INCLUDEDIR"/etc/alsa/conf.d
	ln -sf /usr/share/alsa/alsa.conf.d/99-pipewire-default.conf "$INCLUDEDIR"/etc/alsa/conf.d
}

include_sddm() {
	PKGS="$PKGS sddm"
	mkdir -p "$INCLUDEDIR"/etc/sddm.conf.d
	mkdir -p "$INCLUDEDIR"/usr/share/sddm/faces
	mkdir -p "$INCLUDEDIR"/usr/share/sddm/themes
	cp ./common/sddm.conf "$INCLUDEDIR"/etc/sddm.conf.d/
	cp ./common/anon.face.icon "$INCLUDEDIR"/usr/share/sddm/faces/
	cp -r ./common/slice "$INCLUDEDIR"/usr/share/sddm/themes/
	SERVICES="$SERVICES sddm"
}

include_plymouth() {
	mkdir -p "$INCLUDEDIR"/etc/dracut.conf.d
	mkdir -p "$INCLUDEDIR"/etc/kernel.d/post-install
	mkdir -p "$INCLUDEDIR"/etc/plymouth
	mkdir -p "$INCLUDEDIR"/usr/share/plymouth/themes
	cp ./common/10-plymouth.conf "$INCLUDEDIR"/etc/dracut.conf.d/
	cp ./common/99-plymouth-dracut "$INCLUDEDIR"/etc/kernel.d/post-install/
	cp ./common/plymouthd.conf "$INCLUDEDIR"/etc/plymouth/
	cp -r ./common/d77 "$INCLUDEDIR"/usr/share/plymouth/themes/
	cp -r ./common/d77-spinner "$INCLUDEDIR"/usr/share/plymouth/themes/
}

# System identity. Keep base-files' /usr/lib/os-release intact; /etc takes
# precedence. base-files owns the /etc/os-release symlink without listing it
# in conf_files, so a later base-files update would point it back at Void's
# file; the noextract rule makes xbps skip that path while unpacking.
include_identity() {
	install -Dm644 ./common/os-release "$INCLUDEDIR"/usr/lib/d77void-os-release
	mkdir -p "$INCLUDEDIR"/etc
	ln -sfn ../usr/lib/d77void-os-release "$INCLUDEDIR"/etc/os-release
	install -Dm644 ./common/xbps.d/90-d77void-os-release.conf \
		"$INCLUDEDIR"/usr/share/xbps.d/90-d77void-os-release.conf
	install -Dm644 ./assets/logo.png \
		"$INCLUDEDIR"/usr/share/icons/hicolor/512x512/apps/d77void.png
}

include_base() {
	mkdir -p "$INCLUDEDIR"/boot/grub/themes
	mkdir -p "$INCLUDEDIR"/etc
	mkdir -p "$INCLUDEDIR"/etc/skel/.config
	mkdir -p "$INCLUDEDIR"/etc/skel/.local/share
	mkdir -p "$INCLUDEDIR"/etc/default
	mkdir -p "$INCLUDEDIR"/usr/bin
	mkdir -p "$INCLUDEDIR"/usr/lib
	mkdir -p "$INCLUDEDIR"/usr/share/applications
	mkdir -p "$INCLUDEDIR"/usr/share/pixmaps
	mkdir -p "$INCLUDEDIR"/usr/share/polkit-1/rules.d
	mkdir -p "$INCLUDEDIR"/usr/share/void-artwork
	mkdir -p "$INCLUDEDIR"/etc/udev/rules.d
	cp -r ./common/d77-grub-theme "$INCLUDEDIR"/boot/grub/themes/
	cp -r ./common/.bash_it "$INCLUDEDIR"/etc/skel/
	cp -r "$VARIANT"/skel "$INCLUDEDIR"/etc/
	cp ./common/grub "$INCLUDEDIR"/etc/default/
	mkdir -p "$INCLUDEDIR"/etc/dracut.conf.d
	cp ./common/90-d77.conf "$INCLUDEDIR"/etc/dracut.conf.d/
	cp ./common/.gtkrc-2.0 "$INCLUDEDIR"/etc/skel/
	cp ./common/.bashrc "$INCLUDEDIR"/etc/skel/
	cp ./common/.Xresources "$INCLUDEDIR"/etc/skel/
	cp ./common/50-udisks.rules "$INCLUDEDIR"/usr/share/polkit-1/rules.d/
	cp ./common/90-udisks-ignore-loop.rules "$INCLUDEDIR"/etc/udev/rules.d/
	cp ./common/d77void.png "$INCLUDEDIR"/usr/share/pixmaps/
	cp ./common/splash.png "$INCLUDEDIR"/usr/share/void-artwork/
	cp -r ./common/gtksourceview-4 "$INCLUDEDIR"/etc/skel/.local/share/
	cp -r ./common/config/* "$INCLUDEDIR"/etc/skel/.config/
	cp -r ./common/themes "$INCLUDEDIR"/etc/skel/.local/share/
	cp -r ./common/.icons "$INCLUDEDIR"/etc/skel/

	# acpi-gpe-guard: guards against a runaway ACPI GPE (firmware
	# interrupt-storm bug seen on some laptops — masks whichever GPE is
	# actually storming, no hardcoded machine-specific GPE number, so
	# it's safe on hardware we don't control). Not an xbps package, so
	# it can't go through enable_services (that requires the service to
	# already exist under $ROOTFS/etc/sv, which only packages installed
	# via install_packages provide) — enabled directly here instead by
	# placing both the service dir and its runsvdir symlink ourselves.
	install -Dm755 ./common/acpi-gpe-guard/acpi-gpe-guard.sh \
		"$INCLUDEDIR"/usr/lib/acpi-gpe-guard/acpi-gpe-guard.sh
	install -Dm755 ./common/acpi-gpe-guard/run \
		"$INCLUDEDIR"/etc/sv/acpi-gpe-guard/run
	# log/run: same vlogger -p daemon pattern every other service here
	# uses (NetworkManager, dbus, cupsd, ...), so this logs wherever the
	# image's syslog setup already routes "daemon" facility messages.
	install -Dm755 ./common/acpi-gpe-guard/log/run \
		"$INCLUDEDIR"/etc/sv/acpi-gpe-guard/log/run
	mkdir -p "$INCLUDEDIR"/etc/runit/runsvdir/default
	ln -sf /etc/sv/acpi-gpe-guard "$INCLUDEDIR"/etc/runit/runsvdir/default/acpi-gpe-guard
}

include_plasma() {
	include_base
	include_sddm
	mkdir -p "$INCLUDEDIR"/usr/share/backgrounds
	cp -r ./common/gnome-shell "$INCLUDEDIR"/etc/skel/.local/share/
	cp -r ./common/dconf "$INCLUDEDIR"/etc/
	cp -r ./common/Wallpaper "$INCLUDEDIR"/usr/share/backgrounds/
	# Flathub as a preconfigured system remote: /var isn't in the image,
	# so flatpak reads it from /etc/flatpak/remotes.d on every system.
	install -Dm644 ./immutable/flathub.flatpakrepo \
		"$INCLUDEDIR"/etc/flatpak/remotes.d/flathub.flatpakrepo
	# distrobox (CLI apps on the read-only system) under runit: crun instead
	# of runc, and a private PID namespace per box, or boxes can't be created
	# or stopped rootless. See the comments in each file.
	install -Dm644 ./immutable/containers/50-d77-runit.conf \
		"$INCLUDEDIR"/etc/containers/containers.conf.d/50-d77-runit.conf
	install -Dm644 ./immutable/distrobox/distrobox.conf \
		"$INCLUDEDIR"/etc/distrobox/distrobox.conf
	# Installs Firefox (the default browser) from Flathub on the first boot
	# with network; not an xbps package, so enabled here directly, like
	# acpi-gpe-guard in include_base.
	install -Dm755 ./immutable/sv/d77-firstboot-flatpak/run \
		"$INCLUDEDIR"/etc/sv/d77-firstboot-flatpak/run
	install -Dm755 ./immutable/sv/d77-firstboot-flatpak/log/run \
		"$INCLUDEDIR"/etc/sv/d77-firstboot-flatpak/log/run
	# Runtime state in /run, as xbps-installed services have it, not in the
	# persistent /etc.
	ln -sf /run/runit/supervise.d77-firstboot-flatpak \
		"$INCLUDEDIR"/etc/sv/d77-firstboot-flatpak/supervise
	ln -sf /run/runit/supervise.d77-firstboot-flatpak-log \
		"$INCLUDEDIR"/etc/sv/d77-firstboot-flatpak/log/supervise
	mkdir -p "$INCLUDEDIR"/etc/runit/runsvdir/default
	ln -sf /etc/sv/d77-firstboot-flatpak \
		"$INCLUDEDIR"/etc/runit/runsvdir/default/d77-firstboot-flatpak
	# Boots installed systems from their slot; mklive.sh builds the slot
	# initramfs with it. d77-install-slot is what the installer runs.
	mkdir -p "$INCLUDEDIR"/usr/lib/dracut/modules.d
	cp -r ./immutable/dracut/90d77-immutable "$INCLUDEDIR"/usr/lib/dracut/modules.d/
	install -Dm755 ./immutable/d77-install-slot "$INCLUDEDIR"/usr/bin/d77-install-slot
	d77_include_updater "$ARCH" "$VARIANT"
	d77_include_zram
	d77_supervise_in_run acpi-gpe-guard
	# Calamares and its configuration only in the live-only layer.
	mkdir -p "$LIVE_INCLUDEDIR"/etc/calamares
	cp -r ./common/calamares/. "$LIVE_INCLUDEDIR"/etc/calamares/
	cp -r ./immutable/calamares/. "$LIVE_INCLUDEDIR"/etc/calamares/
	install -Dm755 ./immutable/d77-calamares "$LIVE_INCLUDEDIR"/usr/bin/d77-calamares
	# The live user's home is made from /etc/skel with the live layer already
	# merged, so this icon is on the live desktop only. Executable, or Plasma
	# asks whether to trust it before running it.
	install -Dm755 ./immutable/live/install-d77void.desktop \
		"$LIVE_INCLUDEDIR"/etc/skel/Desktop/install-d77void.desktop
	# The installed system uses the Flatpak desktop id. Make that same id open
	# the native Firefox package which exists only in the live session.
	mkdir -p "$LIVE_INCLUDEDIR"/usr/share/applications
	ln -sf firefox.desktop "$LIVE_INCLUDEDIR"/usr/share/applications/org.mozilla.firefox.desktop
}

build_image() {
	IMG=d77void-live-${ARCH}-${DATE}-${VARIANT}.iso

	A11Y_PKGS="espeakup void-live-audio brltty"
	FONTS="font-misc-misc terminus-font dejavu-fonts-ttf"
	# Immutable: no package-management, RAID/LVM or live-install tooling in the image
	PKGS="cryptsetup chrony gvfs $A11Y_PKGS grub-i386-efi grub-x86_64-efi"
	WAYLAND_PKGS="mesa-dri $FONTS orca"
	XORG_PKGS="xorg-video-drivers $FONTS xorg-minimal xorg-input-drivers setxkbmap xauth orca"
	# Nothing can be added to the installed system with xbps, so the image
	# carries the full desktop; extra apps come from Flatpak. Firefox comes
	# from Flathub too: the browser can't wait for the next image for
	# security fixes.
	D77_IMMUTABLE="acpi alsa-pipewire alsa-utils arc-theme bash-completion bc bluez ca-certificates crun cups cups-browsed curl discover distrobox elogind ethtool fastfetch ffmpeg flatpak font-hack-ttf font-JetBrainsMono gettext gimp git github-cli htop inxi jq kvantum minisign nano NetworkManager nerd-fonts-symbols-ttf papirus-icon-theme pipewire plymouth podman polkit power-profiles-daemon pulseaudio-utils smartmontools transmission-qt ufw unzip usbutils util-linux vim wget wireplumber xdelta3 xdg-user-dirs xdg-utils xorg-server zramen"
	PKGS="$PKGS $XORG_PKGS $WAYLAND_PKGS $D77_IMMUTABLE grub ark kde-plasma kde-baseapps gwenview haruna okular qt5-graphicaleffects spectacle yakuake"
	# Only in the live session (live-layer.sqfs), never on the installed system.
	LIVE_PKGS="firefox calamares rsync"
	# sshd stays installed but disabled: an image for beginners must not expose ssh by default
	SERVICES="chronyd bluetoothd cupsd cups-browsed dbus NetworkManager polkitd power-profiles-daemon zramen"

	include_identity
	d77_image_identity "$VARIANT"
	include_plasma
	include_plymouth

	# The live image has no text-mode installer: Calamares installs.
	mkdir -p "$INCLUDEDIR"/usr/bin
	printf "#!/bin/sh\necho 'd77void-installer is not supported on this live image'\n" > "$INCLUDEDIR"/usr/bin/d77void-installer
	chmod 755 "$INCLUDEDIR"/usr/bin/d77void-installer

	setup_pipewire

	# -X: the image has no package manager (immutable/strip-xbps.sh).
	LIVE_ARGS=(-q "$LIVE_PKGS" -J "$LIVE_INCLUDEDIR" -X)
	ACCOUNTS=$(d77_accounts_dir "$ARCH" "$VARIANT")
	[ -n "$ACCOUNTS" ] && LIVE_ARGS+=(-A "$ACCOUNTS")
	ROOTDIR="$BUILD_ROOT" ./mklive.sh -a "$ARCH" -o "$IMG" -p "$PKGS" \
		"${LIVE_ARGS[@]}" -S "$SERVICES" -I "$INCLUDEDIR" \
		-c "$BUILD_ROOT/xbps-cachedir-$ARCH" -H "$BUILD_ROOT/xbps-cachedir-host" \
		${REPO} "$@"

	cleanup
}

if [ ! -x mklive.sh ]; then
	echo mklive.sh not found >&2
	exit 1
fi

# common/.bash_it is a git submodule: a clone without --recursive leaves it
# empty, and the skel's .bashrc then fails to source bash_it.sh.
if [ ! -f common/.bash_it/bash_it.sh ]; then
	echo "common/.bash_it is empty: run 'git submodule update --init' first." >&2
	exit 1
fi

# Everything mklive writes (build tree, rootfs, squashfs, xbps caches)
# goes under build/. On btrfs it must be No_COW (chattr +C): copy-on-write
# there has already produced corrupt ISOs. The flag is only inherited by
# files created after it is set, so it is applied while build/ is empty and
# the build refuses to run if an existing build/ lacks it.
BUILD_ROOT="$(pwd -P)/build"
if [ ! -d "$BUILD_ROOT" ]; then
	mkdir -p "$BUILD_ROOT"
	[ "$(stat -f -c %T "$BUILD_ROOT")" = btrfs ] && chattr +C "$BUILD_ROOT"
fi
if [ "$(stat -f -c %T "$BUILD_ROOT")" = btrfs ] &&
	! lsattr -d "$BUILD_ROOT" | cut -d' ' -f1 | grep -q C; then
	echo "$BUILD_ROOT is on btrfs without No_COW (chattr +C)." >&2
	echo "Remove it (rm -rf build) and run again: it is recreated with +C." >&2
	exit 1
fi

build_image "$@"
