# d77void Immutable: build, install and use

> [!WARNING]
> Work in progress, heading for a Technology Preview in January 2027.
> Automatic updates are not ready yet.

## Building the ISO

### Requirements

- A Void Linux x86_64 (glibc) machine with `sudo` access.
- At least 20 GB free on the disk holding the clone; each build takes a while.
- The d77void package repository, which provides Calamares and Distrobox (the
  latter is not in the Void repositories). The build command below already
  adds it with `-r`.

### Getting the code

```sh
git clone https://github.com/dani-77/d77-immutable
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

### Steps

1. Write the ISO to a USB stick (for example `sudo dd if=<iso> of=/dev/sdX
   bs=4M status=progress`, after making sure which device is the right one).
2. Boot the machine from the stick. The live session opens Plasma as user
   `anon` (password `voidlinux`).
3. Open the installer and follow the steps: language, time zone, keyboard,
   disk and user.
4. Reboot without the stick.

The installer creates the partitions automatically: GPT with an EFI partition
on UEFI, MBR on Legacy BIOS. Installing on Legacy BIOS to a GPT disk requires
an existing `bios_grub` partition. Encryption, LVM, swap and additional
partitions are not offered yet. The installation does not need a network
connection.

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
- **`xbps-install` does not work** on the installed system: `/usr` is
  read-only. Anything missing from the system goes into a new image.
- **Configuration in `/etc`:** changes are kept across reboots and updates.

### Recovery

The GRUB menu has a **factory /etc** entry that boots with the factory `/etc`
and `/var` while keeping the user accounts. Use it to log in and fix a broken
configuration; changes made there are not kept, and the next normal boot
returns to the previous state.

## Updates

Not available yet. Once ready, the system downloads the new image to the slot
that is not in use, checks its signature, tells you in Plasma that a reboot is
needed and, if the new version does not reach the login screen, goes back to
the previous one on its own. The full design is in `PLANO.md`, Atualizações
section; publishing images is documented in
[`immutable/README.md`](immutable/README.md) (both in Portuguese).

## Testing without installing to a real disk

For development, `immutable/tools/mkslotdisk.sh` installs from an ISO onto a
disk image file in `build/` (to boot in QEMU) or onto a USB stick (to test real
hardware without touching the internal disk):

```sh
sudo immutable/tools/mkslotdisk.sh d77void-live-x86_64-<date>-plasma.iso
sudo immutable/tools/mkslotdisk.sh --usb /dev/sdX d77void-live-x86_64-<date>-plasma.iso
```

The test user is `anon` / `voidlinux`, as in the live session.

## Credits

- [void-mklive](https://github.com/void-linux/void-mklive), the base of the
  build scripts.
- [Nizarjh: blackhole-vl](https://github.com/Event-Horizon-VL/blackhole-vl):
  inspiration for the original d77void README.
