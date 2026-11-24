# d77void Immutable: build, install and use

> [!WARNING]
> Work in progress, heading for a Technology Preview in January 2027. Until
> then a new test image is published every week as an update for installed
> systems: expect changes. There is no ISO to download yet; build it as
> described below.

## Building the ISO

### Requirements

- A Void Linux x86_64 (glibc) machine with `sudo` access.
- At least 20 GB free on the disk holding the clone; each build takes a while.
  On btrfs, `build/` is created without copy-on-write (`chattr +C`), which the
  build needs; if an existing `build/` lacks it, the build stops and says how
  to fix it.
- The d77void package repository, which provides Calamares and Distrobox (the
  latter is not in the Void repositories). The build command below already
  adds it with `-r`.

### Getting the code

```sh
git clone https://github.com/d77void/d77-immutable
cd d77-immutable
git submodule update --init --checkout
```

### Building

```sh
sudo ./mkd77.sh -R YYYYMMDD.N \
	-r https://sourceforge.net/projects/d77void/files/d77void-repo \
	-b plasma -- -T d77void
```

- `-b plasma` is the only immutable variant.
- `-R YYYYMMDD.N` is the version recorded in the image (for example
  `20261103.1`). Without `-R` the version is `<date>.0`: fine for testing, but
  it can never be published as an update.
- `./d77` is a shortcut to `mkd77.sh`, with the same options.

The result is `d77void-live-x86_64-<date>-plasma.iso`, about 3 GB. To check
what went into the image (version, kernel, system accounts):

```sh
immutable/tools/check-update-build.sh d77void-live-x86_64-<date>-plasma.iso
```

Each line reads `PASS` or `FAIL`.

## Installing

### Machine requirements

- x86_64, UEFI or Legacy BIOS.
- At least 4 GB of RAM.
- A disk of at least 24 GB, which is **wiped entirely**. Two slots of about
  3 GB each are needed, plus room for the user's data.
- On UEFI, **Secure Boot must be off**: the boot loader is not signed yet.

### Steps

1. Write the ISO to a USB stick (for example `sudo dd if=<iso> of=/dev/sdX
   bs=4M status=progress`, after making sure which device is the right one).
2. Boot the machine from the stick. The live session opens Plasma as user
   `anon` (password `voidlinux`).
3. Double-click **Install d77void** on the desktop and follow the steps:
   language, time zone, keyboard, disk and user.
4. Reboot without the stick.

The installer creates the partitions automatically: GPT with an EFI partition
on UEFI, MBR on Legacy BIOS. Installing on Legacy BIOS to a GPT disk requires
an existing `bios_grub` partition. Encryption, LVM, a swap partition and
additional partitions are not offered: swap is compressed in RAM (zram, half
of the RAM, at most 8 GB), so hibernation is not available. The installation
does not need a network connection.

On UEFI the system boots from the firmware's default path
(`EFI/BOOT/BOOTX64.EFI`) and does not add an entry of its own. If the machine
had another system and that one still starts first, change the boot order in
the firmware settings (and remove the old entry if it is no longer needed).

## After installing

- **First boot with a network connection:** Firefox is installed automatically
  from Flathub.
- **Graphical applications:** through Discover or with
  `flatpak install flathub <app>`. They update at any time, without waiting
  for a new image.
