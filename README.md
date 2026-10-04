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
> It already installs and boots on real hardware, but automatic updates are not
> ready yet. Do not use it as your main system.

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
- **No package manager on the installed system:** XBPS is only used to build
  the image. `xbps-install` fails on purpose on an installed system.

## How it works

```
GRUB (d77 theme)
├── d77void                     → active slot (A or B)
├── previous version (planned)  → the other slot
└── factory /etc                → boot with factory /etc and /var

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
- An update always goes to the slot that is not in use. If the new version does
  not reach the login screen, the system goes back to the previous one on its
  own. This part is being implemented (see `PLANO.md`, Atualizações section,
  in Portuguese).

## Differences from d77void

| | d77void | d77void Immutable |
|---|---|---|
| System | regular Void installation | read-only image in A/B slots |
| Variants | dozens of WMs and DEs | Plasma only (for now) |
| Installing software | `xbps-install` | Flatpak and Distrobox |
| Updates | `xbps-install -Su` | whole image, with rollback (in progress) |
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
