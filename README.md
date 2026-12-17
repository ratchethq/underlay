<h1 align="center">Underlay · Hummingbird</h1>

<p align="center">
  Fedora Hummingbird with the Omarchy desktop on an Apple silicon Mac,<br>
  full screen, as a single Mac app.
</p>

This is a fork of [Underlay](https://github.com/seg6/underlay) by
[seg6](https://github.com/seg6). Underlay runs Linux in a virtual machine
on a Mac and gives it the whole display, the keyboard and the trackpad,
rendering on the Mac's GPU at the panel's refresh rate. Upstream's guest
is Arch Linux ARM. This fork adds a second one and is built around it:

- **Fedora Hummingbird**, an image-based Fedora. The whole system is one
  container image and `/usr` is read-only.
- **bootc**. The image is built with `podman` from a Containerfile,
  written to a disk, and updated in place with `bootc upgrade`.
- **Omarchy's desktop**. Hyprland set up as
  [Omarchy](https://omarchy.org) sets it up: its shell, themes, menus and
  key bindings, staged from Omarchy's own recipes at a pinned release.

## Credits

The app, `underlayd`, the patches to libkrun, virglrenderer, Mesa and the
kernel, the guest agent and nearly all of the documentation are the work
of the upstream project, [seg6/underlay](https://github.com/seg6/underlay).
Everything that makes a Linux desktop on a Mac feel native here comes
from there. If this is useful to you, consider supporting upstream's
author on [Ko-fi](https://ko-fi.com/seg6_).

The desktop is [Omarchy](https://github.com/basecamp/omarchy)'s, and the
base image is the Fedora Hummingbird community's
(`quay.io/hummingbird-community/bootc-os`).

## Status

The image and the disk build. The disk boots in the app to Hyprland with
Omarchy's shell, drawn through the Mac's GPU, with SELinux enforcing.
Parts of it are untried, among them the bundled app's first run and much
of Omarchy in daily use.
[docs/hummingbird.md](docs/hummingbird.md#what-has-and-has-not-been-checked)
lists exactly what has run and what has not.

There are no releases of this fork yet. It is built from source.

## What is different from upstream

| Area | This fork |
|---|---|
| Guest | Fedora Hummingbird as a bootc image (`guest/hummingbird/`), beside upstream's Arch guest. Either can be built, and both can run on one Mac ([Building](#building)) |
| Kernel | Hummingbird's own, with two modules built for it from upstream's patches, instead of a kernel built from source |
| Desktop | In the image: Hyprland as Omarchy, or plain Hyprland. `underlay-desktop` switches between them |
| Updates | `sudo bootc upgrade && sudo reboot`, from the registry the image is pushed to |
| Security | SELinux enforcing, with a policy module for the guest agent |
| Virtual machines in Linux | On an M3 or later, a machine can be given KVM (`/dev/kvm`) from its settings |
| Memory | Memory that Linux frees goes back to the Mac |
| USB | `underlay-usb attach VENDOR:PRODUCT` gives the running machine one of the Mac's USB devices |
| Networking | Forwarded ports on the Mac's `localhost`, or an address of its own on the Mac's network through an existing [socket_vmnet](https://github.com/lima-vm/socket_vmnet) bridge |

What the guest gets from the Mac is the same as upstream's: a Wayland
desktop at native resolution paced by the Mac's vsync, Vulkan 1.4 and
OpenGL 4.6 on the Mac's GPU, every key and the trackpad as a multitouch
touchpad, sound, the microphone, the battery, sleep, shared folders
under `/mnt/mac`, one clipboard, and Touch ID for `sudo`.

### Known limitations

- [USB sharing](docs/peripherals.md) requires an explicit Terminal command. USB audio and video transfers are unsupported.
- Video decoding is not hardware accelerated.
- Disk encryption from the app's settings is not ported to this guest.
- Boot is slower than the Arch guest's: there is a boot loader timeout
  and an initramfs stage.
- Some of Omarchy is left out or does not work: what configures Arch,
  its package and update commands, and several of its own apps, which
  are not built yet.
  [docs/hummingbird.md](docs/hummingbird.md#omarchy-what-is-in-and-what-is-not)
  has the list.
- The first-run window, the icon and some wording in the app still say
  Arch.

## Requirements

- A Mac with Apple silicon
- macOS 26 or later
- To build: Xcode's command-line tools, Rust, Go, the Homebrew packages
  listed in [docs/building.md](docs/building.md), and `podman` with a
  rootful machine (`podman machine init --rootful`)

## Building

Both guests use the same app. The host is built once:

```sh
vendor/build.sh                 # libkrun, virglrenderer and KosmicKrisp with the project's patches
dist/dev-build.sh               # underlayd and the app
```

What the bundle carries decides which guest a new machine gets: a
finished Hummingbird disk, or the builder that installs Arch Linux ARM.

### Fedora Hummingbird

```sh
guest/hummingbird/build.sh -t ghcr.io/YOU/underlay-hummingbird:latest
                                # the image, and target/hummingbird/disk.img
dist/bundle.sh -i target/hummingbird/disk.img
                                # target/Underlay.app with the disk inside, about 1.7 GB
```

Copy `target/Underlay.app` to `/Applications` and open it. The first run
asks for a Linux account, unpacks the disk and boots it into Omarchy. To
run from the checkout instead, in a window, see
[docs/hummingbird.md](docs/hummingbird.md#building).

### Arch Linux ARM

This is upstream's guest, unchanged. Its kernel, the two Underlay
packages and the image builder are built in an Arch Linux ARM
container on arm64 Linux, with `docker`:

```sh
guest/build.sh container        # the container image "alarm"
docker run --rm -v "$PWD":/src:ro -v "$PWD/target/guest":/out alarm /src/guest/build.sh kernel
docker run --rm -v "$PWD":/src:ro -v "$PWD/target/guest":/out alarm /src/guest/build.sh packages
                                # target/guest/Image, builder.img and pkgs/
```

Without an arm64 Linux machine, the `build` workflow does the same on
GitHub's runners. Run it by hand and take its `guest` artifact:

```sh
gh workflow run build.yml -R ratchethq/underlay
gh run download RUN_ID -R ratchethq/underlay -n guest -D target/guest
```

That run also leaves a finished `Underlay.dmg`, with the Arch builder
inside, as its `Underlay` artifact. To bundle it yourself instead:

```sh
dist/bundle.sh -k target/guest/Image -b target/guest/builder.img -p target/guest/pkgs \
    -o target/Underlay-Arch.app # about 160 MB
```

The first run asks for a Linux account and a desktop (KDE Plasma,
Hyprland, GNOME or a console). It then downloads Arch Linux ARM from its
mirrors (1 to 3 GB, depending on the desktop), builds the disk and boots
it. [docs/building.md](docs/building.md) has the details, and how to
build an Arch disk on the Mac to run from the checkout.

### Both on one Mac

Every build of the app keeps its machines in the same place,
`~/Library/Application Support/Underlay/machines`, and every disk boots
the same way, through the VM's EFI firmware and the disk's own boot
loader. So one Mac can have Hummingbird and Arch machines side by side:

1. Build both bundles, for example `Underlay.app` (Hummingbird) and
   `Underlay-Arch.app` (Arch).
2. To make a machine, open the app with the guest you want, then go to
   Settings (⌃⌥⌘,), choose **Machines** and click **New Machine…**. The
   machine's first start makes its disk from what that app carries.
3. Once a machine has a disk, either app opens it: go to **Machines**
   and choose **Open**.

One bundle cannot carry both guests yet. Given `-i` and `-k`/`-b`
together, the app always unpacks the disk and never uses the builder. An
Arch machine opened from the Hummingbird app gets no updates to
Underlay's own packages, because only the Arch bundle has the repository
they come from.

## Usage

Every key goes to Linux. The app reserves a small set of chords that use
Control-Option-Command:

| Shortcut | Action |
|---|---|
| ⌃⌥⌘H | Switch between Linux and macOS |
| ⌃⌥⌘W | Enter or exit full screen |
| ⌃⌥⌘, | Open Underlay's settings |
| ⌃⌥⌘S | Suspend Linux and switch to macOS |
| ⌃⌥⌘R | Restart Linux |
| ⌃⌥⌘Q | Shut Linux down and quit |
| ⌃⌥⌘D | Switch the display under the pointer between systems in full screen with multiple displays |
| ⌃⌥⌘F | Show or hide frame statistics |

In the desktop, Omarchy's bindings apply. Super is the Command key:
Super+Space opens the launcher and Super+K shows the key bindings.

Closing a window leaves Underlay in the menu bar. Choose **Open Linux**
to return to a running machine. **Suspend** in Linux or Underlay pauses
the Linux desktop and leaves macOS awake. Choose **Resume Linux** or
press ⌃⌥⌘H to return. Linux system services can still run while suspended.
**Power Off** returns to the library. **Power Off Linux and Quit** exits Underlay.

During your first installation, you can add the `underlay` command to
Terminal on the Mac. You can also install it later in **Settings → General
→ Terminal**. Underlay creates a link at `/usr/local/bin/underlay` and
leaves existing files alone. Once Linux is running, try these commands in
Terminal.

```sh
underlay                  # a login shell in Linux
underlay make -j8         # run one command; the exit status is the command's
tar c . | underlay tar x  # pipes work in both directions
```

Hummingbird is an image, so it is not changed package by package. It is
updated as a whole:

```sh
sudo bootc upgrade && sudo reboot
```

Arch is an ordinary Arch Linux installation, updated with
`sudo pacman -Syu`, kernel included. Underlay's own packages come from
the app.

## Working on this fork

[AGENTS.md](AGENTS.md) describes the branches, the commit style and how
changes are taken from upstream.

## Documentation

| Document | Contents |
|---|---|
| [Architecture](docs/architecture.md) | The components, the repository layout and how each subsystem works |
| [Building](docs/building.md) | Building the host, the guest packages, the disk image and the app bundle |
| [Fedora Hummingbird guest](docs/hummingbird.md) | The Hummingbird guest: how it is built, updated and set up, what of Omarchy is in it, and what has been checked |
| [Design decisions](docs/design.md) | The significant technical choices and the alternatives that were considered |
| [Security](docs/security.md) | The trust boundary between the guest and the host |
| [Patches](docs/patches.md) | The patches carried on libkrun, virglrenderer, Mesa and the Linux kernel |
| [Benchmarking](docs/benchmarking.md) | The measurement harness and its suites |

## Licence

Licensed under the GNU General Public License, version 3, as upstream is.
See [LICENSE](LICENSE).

The patch series modify other projects and remain under those projects'
licences: `patches/libkrun` is Apache-2.0, `patches/mesa` and
`patches/virglrenderer` are MIT, and the kernel patches in `guest/kernel`
are GPL-2.0. Omarchy is MIT-licensed; its files are fetched when the image
is built and are not in this repository.

This is an independent project. It is not affiliated with the upstream
Underlay project, Fedora, Red Hat, Omarchy, Basecamp, Arch Linux or
Apple.
