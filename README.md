<p align="center">
  <img src="assets/logo.png" width="128" alt="d77void logo">
</p>

<h1 align="center">d77void Immutable</h1>

<p align="center">
  An immutable Void Linux, with runit and without systemd.
</p>

---

> [!WARNING]
> **Work in progress.** The goal is a Technology Preview on 6 January 2027.
> It installs, boots and updates itself on real hardware (UEFI, Legacy BIOS
> and coreboot), but it is still a test system: do not use it as your main
> system. There is no ISO to download yet: build it as described in
> [`INSTALL.md`](INSTALL.md).

> [!NOTE]
> This project is **not affiliated with or endorsed by the Void Linux project**
> or its maintainers.

## What it is

d77void Immutable is a variant of [d77void](https://github.com/d77void/d77void)
where the system is a read-only image, replaced as a whole on every update,
with the previous version always available to go back to. "Immutable" means
the same as on Fedora Silverblue: `/etc`, `/var` and `/home` stay writable;
the rest of the system does not change while it runs.

- **Base:** Void Linux (glibc, x86_64) with runit. No systemd.
- **Desktop:** KDE Plasma (the only variant in the Technology Preview).
- **Installer:** Calamares, with the d77void branding.
- **Applications:** Flatpak (Discover and Flathub) for graphical apps;
  Distrobox with Podman for command-line and development tools. Firefox comes
  from Flathub and is installed on the first boot with a network connection.
- **No package manager in the image:** XBPS is only used to build the image
  and is left out of it, both installed and live. The list of the image's
  packages stays in `/var/db/xbps`, read-only.

## How it works

```
GRUB (d77 theme)
├── d77void                                  → the confirmed slot (A or B)
├── d77void (factory /etc and /var, …)       → recovery: factory configuration
└── d77void (previous version)               → the other slot, after the first update

d77 partition (ext4)
├── slots/A/root.sqfs, vmlinuz, initramfs
├── slots/B/...
├── state/etc, state/var, state/root   (persistent)
└── home
```

- Each slot holds a complete SquashFS image of the system, with its kernel and
  initramfs. The live ISO uses exactly the same image that goes to the disk.
- At boot, the initramfs mounts the slot's image and composes the root: `/usr`
  read-only, `/etc` and `/var` with the user's changes kept in `/state`, and a
  persistent `/home`.
- Updates are whole images, signed with [minisign](https://jedisct1.github.io/minisign/)
  and published on SourceForge. The system looks for one 3 minutes after
  boot and then every 6 hours, downloads it to the slot that is not in use
  (resuming if the connection drops) and asks you to restart. A machine one
  or two versions behind downloads only a delta, about a tenth of the image.
- The new version is tried once. If it reaches the login screen it becomes
  the normal one; if it does not, the next boot goes back to the previous
  version on its own and tells you so. The previous version also stays in the
  GRUB menu.
- Swap is compressed in RAM (zram); there is no swap partition.

### Tested on

Installed, then updated automatically to a newer test image and confirmed:

| Machine | Firmware |
|---|---|
| NovaCustom NV41 | Dasharo (coreboot with UEFI) |
| LibreTrend Librebox LT1000 | coreboot with SeaBIOS (Legacy) |
| Lenovo T480s, from an SSD on USB | Libreboot with SeaBIOS (Legacy) |
| Toshiba Z930 | Legacy BIOS |

Before every published image, QEMU checks that a good update is booted and
confirmed, and that a broken kernel or image falls back on its own. A power
cut during the download and a wrong signature were also tested on purpose.

## Command-line tools with Distrobox

Command-line and development tools go in a Distrobox container: a full Void
(or any other distribution) where `xbps-install` works, sharing your files
and your display with the system. The read-only system is never touched.

```sh
mkdir -p ~/boxes/Void
distrobox create --name void \
  --image ghcr.io/void-linux/void-glibc-full:latest \
  --home ~/boxes/Void \
  --unshare-process
distrobox enter void
```

On d77void Immutable every new container already gets its own processes, as
with `--unshare-process` (without it, `distrobox stop` hangs on a system
without systemd), so that option is only there to make the recipe work
elsewhere too.

Inside it, `sudo xbps-install -S <package>` installs as on a regular Void.
The first `create` downloads the image and the first `enter` sets the
container up, so both take a while.

Useful options of `distrobox create` (all of them: `distrobox create --help`):

| Option | Effect |
|---|---|
| `--home <dir>` | the container's home is `<dir>`, so its dotfiles stay out of yours |
| `--volume <dir>:<dir>` | shares one more directory of the system with it |
| `--unshare-process` | its own processes: `ps` inside shows only the container's (the default here) |
| `--unshare-ipc` | its own shared memory |
| `--unshare-netns` | its own network, separate from the system's |
| `--unshare-devsys` | no access to the system's devices in `/dev` |
| `--unshare-groups` | your extra groups (`audio`, `video`, …) are not passed to it |
| `--unshare-all` | all of the `--unshare-…` options |

Other images: `ghcr.io/void-linux/void-musl-full` (musl), or any other
distribution's (`docker.io/library/debian`, `quay.io/fedora/fedora`, …).

| Command | |
|---|---|
| `distrobox list` | the containers and their state |
| `distrobox enter <name>` | a shell inside it |
| `distrobox stop <name>` | stops it |
| `distrobox rm <name>` | removes it (a `--home` directory is kept) |
| `distrobox-export --app <app>` | run inside: adds the app to the system's menu |

To avoid retyping (and misremembering) the options, write them once in a file,
for example `~/boxes/boxes.ini`, one section per container:

```ini
[void]
image=ghcr.io/void-linux/void-glibc-full:latest
home=~/boxes/Void
unshare_process=true
```

Then this creates every container in the file that does not exist yet:

```sh
distrobox assemble create --file ~/boxes/boxes.ini
```

The keys are the options of `distrobox create` with `_` for `-`
(`unshare_netns=true`, `volume=/srv/data:/srv/data`, …).
`distrobox assemble create --replace --file …` deletes and recreates them,
and `distrobox assemble rm --file …` removes them (their `home` directories
are kept).

## Differences from d77void

| | d77void | d77void Immutable |
|---|---|---|
| System | regular Void installation | read-only image in A/B slots |
| Variants | dozens of WMs and DEs | Plasma only (for now) |
| Installing software | `xbps-install` | Flatpak and Distrobox |
| Updates | `xbps-install -Su` | whole image, automatic, with rollback |
| libc | glibc and musl | glibc |

## Documentation

- [`INSTALL.md`](INSTALL.md): building the ISO, installing and using it.
- [`immutable/README.md`](immutable/README.md) (Portuguese): technical details
  of the slot installation, the live-only layer and update publishing.
- [`PLANO.md`](PLANO.md) (Portuguese): plan, decisions taken, tests done and
  remaining work.

## Repository

A fork of `d77void/d77void`, itself derived from
[void-mklive](https://github.com/void-linux/void-mklive). The code specific to
the immutable system lives in `immutable/`; the other files come from d77void
and are changed as little as possible.
