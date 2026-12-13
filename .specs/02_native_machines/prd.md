---
spec_id: "02"
spec_name: "native_machines"
title: "Create and open Linux machines of either guest from the app's own windows"
status: "active"
created_at: "2026-12-13T15:05:30Z"
intent_hash: "4ce90bfb94db3bb9875ad605c899d2e6fe543d2eb58272079de28e7ba0e67280"
contract_hash:
  requirements.json: "36eeafed37abe029dbc44912e84e2574e5a60a910eefcb293bda8d887269204b"
  tasks.json: "7bb27ee8f04455d2c7738c212c6e26b46a063d9ea17593999e4087f59d60f80e"
schema_version: 3
source: ".specs/prd/01-native-machines.prd.json"
supersedes: ["01"]
---

# Create and open Linux machines of either guest from the app's own windows

## Intent

Underlay runs two Linux guests, Fedora Hummingbird and Arch Linux ARM, but making a machine of the one you want takes a command line: each app bundle can make machines of one guest only, and the app's New Machine asks for nothing but a name. This makes creating, choosing and opening machines a Mac experience: one app carries both guests, a new machine is set up completely in one sheet, the machines are chosen from a window and the Dock, and each machine looks like the distribution it runs.

## Goals

- One bundle made with `dist/bundle.sh -i <hummingbird disk> -k <Image> -b <builder.img> -p <pkgs>` offers both Fedora Hummingbird and Arch Linux ARM in New Machine, and a machine of each, made from it, boots to its own guest.
- A new machine's guest, name, account, desktop, processors, memory and disk size are all set in one sheet; after Create, the machine's first start asks nothing more and ends at the guest's login with that account.
- With two or more machines, every machine can be opened from the machine chooser window and from the Dock icon's menu, with no Terminal command.
- Every place the app shows a machine (chooser, Machines settings, menu bar item, first-run window, New Machine sheet) shows its guest's name and mark, and the first run's wording names the guest being installed.
- No file under `guest/` changes, and a machine made before this change opens and behaves exactly as before.

## Non-goals

- Downloading a Hummingbird disk instead of carrying it in the bundle: phase 2 of the proposal, a later PRD.
- Updating a guest from the app (`bootc upgrade`, `pacman -Syu`): phase 3, a later PRD.
- Making a disk from a container image reference in the app.
- Importing a disk image file, or dragging one onto the app, as a new machine.
- Running two machines at once, or switching machines without the app opening again: one machine runs at a time, as today.
- Any change to the guests, the agent (`crates/underlay-agent`) or the protocol (`crates/underlay-proto`): the desktop byte the first boot receives keeps its four values.
- Porting disk encryption to Hummingbird; the app only stops offering it there.
- Offering this change to upstream.

## Background

What the app does today, from the code:

- Machines are kept in `~/Library/Application Support/Underlay/machines/<id>/`, a `machine.json` (name, processors, memory, disk size, nested virtualisation, bridge, shared folders, created) and a `disk.img`. One runs at a time; the defaults key `machine` names it. A machine without a disk is new, and its first start is a first run. Opening another machine shuts the running one down and opens the app again on it.
- A machine's first start makes its disk in `Bundled.prepareDisk`: from `Contents/Resources/disk.img.lzfse` when the bundle has it, otherwise from the Arch image builder (`Contents/Resources/builder/`), which installs Arch Linux ARM from its mirrors in a VM of its own and keeps the result as `base.img` for 30 days so the next Arch machine is a clone. A bundle with both always unpacks the image. The machine records nothing about its guest.
- The first-run window has seven pages: Welcome, Account, Desktop (KDE Plasma, Hyprland, GNOME, None), Permissions, Sharing, Keys, then the progress of making the disk. The account and desktop are held in memory and handed to the guest's first boot by the agent; nothing is typed on a console. The None line says "The console, as Arch installs. Add what you like with pacman." whatever the guest. Hummingbird's `setup-desktop` gives Omarchy or plain Hyprland whatever desktop is named.
- Settings → Machines lists the machines with Open, Rename…, Duplicate, Show in Finder and Delete…, and New Machine… asks only for a name, then offers to open it. The menu bar item has Open Another Machine with the other machines and Manage Machines…. There is no Dock menu.
- The app's look is Arch's: the icon is Arch's logo with an Apple in front (`dist/icon/icon.swift`), the menu bar mark is Arch's logo from the bundle, and the accent is Arch's blue.
- The app is a Swift package (`host/Package.swift`, Swift 6.4, macOS 26) with no test target. `Underlay --ui-snapshots DIR` takes a picture of each first-run page and settings tab; `UNDERLAY_UI` names a FIFO through which a script drives the first run; `UNDERLAY_SUPPORT` moves the machines folder for a trial. The repository's checks are `dist/dev-build.sh`, `cargo test`, `cargo clippy --workspace --all-targets -- -D warnings` and `cargo fmt --all --check`.

