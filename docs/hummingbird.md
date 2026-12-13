# Fedora Hummingbird as the guest

Underlay's guest is stock Arch Linux ARM. This document covers a second
guest: Fedora Hummingbird, with a Hyprland desktop set up as Omarchy sets
one up. The host (the app, `underlayd`, libkrun, virglrenderer,
KosmicKrisp) is unchanged. Everything here is under `guest/hummingbird/`.

**Status: the image and the disk build, and the disk boots in the app,
in a window, to Hyprland with Omarchy's shell, drawn through the Mac's
GPU. Full screen, the app's first run and parts of Omarchy have not
been tried.** The
section [What has and has not been checked](#what-has-and-has-not-been-checked)
says exactly which parts have run.

## Contents

- [What the guest gets from the Mac](#what-the-guest-gets-from-the-mac)
- [How it differs from the Arch guest](#how-it-differs-from-the-arch-guest)
- [Building](#building)
- [Updating](#updating)
- [The kernel](#the-kernel)
- [Packages from two distributions](#packages-from-two-distributions)
- [The desktop](#the-desktop)
- [Omarchy: what is in and what is not](#omarchy-what-is-in-and-what-is-not)
- [Not ported](#not-ported)
- [What has and has not been checked](#what-has-and-has-not-been-checked)

## What the guest gets from the Mac

The same as the Arch guest, because the devices are the same:

| Mac hardware | How Linux sees it |
|---|---|
| GPU (Metal) | Vulkan 1.4 through Venus, run on the host by KosmicKrisp on Metal; OpenGL 4.6 through Zink |
| Displays | virtio-gpu scanouts at native resolution, paced by the Mac's vsync |
| Keyboard, trackpad | evdev devices; the trackpad as a multitouch touchpad |
| Speakers, microphone | virtio-snd on Core Audio |
| Battery, mains, lid, sleep | `underlay_power` and the agent |
| Network | virtio-net through gvproxy |
| Folders, clipboard, Touch ID for sudo | virtio-fs and the agent |

Two things a Linux guest cannot have, on this or any hypervisor on macOS:

- **Metal itself.** No Linux program can call Metal. The GPU is reached
  through Vulkan, which KosmicKrisp translates on the host. GPU compute in
  the guest (llama.cpp's or MLX's Vulkan backends, for instance) runs on
  the Mac's GPU this way.
- **The Neural Engine.** Apple exposes it only through Core ML, to macOS
  processes. There is no device to pass through and no public interface
  to forward. (Omarchy's `omarchy-ane` drives the Neural Engine from Linux
  on bare-metal Apple silicon, where Linux owns the hardware; it does not
  apply inside a VM.) What could be built is a broker: a macOS helper that
  runs Core ML models and takes requests from the guest over vsock, the
  channel the agent already uses. That is new host work and is not here.

Also unchanged from the Arch guest: no camera, no hardware video decoding.

## How it differs from the Arch guest

| | Arch Linux ARM | Fedora Hummingbird |
|---|---|---|
| System | Packages, changed in place by pacman | One container image; `/usr` is read-only |
| Kernel | `linux-underlay`, built from source with five patches | Hummingbird's own, with two modules built for it |
| Boot | systemd-boot, no initramfs | The image's boot loader and initramfs (an image-based root needs one) |
| Disk made by | A builder VM on the Mac at first run | `podman` beforehand; the app carries or is given the disk |
| Desktop | Chosen at first run, installed from the network | In the image: Hyprland, as Omarchy or plain |
| Updates | `pacman -Syu`; Underlay's packages from the app | `bootc upgrade`, from the registry the image is pushed to |
| Disk encryption | From the app's settings | Not ported |

Boot is slower than the Arch guest's sub-second boot: there is a boot
loader menu timeout and an initramfs stage that the Arch guest skips.

## Building

On an Apple silicon Mac with podman (a rootful machine: `podman machine
init --rootful`), or on arm64 Linux as root:

```sh
guest/hummingbird/build.sh -t ghcr.io/YOU/underlay-hummingbird:latest
```

This builds the image from `quay.io/hummingbird-community/bootc-os` and
writes `target/hummingbird/disk.img`. Then build the host as
[building.md](building.md) describes and either bundle the disk:

```sh
dist/bundle.sh -i target/hummingbird/disk.img   # no -p: there is no pacman repository
```

or run it from the checkout:

```sh
host/.build/release/Underlay --underlayd target/release/underlayd -- \
    --disk target/hummingbird/disk.img --net gvproxy.sock
```

Build arguments (`build.sh ... -- --build-arg NAME=VALUE`):

| Argument | Default | Effect |
|---|---|---|
| `BASE` | `quay.io/hummingbird-community/bootc-os:latest` | The Hummingbird image built on |
| `OMARCHY` | `1` | `0` leaves Omarchy out: plain Hyprland only |
| `OMARCHY_PKGS_COMMIT` | `a7235482…` (Omarchy 4.6.1) | The commit of `omarchy-pkgs` whose recipes are run |
| `KMOD_VIRTIO_GPU` | `1` | `0` keeps Fedora's virtio-gpu; run `underlayd` with `--pace guest` |
| `KERNEL_SRC_URL` | from the kernel's version | A tarball of the kernel's sources, for the virtio-gpu module |
| `HYPRLAND_COPR` | `nett00n/hyprland` | The COPR Hyprland comes from |
| `COPR_CHROOT` | `fedora-N-aarch64`, N from `fedora-repos` | The COPR's chroot. dnf's own choice is named after Hummingbird, which no COPR builds for |
| `FEDORA_REPOS` | `fedora-repos` | The package that enables Fedora's repositories |

The app's first-run window still offers KDE Plasma, Hyprland, GNOME and
none. On this guest every choice but none gives the desktop in the image;
`Brand.swift`, the icon and the first-run pages still say Arch.

## Updating

The guest follows the image it was built from. If `-t` named a registry
and the image was pushed there, then in the guest:

```sh
sudo bootc upgrade && sudo reboot
```

and `sudo bootc rollback` returns to the previous image. A disk built
from a local name (`localhost/...`) is pointed at a registry once with
`sudo bootc switch ghcr.io/YOU/underlay-hummingbird:latest`.

`.github/workflows/hummingbird.yml` rebuilds and pushes the image daily.
It has to: Hummingbird rolls, and the image's two modules are built for
one kernel release. An image is always consistent in itself (the modules
are built in the same build that takes the kernel), so a guest never
boots a kernel without its modules; it only stays on the older image
until a build succeeds.

Units are enabled through `files/50-underlay.preset`, not by links in
`/etc`: systemd applies the presets in full on a machine's first boot,
and Fedora's end with `disable *`.

The root filesystem is grown into the machine's disk at each boot by the
base image's own `bootc-generic-growpart.service`.

`/etc` and `/var` (with `/home`) are the machine's own and survive
upgrades. Packages are added by editing `guest/hummingbird/packages` and
rebuilding, not in the running system.

## The kernel

Hummingbird's kernel is kept as it is. Underlay's five kernel patches
become two out-of-tree modules, built in the image build against the
image's own `kernel-devel` (`kmod/build-kmods.sh`):

| Module | From | Installed |
|---|---|---|
| `underlay_power.ko` | `guest/kernel/0103` | `updates/`, loaded by `modules-load.d` |
| `virtio-gpu.ko` | The kernel's own `drivers/gpu/drm/virtio` at the kernel's version, with 0101, 0102, 0104 and 0105 | `updates/`, which `depmod` prefers to the kernel's copy |

The patches in `guest/kernel` are written for Linux 7.3. Hummingbird's
kernel is the Fedora release's own (7.3.8-200.fc44 on 2026-12-12), so
they apply as they are. `kmod/series-7.4/` holds their rebase for when
the kernel moves to 7.4:

- 0101 (host-paced page flips): rebased, context only
- 0102 (cursor plane): unchanged
- 0104 (damage across page flips): dropped, 7.4 has the same change
- 0105 (scanout formats): rebased and smaller, 7.4 already scans out
  ARGB8888 on the primary plane

`build-kmods.sh` picks the newest `series-X.Y` not above the kernel's
version and applies it with no fuzz. When mainline moves under a patch,
the image build stops with the patch's name rather than building a
driver that only nearly fits; the fix is a new `series-X.Y` directory.
`KMOD_VIRTIO_GPU=0` is the way out in the meantime.

What the stock kernel's configuration is assumed to have, all true of
Fedora's arm64 kernels: `VIRTIO_MMIO`, `VIRTIO_BLK`, `DRM_VIRTIO_GPU`,
`SND_VIRTIO`, `VIRTIO_FS`, `VIRTIO_VSOCKETS`, `UDMABUF`, and
`VIRTIO_GPU_F_BLOB_ALIGNMENT` support (Linux 7.2). Transparent huge
pages are set to `always` at boot, since that is not Fedora's default.

## Packages from two distributions

The image's packages come from Hummingbird's repository, Fedora's (the
release `fedora-repos` names, 44 today) and the COPR, which builds for
that Fedora release. Hummingbird is ahead of Fedora in places, and two
things follow:

- Qt is taken from Fedora alone. Hummingbird has `qtbase` and `qtsvg` at
  6.12 and no other Qt module; Fedora's are 6.11, and Qt's modules have
  to be of one release.
- Installing Fedora's packages moves some of Hummingbird's libraries
  back to the release Fedora's were built against: `fmt` (and `dnf5`
  with it), `libicu`, `libtiff`, `nettle`, `gpgme`, `re2`.

## The desktop

A login on the first console starts the desktop, as on the Arch guest
(`/etc/profile.d/underlay-session.sh` runs the line in
`/etc/underlay/session`). `underlay-desktop` chooses the line:

```sh
underlay-desktop                    # omarchy, hyprland or console
sudo underlay-desktop set omarchy   # Hyprland as Omarchy sets it up
sudo underlay-desktop set hyprland  # Hyprland with Underlay's starting configuration
underlay-desktop check omarchy      # says why Omarchy cannot run, if it cannot
```

At first boot `setup-desktop` chooses Omarchy if the check passes, and
plain Hyprland otherwise, saying why. It does so for an account made at
the prompt on the first console too, which the Arch guest leaves with a
shell: the Containerfile adds the call to the image's copy of
`firstboot`. The check is: Omarchy's files are
in the image, the programs its session starts exist, and the image's
Hyprland is the release Omarchy's recipes pin (0.57 for Omarchy 4.6.1;
the image has 0.57.2 from the COPR).

The plain configuration lives in `~/.config/underlay/hypr/`, so it and
Omarchy's `~/.config/hypr/` never overwrite each other.

## Omarchy: what is in and what is not

Omarchy is not ported by hand. The image build runs the `package()` step
of Omarchy's own recipes (`omarchy`, `omarchy-settings`,
`omarchy-themes-backgrounds`) at a pinned commit and keeps what holds on
Fedora (`omarchy/stage`).

In the image:

- Omarchy's commands (`/usr/bin/omarchy-*`), its Quickshell shell,
  themes, backgrounds, Hyprland configuration and defaults, under
  `/usr/share/omarchy`
- The account skeleton (`/etc/skel`), so a new account starts with
  Omarchy's configuration
- The uwsm session environment and user units
- Hyprland 0.57, Quickshell, uwsm, hyprlock, hypridle, hyprpicker,
  hyprsunset, SwayOSD and the portal, from the COPR
- `owe`, Omarchy's wallpaper engine, compiled in the image's build
  stage from its recipe in `omarchy-pkgs`, with its own tests run. Two
  of them are left out, and with them one thing it does: it has ffmpeg
  turn a GIF into a video with `libx264`, which Fedora's ffmpeg lacks,
  so a GIF cannot be a background here
- JetBrainsMono Nerd Font, which the shell takes its icons from and
  Fedora does not package: staged from the recipe in `omarchy-pkgs`
  (`ttf-jetbrains-mono-nerd-basic`), which takes the Nerd Fonts release
  by its checksum
- From Fedora: the terminal, tools and fonts in the `[omarchy]` section
  of `guest/hummingbird/packages`

Left out, and listed in the image at `/usr/share/underlay/omarchy-skipped`:

- Everything of Omarchy's that configures Arch: pacman hooks, mkinitcpio,
  Limine, snapper, PAM, sysctl, system units, plymouth, greetd
- Six of Omarchy's nine sudoers files. Kept are the three whose helpers
  work here and which its shell runs with no terminal to ask a password
  on: the theme's colours for the login screen and for the browser, and
  `timedatectl set-timezone`. Left out: `omarchy-dns` (it wants
  systemd-resolved, which the image lacks), the locale and browser
  extension helpers (they write under `/usr`), and its sudo defaults.
  Temporary passwordless sudo (`omarchy-sudo-passwordless`) wants a
  pacman hook and does not work
- `omarchy-pkg-*` and `omarchy-update` are replaced by a message: the
  system is an image

Not built, so the parts of Omarchy that call them do not work:

- Omarchy's own programs: `omarchy-splashd`, `omarchy-tiny-launcher`,
  `-status` and `-background`, `omarchy-hyprland-titlebars`,
  `omarchy-screensaver`, and the apps of its menu (`omacalc`, `omawrite`,
  `omaview`, `omacut`, `omasnap`, `aether`, `folio`, `plain`, `signed` and
  others). Each has a recipe in `omarchy-pkgs` with a `build()` step,
  which `pkgbuild-run` runs when asked (`BUILD=1`), as it does for
  `owe`; what each needs to compile is the remaining work.
- Omarchy's patched Quickshell (0.3.2 plus seven commits); the COPR's is
  plain 0.3.2
- Proprietary or Arch-only software in its base list: Google Chrome
  (Chromium is installed), Obsidian, LibreOffice Fresh, Docker (podman is
  Hummingbird's), `yay`, the AUR
- Packages the repositories lacked at build time:
  `/usr/share/underlay/missing-packages` (empty in the build of
  2026-12-12)

## Not ported

- **Disk encryption.** The agent's `unlock` writes a mkinitcpio drop-in
  and a systemd-boot entry. The app's setting fails with its own error
  message and changes nothing.
- **Touch ID for sudo.** Needs a line in Fedora's PAM stack
  (`pam_exec` calling `underlay-agent touch`); not added.
- **The app's package repository.** There is no pacman. The agent comes
  with the image.
- **The sub-second boot.** See above.
- **An SELinux domain for the agent.** SELinux is enforcing. The agent
  runs as an unconfined service (`unconfined_service_t`), which it is
  because its programs are in `/usr/libexec/underlay` (`bin_t`);
  `/usr/lib/underlay` is a link to that directory. `files/underlay.cil`
  adds the permissions the policy lacks: three for the agent to hand a
  command's pipes to systemd, and one for systemd to give a command's
  terminal to the account it runs as. The first three are given to
  every unconfined service, not to the agent alone, and the fourth
  covers every terminal with the generic label. A fifth is not the
  agent's: `login` may search the policy store in `/usr/lib/selinux`,
  where libselinux looks for an account's login mapping after
  `/etc/selinux`.

## What has and has not been checked

Checked, by running it (on an Apple silicon Mac, podman 6.2, against the
base image of 2026-12-12 with kernel 7.3.8-200.fc44):

- The image build as a whole, `guest/hummingbird/build.sh -n`: the base
  image has `dnf` and takes `fedora-repos` and the COPR, and Fedora's
  updates repository has the `kernel-devel` for its kernel
- `underlay-agent` builds on the image
- Both modules compile against that kernel, every patch in
  `guest/kernel` applying with no fuzz; `depmod` resolves `virtio-gpu`
  and `underlay_power` to `updates/`, and both are in the initramfs
- `pkgbuild-run` and `stage` complete on Omarchy's recipes: Omarchy
  4.6.1 staged, 149 Arch-only files left out
- Every name in `guest/hummingbird/packages` resolves
- `bootc container lint` passes, with two warnings: content left in
  `/run` and `/tmp`, and content in `/var` without tmpfiles.d entries
- The kernel's configuration: `VIRTIO_BLK` and `EXT4_FS` built in,
  `VIRTIO_MMIO`, `DRM_VIRTIO_GPU`, `SND_VIRTIO` and `VIRTIO_FS` as
  modules, `UDMABUF` built in
- The disk build, `guest/hummingbird/build.sh`: a 10 GiB raw image
- The boot under `underlayd` without the app, on a disk made 24 GB:
  the firmware starts the disk, a login prompt on `hvc0` in about 8
  seconds, SELinux enforcing, no failed unit
- Both modules load: `virtio_gpu` from `updates/` with `host_vblank=Y`,
  `underlay_power` giving `AC` and `BAT0`; `virtio_snd` loads too
- The root grows into the disk (23 GB of 24)
- The agent connects to the host (protocol 9) and `underlay` runs
  commands as root and as an ordinary account, through pipes and with
  a terminal (an interactive login shell, its exit status passed back)
- `underlay-shares` runs; `underlay-firstboot` waits on the first
  console for an account
- The network: an address from gvproxy, and HTTPS out
- Transparent huge pages are `always`
- `hvc0` is the system console, and the login prompt is in its log
- `vulkaninfo --summary` without the app: `Virtio-GPU Venus (Apple M4)`,
  driver `venus`, Mesa 26.2.8, Vulkan 1.4
- `underlay-desktop check omarchy` passes. It does not show that the
  session starts: it passed while `uwsm` could not run for want of a
  Python module
- In the app, windowed: the account made at the prompt on the first
  console is set up with Omarchy there, and its first login starts
  Hyprland through `uwsm` with Omarchy's Quickshell shell, drawn in the
  Mac's window; Hyprland renders with `Virtio-GPU Venus`, and no unit of
  the account's fails
- Omarchy starts applications: its launch commands go through
  `uwsm-app`, which the image supplies, and a terminal and Chromium
  open as units of the session and draw correctly. Its sleep monitor
  stays up, with `dbus-monitor` from `dbus-tools`
- The bar's icons are drawn, in JetBrainsMono Nerd Font, which
  fontconfig lists as built
- Chromium starts with the account's flags from
  `~/.config/chromium-flags.conf`, which is where Omarchy keeps its own
  and which Fedora's launcher does not read: the image's part of
  `/etc/chromium/chromium.conf` reads it. Omarchy's three extensions
  load, and its list of features and the image's Vulkan list reach the
  GPU process as one
- In a window the pointer lands where the Mac's cursor is, with bars
  at the picture's sides
- Omarchy's setup at an account's first login completes and does not
  run again at the second: its welcome notices come once (seen on an
  image without `owe`, where `stage` takes it out of the step that
  enables the account's units; with `owe` the first login's setup
  completes too, the second login not tried)
- `owe` builds and 16 of its 18 tests pass in the build; in a session
  `owed` starts, finds Hyprland and stays up, leaving a still
  background to the shell
- Omarchy's three sudoers rules, as an account in `wheel` with no
  terminal: the two theme helpers and `timedatectl set-timezone` run
  without a password, and sudo still asks for one for anything else
- `underlay-desktop set` from a root login shell (umask 027) leaves a
  session file an ordinary account reads
- A login on the console leaves no SELinux denial in the audit log
- An account made with `useradd` gets a home labelled
  `user_home_dir_t`, and the boot leaves no SELinux denial in the audit
  log
- `build-kmods.sh prepare` against mainline 7.4-rc6: sources laid out,
  every patch of `series-7.4` applied with no fuzz
- The series selection, the kernel-version-to-source mapping, and the
  text substitutions the Containerfile makes
- Shell syntax and shellcheck for every script; the workflow as YAML
- `dist/bundle.sh -i` packs the disk into `Underlay.app` (1.7 GB) and
  the bundle's signature verifies

Not checked:

- The bundled app started: unpacking its disk, and first boot with an
  account from the app's first run, which is the path that sets the
  desktop up by itself
- A video as the background, which is what `owe` draws itself
- The rest of Omarchy in use: its menus and panels, and what the
  programs listed above leave not working
- Full screen, which wants the Accessibility permission for the system
  shortcuts
- Why the account prompt of one first boot ended with an interrupt
  signal, leaving a login prompt and no account
  (`systemctl start underlay-firstboot` brings it back)
- One SELinux denial seen once in the audit log and stopping nothing
  seen: systemd writing to a pipe of a command the agent ran
- That `start-hyprland` passes `--config` through to Hyprland, which the
  plain session relies on (`files/session-hyprland`)
- That the kernel source tarball is served for an abbreviated commit, the
  form an ARK snapshot's version carries
- The workflow, on GitHub's runners
