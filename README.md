<img src="Resources/AppIcon-1024.png" width="128" alt="Quay icon">

# Quay

A native macOS port monitor that lives in a pill tucked against the right edge of your screen. Push the cursor into the edge and it springs open into a full dashboard. Move away and it tucks itself back in.

- **Sites filter**: just your local dev servers (vite, next, astro, serve, python http…), labelled with the tool and the project folder they run from.
- **Every socket on the machine**: TCP and UDP, listening and connected, including root and other-user daemons (read from `netstat -anv`, no root needed).
- **Process inspection**: path, user, uptime, parent, command line, working directory, CPU and memory, and every socket the process holds.
- **Exposure warnings**: listeners bound to all interfaces or a LAN address are flagged, because other machines on your network can reach them.
- **Live toasts**: when a site starts or stops, the pill briefly grows into a toast (`5173 another-test started`).
- **Actions**: open in browser, reveal in Finder, copy, terminate (SIGTERM, ⌥ for SIGKILL), and admin escalation for processes you don't own.

## Settings

Open the Settings page with the gear in the top bar (or ⌘,).

- **Layout**: panel position (centre, at the tab, top or bottom), width, length (the tallest it gets), whether it shrinks to fit a short list, and where the tab sits on the edge (you can also drag the tab). Layout changes are staged: press *Apply* to resize the panel (or *Revert*; *Defaults* stages the defaults).
- **Refresh only while open** (on by default): nothing is scanned while the panel is tucked away. Opening it scans immediately, then every *n* seconds (1, 1.5, 3 or 5). Turn it off to keep the pill count and site alerts live in the background (scanned every 3s while collapsed).
- Site start/stop alerts, hiding system processes, launch at login.

The UI follows the system Light/Dark appearance; yellow is the only accent.

## Build

```sh
./scripts/bundle-app.sh && open Quay.app
```

Requires macOS 14+ and Swift 6 toolchain. `Quay --dump` prints the scanner's view of the system without UI.

## Keys

| Key | Action |
| --- | --- |
| ⌥⌘P | summon / dismiss from anywhere |
| ↑ ↓ | move selection |
| ⏎ | open selected port in browser |
| ⌘F | search |
| ⌘1–3 | All / Sites / Connections |
| ⌘P | pin open |
| ⌘, | settings |
| ⌘⌫ | terminate (press twice) |
| esc | clear search, then close |

## Interaction model

The edge mechanics follow the approach from [icantkeeptrackofmyais](https://github.com/Vasiniks/icantkeeptrackofmyais): a non-activating panel with first-mouse hosting, and one 60Hz loop that owns the window frame while SwiftUI fills whatever size it's given. That loop also handles the edge-push trigger, a symmetric hover pad, a leave grace period, and a latch so a closing panel can't flap back open. Quay drives width, height and centre with independent critically-damped springs, so the pill, toast and dashboard morph into one another and can be interrupted at any point.