- **Command-line and development tools:** inside a Distrobox container, for
  example:

  ```sh
  distrobox create -n void -i ghcr.io/void-linux/void-glibc-full
  distrobox enter void
  ```

  Containers live in `~/.local/share/containers` and survive system updates.
  More recipes (a separate home for the container, a file with all your
  containers) are in the [README](README.md#command-line-tools-with-distrobox).
- **There is no `xbps-install`:** the image has no package manager, and `/usr`
  is read-only. Anything missing from the system goes into a new image.
- **Configuration in `/etc`:** changes are kept across reboots and updates.
  A file you change keeps your version even when a new image changes it, so
  after updates it is worth checking what differs from the image:

  ```sh
  sudo d77-etc-diff                      # list what differs from the image
  sudo d77-etc-diff sddm.conf.d/x.conf   # show the differences in one file
  sudo d77-etc-diff --reset <file>       # go back to the image's version
  ```

  Account files (`passwd`, `shadow`, `group`...) always differ and are never
  reset. Neither is `fstab`: the installer writes it for each machine (on UEFI
  it mounts the EFI partition, where updates are recorded), so edit it instead.

### Recovery

After the first update, the GRUB menu has a **d77void (previous version)**
entry that boots the other slot: use it if the new version starts but
misbehaves.

The **d77void (factory /etc and /var, changes not kept)** entry boots with the
factory `/etc` and `/var` while keeping the user accounts. Use it to log in
when a broken configuration stops the normal boot, and to see what is wrong.
Changes made there, including fixes, are not kept: the next normal boot
returns to the previous state. To fix a file for good, compare it with the
image's (`sudo d77-etc-diff <file>`), then boot normally and change it there.

## Updates

Updates are automatic. Three minutes after boot, and then every 6 hours, the
system checks SourceForge for a newer image. When there is one:

1. It downloads it to the slot that is not in use. A machine one or two
   versions behind downloads only what changed (a delta, typically a few
   hundred MB) and rebuilds the new image from the one in use; otherwise it
   downloads the whole image (about 2.8 GB). Either way the result is checked
   against the same signed checksum. If the
   connection drops it tries again for about 5 minutes, then every 10
   minutes, always resuming where it stopped, also after a restart. The
   machine does not go to sleep while it downloads. The signature and
   checksum are verified; the system in use is never touched.
2. Plasma shows **Update ready**, which stays on the screen until you close it.
   Restart when it suits you.
3. The new version is tried once. If it reaches the login screen it is kept.
   If it does not (for example it hangs), turn the machine off and on: it goes
   back to the previous version by itself and Plasma shows **Update did not
   start**. Nothing is lost.

Useful commands:

```sh
d77-update check                     # is there a newer version?
sudo cat /var/log/d77-update/current # what the automatic check did
grep IMAGE_VERSION /etc/os-release   # the version in use
```

To only look for updates without downloading them, put `POLICY=check` in
`/etc/d77/update.conf`: Plasma then shows **Update available** when there is
a newer version, and `sudo d77-update stage --now` downloads it when you
choose. `POLICY=disabled` turns updates off.

The full design is in `PLANO.md`, Atualizações section; publishing images is
documented in [`immutable/README.md`](immutable/README.md) (both in
Portuguese).

## Testing without installing to a real disk

For development, `immutable/tools/mkslotdisk.sh` installs from an ISO onto a
disk image file in `build/` (to boot in QEMU) or onto a USB disk (to test real
hardware without touching the internal disk). The USB disk can be a stick or,
much faster to use, an SSD in a USB enclosure; it is **wiped entirely**, and
only whole disks connected by USB are accepted.

```sh
sudo immutable/tools/mkslotdisk.sh d77void-live-x86_64-<date>-plasma.iso
sudo immutable/tools/mkslotdisk.sh --usb /dev/sdX d77void-live-x86_64-<date>-plasma.iso
sudo immutable/tools/mkslotdisk.sh --usb /dev/sdX --bios d77void-live-x86_64-<date>-plasma.iso
```

Without `--bios` the disk boots on UEFI; with it, on Legacy BIOS and SeaBIOS
(for example a ThinkPad with Libreboot). The test user is `anon` /
`voidlinux`, as in the live session.

## Credits

- [void-mklive](https://github.com/void-linux/void-mklive), the base of the
  build scripts.
- [Nizarjh: blackhole-vl](https://github.com/Event-Horizon-VL/blackhole-vl):
  inspiration for the original d77void README.
