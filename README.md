<div align="center">

<img src="Resources/AppIcon-1024.png" width="128" alt="Quay icon">

# Quay

**See every port on your Mac — without opening Terminal.**

A native macOS port monitor that lives in a pill tucked against the right edge
of your screen. Push the cursor into the edge and it springs open into a full
dashboard. Move away and it tucks itself back in.

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black)
![Swift 6](https://img.shields.io/badge/Swift-6-orange)
![License MIT](https://img.shields.io/badge/License-MIT-blue)

</div>

## Features

- **Sites filter** — just your local dev servers (Vite, Next, Astro, `serve`, Python http…), labelled with the tool and the project folder they run from. No more guessing which `node` is on 5173.
- **Every socket on the machine** — TCP and UDP, listening and connected, including root and other-user daemons. Read from `netstat -anv`, no root needed.
- **Process inspection** — path, user, uptime, parent, command line, working directory, CPU and memory, and every socket the process holds.
- **Exposure warnings** — listeners bound to all interfaces or a LAN address are flagged, because other machines on your network can reach them.
- **Live toasts** — when a site starts or stops, the pill briefly grows into a toast (`5173 another-test started`).
- **Actions** — open in browser, reveal in Finder, copy, terminate (SIGTERM, ⌥ for SIGKILL), and admin escalation for processes you don't own.

## Install

Build from source — there's no notarised download yet:

```sh
git clone https://github.com/Vasiniks/quay.git
cd quay
./scripts/bundle-app.sh && open Quay.app
```

Requires macOS 14+ and a Swift 6 toolchain (`swift build -c release` under the
hood; the script wraps the binary in an ad-hoc-signed `Quay.app`).

To keep it around, move `Quay.app` to `/Applications` and enable
**Launch at login** in Settings (⌘,). Because the build is ad-hoc signed rather
than notarised, macOS may warn on first launch — right-click the app and choose
**Open** once to allow it.

## Usage

Push the cursor into the right edge of the screen (or press `⌥⌘P` from
anywhere) and the pill springs open. Move the pointer away and it collapses
again; `⌘P` pins it open. Drag the tab to move it along the edge.

### Keys

| Key | Action |
| --- | --- |
| ⌥⌘P | summon / dismiss from anywhere |
| ↑ ↓ | move selection |
| ⏎ | open selected port in browser |
| ⌘F | search |
| ⌘1–3 | All / Sites / Connections |
| ⌘P | pin open |
| ⌘R | refresh now |
| ⌘C | copy port / pid |
| ⌘, | settings |
| ⌘⌫ | terminate (press twice) |
| ⌘W | collapse |
| ⌘Q | quit |
| esc | clear search, then close |

## Settings

Open the Settings page with the gear in the top bar (or ⌘,).

- **Layout** — panel position (centre, at the tab, top or bottom), width,
  length (the tallest it gets), whether it shrinks to fit a short list, and
  where the tab sits on the edge. Layout changes are staged: press *Apply* to
  resize the panel (or *Revert*; *Defaults* stages the defaults).
- **Refresh only while open** (on by default) — nothing is scanned while the
  panel is tucked away. Opening it scans immediately, then every *n* seconds
  (1, 1.5, 3 or 5). Turn it off to keep the pill count and site alerts live in
  the background (scanned every 3s while collapsed).
- Site start/stop alerts, hiding system processes, launch at login.

The UI follows the system Light/Dark appearance; yellow is the only accent.

## CLI

```sh
Quay --dump
```

Prints the scanner's view of the system — listening sockets, owning process,
user, CPU, memory, exposure — and exits. Useful for verifying parsing against
the live kernel table without any UI.

## How it works

The edge mechanics follow the approach from
[icantkeeptrackofmyais](https://github.com/Vasiniks/icantkeeptrackofmyais): a
non-activating panel with first-mouse hosting, and one 60Hz loop that owns the
window frame while SwiftUI fills whatever size it's given. That loop also
handles the edge-push trigger, a symmetric hover pad, a leave grace period,
and a latch so a closing panel can't flap back open. Quay drives width, height
and centre with independent critically-damped springs, so the pill, toast and
dashboard morph into one another and can be interrupted at any point.

Scanning shells out to `netstat -anvW` plus `ps`/`libproc` for process detail —
no root and no system extensions required.

## License

[MIT](LICENSE)