## Requirements

### The guests a bundle carries, and a machine's guest

When the app starts from a bundle, it knows the guests the bundle carries: Arch Linux ARM when `Contents/Resources/builder/` holds `Image.lzfse`, `builder.img` and `build-image.sh`; and the guest of `Contents/Resources/disk.img.lzfse` when that exists. A bundle may carry both. `dist/bundle.sh` accepts `-i` together with `-k`, `-b` and `-p` and puts both in the bundle.

Every machine made from now on records its guest when it is made. Its first start makes the disk from that guest's source: the packed image for its guest, or the Arch builder (with `base.img` as today). Which files the bundle has no longer decides it.

Failure: a machine without a disk whose guest this bundle does not carry. Its first start makes nothing: the first-run window's progress page says "This Underlay does not carry <guest>. Open <machine> from an Underlay that does, or delete it." with a Quit button and no Try Again; no `disk.img` or `disk.img.partial` is written and the machine stays "Not set up yet".

Failure: a bundle that carries no guest. New Machine… is disabled everywhere it appears, with the note "This Underlay carries no Linux to install"; a machine with a disk still opens.

A machine that has a disk opens whatever guests the bundle carries, as today, the machine's own guest included or not.

### Flow: The New Machine sheet

The end-to-end flow: the person chooses New Machine…, fills the sheet, chooses Create, confirms opening it; the app shuts down the running machine, opens again on the new one, makes its disk, boots it, and the guest's first boot makes the account with the desktop. The last observable effect is the guest's login for that account, and the machine listed with its guest, its name and its disk use.

New Machine… in Settings → Machines, in the machine chooser, in the menu bar item's Open Another Machine submenu and in the Dock menu opens one sheet (over the window it was chosen in; over the chooser for the menu bar and Dock).

The sheet's first part is one card per guest the bundle carries, each with the guest's mark, its name, one line about it, and what its first start needs: Fedora Hummingbird "Unpacks from the app, no network"; Arch Linux ARM "Downloads 1 to 3 GB from Arch's mirrors, depending on the desktop". With one guest carried, its card shows already chosen. The rest of the sheet follows the chosen guest.

