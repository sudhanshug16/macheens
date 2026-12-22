<p align="center">
  <img src="assets/icon.svg" width="84" height="84" alt="macheens logo">
</p>

<h1 align="center">macheens</h1>

<p align="center">
  A lightweight native macOS menu bar app for monitoring and managing your Mac &amp; Linux machines over SSH.
</p>

<p align="center">
  <a href="https://github.com/sudhanshug16/macheens/releases/latest">
    <img src="https://img.shields.io/github/v/release/sudhanshug16/macheens?style=flat-square&color=D94612&label=release" alt="Latest Release">
  </a>
  <img src="https://img.shields.io/badge/macOS-14%2B%20(Universal)-121518?style=flat-square" alt="macOS 14+ Universal">
  <img src="https://img.shields.io/badge/SwiftUI-native-5C6570?style=flat-square" alt="Native SwiftUI">
  <a href="LICENSE">
    <img src="https://img.shields.io/github/license/sudhanshug16/macheens?style=flat-square&color=1E7F54" alt="MIT License">
  </a>
</p>

<p align="center">
  <img src="assets/screenshots/menubar-menu.png" width="38%" alt="macheens menu bar dropdown">
  &nbsp;&nbsp;
  <img src="assets/screenshots/machine-monitor.png" width="58%" alt="macheens pop-out Activity Monitor window">
</p>

---

## Install

Download the latest signed &amp; notarized universal `.dmg` (Apple Silicon + Intel) from [**GitHub Releases**](https://github.com/sudhanshug16/macheens/releases/latest), open it, and drag **macheens.app** into `/Applications`.

Once installed, **macheens** checks GitHub Releases automatically and supports one-click **Update &amp; Relaunch** right from the menu bar (with SHA-256 and `codesign` verification).

## Features

- **Native macOS menu bar UI** — real `NSStatusItem` + `NSMenu` with an embedded live SwiftUI telemetry card, machine switcher pills, and automatic Light / Dark Mode &amp; Liquid Glass support.
- **Real-time SSH telemetry** — single-roundtrip polling over multiplexed OpenSSH (`ControlMaster`):
  - **CPU %** with a 20-bar sparkline history and load average (true `/proc/stat` delta on Linux, decaying `ps` load on macOS)
  - **RAM %** and used / total GB
  - **Temperature** — hottest CPU sensor in °C, with no sudo or remote install (Linux `hwmon` / thermal zones, Apple Silicon die sensors; Intel Macs and most VMs show `—`)
  - **Battery %** &amp; charging state (gracefully shows `AC` on desktops, Mac Studios, and Linux servers)
- **Pop-out Activity Monitor window** — native sortable macOS `Table` with:
  - **Grouped** (`node ×4`, `swift-frontend ×3`) or **All PIDs** view toggle
  - Live **process / PID filter**
  - **Stop (`SIGTERM`) &amp; Force Quit (`SIGKILL`)** remote processes (individually or by group) with confirmation
  - One-click **Open SSH in Terminal**
- **Batch `~/.ssh/config` importer** — recursively parses `~/.ssh/config` and `Include` directives (OrbStack, Colima, `config.d/*`, etc.), reusing your existing `ssh-agent`, keys, and `ProxyJump` config.
- **Built-in verified self-updater** — checks GitHub Releases automatically, validates SHA-256 + Developer ID signature, and swaps &amp; relaunches in place.

## Build From Source

Requires macOS 14+ and Swift 5.10+.

```bash
# Run tests
swift test

# Run directly in the menu bar
swift run macheens

# Build local macheens.app, .zip, and .dmg
./Scripts/bundle-app.sh --version 0.1.0
```

Pass `--universal` to build an `arm64 + x86_64` universal binary.

## Automated Releases

Every push to `main` triggers [`.github/workflows/release.yml`](.github/workflows/release.yml):
1. Runs `swift test`
2. Builds a universal macOS `.app` (`v<VERSION>.<run_number>`)
3. Signs both `.app` and `.dmg` with Apple Developer ID + Hardened Runtime
4. Notarizes and staples both with Apple Notary Service
5. Publishes a GitHub Release with `.dmg`, `.zip`, and `SHA256SUMS.txt`

## License

[MIT](LICENSE)