The sheet asks: Name (prefilled with the guest's short name, "Fedora" or "Arch", made free as `Machines.name(free:)` does: "Arch 2"); account name, password and the password again, and Log in automatically, with the first run's rules and messages (`FirstAccount.nameProblem`); desktop (for Arch: KDE Plasma, Hyprland, GNOME, None; for Hummingbird see the decision on its desktop); processors, memory and disk size with the Machine settings' ranges and defaults (processors 1 to the Mac's count, memory 2 GB to the Mac's less 2 GB, disk from the minimum to 4096 GB in steps of 16 GB).

Create is enabled only when the account is valid. Create writes the machine (guest, name, resources) and keeps the account for its first boot, then asks "Open <name> now?", with "<running> shuts down first, then Underlay opens again on <name>." when a machine runs. Not now leaves the machine listed as "Not set up yet". Cancel, or closing the sheet, writes nothing.

Opened, a machine made in the sheet shows the first-run window at its progress page only (no Welcome, Account, Desktop, Permissions, Sharing or Keys page), makes the disk, boots, and sends the kept account and desktop to the guest's agent when its control connection opens, as the first run does today. The kept account is removed from the Mac once it has been sent. The agent does not acknowledge it, and the protocol is not changed to make it.

Failure: making the disk fails (the network is down for Arch, the image does not unpack, the Mac's disk is full). The progress page shows the error's text with Try Again and Quit, as today; `disk.img.partial` is removed; the machine stays "Not set up yet" and its kept account stays for the next attempt.

Failure: the account cannot be kept. The sheet stays open and says "The account could not be kept: <the error's text>"; no machine is written.

Deleting a machine that never booted removes its kept account with it.

### The first run of a bundle that carries both guests

When the app starts with no machine that has a disk and the bundle carries both guests, the first-run window has one more page after Welcome: the same guest cards as the New Machine sheet, neither chosen, Continue disabled until one is. With one guest carried there is no such page, as today.

The pages after it follow the chosen guest: the Desktop page offers that guest's desktops, the None line names the guest's package tool (pacman) only for Arch, the progress page says "Installing Arch Linux ARM" or "Unpacking Fedora Hummingbird", and the machine records the guest.

A machine with no disk and no recorded guest (made before this change) gets the guest page on its first start when the bundle carries both guests, and the carried guest otherwise.

### The machine chooser

A window titled "Machines" opens from the menu bar item's Manage Machines…, from the Dock menu's Machines…, and at launch as the decision on the chooser at launch says. Opening it while Linux is in front puts the guest's screens away, as the settings window does.

It shows one tile per machine and a New Machine tile last. A tile shows the guest's mark, the machine's name, the guest's name, "Open now" for the running machine, "Not set up yet" or its disk use ("12 GB on the Mac"), and "Last opened <date>" or "Never opened". Tiles are ordered last opened first, then never-opened ones by creation.

Double-clicking a tile, or Return on the selected one, opens that machine: the running one comes to the front; another one is opened with the same confirmation as today, without it when no machine runs. Arrow keys move the selection. The tile's context menu has Open, Rename…, Duplicate, Show in Finder and Delete…, with the Machines settings' rules (the running machine cannot be duplicated or deleted); ⌘⌫ is Delete….

When the chooser was shown at launch, no machine boots until one is opened, and closing the window quits the app.

Failure: a machine's folder is gone when its tile is acted on. An alert says "<name> is no longer on this Mac." and the tiles are listed again; nothing else changes.

Boundaries: with one machine the window shows one tile and the New Machine tile; with 12 machines every tile is reachable by scrolling and by the arrow keys.

### Machines in the Dock menu

The Dock icon's menu lists every machine by name with its guest's mark, the running one checked and disabled, then New Machine… and Machines….

Choosing a machine that is not running opens it with the same confirmation as the menu bar's Open Another Machine; with no machine running (the chooser shown at launch) it opens without one. A machine whose folder is gone behaves as in the chooser.

### The guest's name and mark

Each guest has a name ("Fedora Hummingbird", "Arch Linux ARM") and a mark. The mark of the machine's guest is shown on chooser tiles, New Machine cards, the first run's guest page, the rows of Settings → Machines, the Dock menu, and the menu bar item while that machine runs. A machine with no recorded guest is shown as "Linux" with the app's generic mark.

Text that names the distribution names the machine's guest: the first run's pages and progress, and the Desktop page's None line.

For a Fedora Hummingbird machine, Settings shows "Disk encryption is not available for Fedora Hummingbird." in place of Encrypt…; nothing can start an encryption that would fail. An Arch machine or a machine with no recorded guest shows encryption as today.

## Design Decisions

1. **What is in this PRD?** Phase 1 of the proposal: the New Machine sheet, both guests in one bundle, the machine's recorded guest, the chooser, the Dock menu and per-guest branding. Downloads and in-app updates are later PRDs. Why: Asked for as "make 1 a spec".
2. **May the guests change?** No. Both guests stay as they are; this is app-only. Why: "Keep things as they are", and the Arch guest stays an equal option.
3. **Where is the account asked, and how does it survive the app opening again?** In the sheet. The password is kept in the login Keychain, under the machine's id, only until the guest's agent has received it, then removed; deleting the machine removes it too. It is never written to `machine.json` or any file. Why: Setup stays in one sheet, and the password is stored only in the Keychain and only until the guest has it.
4. **When does the chooser show at launch?** When two or more machines exist, unless "Open the last machine at launch" (a new setting in Settings → Machines, off by default) is on. Holding Option while the app starts always shows it. With one machine, the app opens it as today. Why: A Mac-like choice at launch with several machines, without an extra step for whoever has one.
5. **Is the extra merge cost with upstream accepted?** Yes. The new windows and the guest catalogue go in new files; upstream's files (`Onboarding.swift`, `Settings.swift`, `Bundled.swift`, `Interface.swift`, `Machines.swift`, `main.swift`, `dist/bundle.sh`) change only where a hook is needed. Why: Accepted for phase 1; hooks in upstream's files kept small so merges stay small.
6. **Which marks, and what happens to the app icon?** Arch Linux ARM keeps Arch's logo, as upstream has it. Fedora Hummingbird uses the app's own two-sheet mark until a Hummingbird or Fedora mark is supplied, since Fedora's logo is a trademark with its own usage rules. The app icon stays one icon, not changed at run time: Arch's for a bundle that carries only Arch, the two-sheet mark with the Apple for any bundle that carries Hummingbird. Why: Fedora's logo has trademark rules; the app's own mark is safe until a mark is supplied.
7. **What desktop choice does Hummingbird offer?** None: the sheet shows "Omarchy, on Hyprland" as text, and says plain Hyprland is chosen with `underlay-desktop` later. The first boot is sent Hyprland. Offering Omarchy and plain Hyprland as a choice would need a new desktop value in the protocol and the agent, which is out of scope. Why: A real choice needs a protocol and agent change, which this PRD leaves out.
8. **How does the app know the packed image's guest?** `dist/bundle.sh` takes it as `-g hummingbird|arch` beside `-i`, default `hummingbird`, and writes it into the bundle. A bundle with a packed Arch disk and the Arch builder offers Arch once and unpacks the disk, which needs no network. Why: A packed image may be either guest (upstream packs Arch disks too), and only the bundling step knows which.
9. **What happens to machines made before this change?** They are shown as "Linux" with the generic mark and behave as today. Nothing guesses their guest from the disk. One without a disk gets the guest page on its first start (req-fr-legacy). Why: Guessing a guest from a disk can be wrong; showing it as Linux keeps today's behaviour.
10. **How are the behaviours checked, with no test target?** A Swift Testing target is added to `host/Package.swift` for the behaviour that has no window (which guests a bundle carries, which source a machine's first start uses, the failures, the kept account's lifetime, the chooser's order), run by `swift test --package-path host`. The windows are checked with `--ui-snapshots`, extended to the chooser, the sheet and the first run's guest page, and the flow with `UNDERLAY_UI` and `UNDERLAY_SUPPORT` against a bundle with both guests. Why: The app has no tests; logic without a window is tested directly, the windows by the app's own snapshot and remote-control paths.
11. **What does Last opened mean?** The time the app last started the machine's VM, recorded in the machine's record. Absent for machines made before this change: "Never opened" until they are next opened. Why: A fact the app knows when it starts a machine; nothing is guessed for older machines.
12. **Does the sheet ask what to share?** No. A new machine starts with no shared folders; they are added in Settings → Sharing, as for a duplicated machine. The sheet stays one screen. Why: Keeps the sheet to one screen; sharing is a setting that can change at any time.
13. **What do Manage Machines… and Settings → Machines become?** Manage Machines… opens the chooser. Settings → Machines stays as it is, with the guest's mark on each row. Why: The chooser is the place for machines; the settings tab stays for those who use it.
14. **Profile** Full, in one package. Why: Six areas, one package's maximum, and the New Machine flow crosses the sheet, the machine store, the disk's making, the VM and the guest's first boot.

15. **How do the gates run the app's tests?** A script, `dist/test.sh`, new in task 1, runs `cargo test --workspace`, `cargo fmt --all --check` and `swift test --package-path host`, the last with the toolchain's Swift Testing plugin directory passed (`-Xswiftc -plugin-path`). Why: with the Command Line Tools alone, a rebuild of a Swift Testing target loses its macro plugin unless the path is given; three runs with it passed, and the gate runs one command with no shell. Until task 1 adds the test target, `swift test` exits 1 with "no tests found".
16. **Is making the disk's failure specified again?** No. The progress page's error, Try Again and Quit, and the removal of `disk.img.partial`, are today's behaviour and do not change; this package specifies only that the kept account survives the failure. Why: the PRD names it "as today".
17. **How are the flows driven without a hand?** The app's remote control (`UNDERLAY_UI`) gains two acts, `machine new GUEST NAME ACCOUNT PASSWORD [DESKTOP]` and `machine open NAME`, which do what the sheet's Create and the chooser's Open do. Why: the smoke checks run the flows unmocked, and the sheet and the chooser cannot be clicked from a script.
18. **How does `speca` run the tests that record a task's evidence?** Through `dist/test.sh evidence {tests}`, the package's `evidence_tests`. Each identifier is a Swift Testing test as `swift test --filter` names it (`UnderlayTests.<Suite>/<test>()`), or the path of an executable smoke script under `host/Tests/Smoke/`. For each, in the order given, it prints one JSON line, `{"test": <identifier>, "status": "pass"|"fail"|"error"|"missing"|"skipped"}`: `missing` for a test or script that does not exist, `error` when the target does not build, and `skipped` for a smoke script that exits 77 because what it needs (the Arch builder's files, the network) is not there. Why: package 01 required evidence but named no command to gather it, and this repository is not a Go module, so `speca` could neither record a failing run nor close a task; this package is 01 with that command added, and supersedes it.

## Dependencies

This package supersedes `01_native_machines`, which has the same intent, requirements and tasks but no command to gather evidence (decision 18); no task of 01 was started. The work relies on the guests as they are built today, and changes neither.

- The Fedora Hummingbird disk from `guest/hummingbird/build.sh`, carried as the packed image.
- The Arch image builder from `guest/build.sh` (`Image`, `builder.img`, `pkgs/`), carried as `Contents/Resources/builder/`.

## Verified External API

Apple's frameworks only, read in the Command Line Tools' macOS SDK (`/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk`). No new package.

### NSApplicationDelegate applicationDockMenu

`- (nullable NSMenu *)applicationDockMenu:(NSApplication *)sender NS_SWIFT_UI_ACTOR;`, `AppKit.framework/Headers/NSApplication.h` line 429.

Status: **verified**

### NSApplication applicationIconImage

`@property (null_resettable, strong) NSImage *applicationIconImage;`, `NSApplication.h` line 298.

Status: **verified**

### SecItemAdd, SecItemCopyMatching, SecItemDelete

`OSStatus SecItemAdd(CFDictionaryRef attributes, CFTypeRef * __nullable result)`, `OSStatus SecItemCopyMatching(CFDictionaryRef query, CFTypeRef * __nullable result)`, `OSStatus SecItemDelete(CFDictionaryRef query)`, `Security.framework/Headers/SecItem.h` lines 1227, 1178, 1277. Needed only if dec-account stands.

Status: **verified**

### Swift Testing with the Command Line Tools

`Testing.framework` is present in the Command Line Tools (Swift 6.4.2). That `swift test --package-path host` runs a Swift Testing target with the Command Line Tools alone, without Xcode, was not run.

Status: **unverified**

## Glossary

- **guest**: The Linux distribution a machine runs: Fedora Hummingbird or Arch Linux ARM.
- **machine**: One Linux installation the app keeps: a folder with `machine.json` and `disk.img` under `Application Support/Underlay/machines/`.
- **packed image**: A finished disk carried in the bundle as `Contents/Resources/disk.img.lzfse`, unpacked at a machine's first start.
- **image builder**: The kernel, initramfs and script in `Contents/Resources/builder/` that install Arch Linux ARM onto a new disk from the network, in a VM of its own.
- **first run**: A machine's first start, when it has no disk: the disk is made and the account handed to the guest's first boot.
- **machine chooser**: New: the Machines window that shows every machine as a tile.
- **kept account**: New: the account given in the New Machine sheet, held until the new machine's first boot has received it.
