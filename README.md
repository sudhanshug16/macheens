<p align="center">
  <img src="assets/icon.svg" width="84" height="84" alt="macheens logo">
</p>

<h1 align="center">macheens</h1>

<p align="center">
  A lightweight native macOS menu bar app for monitoring your Mac &amp; Linux machines over SSH.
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

---

## Install

Download the latest signed &amp; notarized universal `.dmg` (Apple Silicon + Intel) from [**GitHub Releases**](https://github.com/sudhanshug16/macheens/releases/latest), open it, and drag **macheens.app** into `/Applications`.

Once installed, **macheens** checks for new GitHub Releases automatically and supports one-click **Update &amp; Relaunch** right from the menu bar popover (with SHA-256 and `codesign` verification).

## Features

- **Menu bar status at a glance** — choose between online host count (`4/5`), peak CPU `%` when hot, or compact icon-only mode.
- **Real-time SSH telemetry** — single-roundtrip polling over multiplexed OpenSSH (`ControlMaster`):
  - **CPU %** with a 10-bar sparkline history and load average (true `/proc/stat` delta on Linux, decaying `ps` load on macOS)
  - **RAM %** and used / total GB
  - **Battery %** &amp; charging status (gracefully shows `AC` on desktops, Mac Studios, and Linux servers)
  - **Lightweight Activity Monitor** — top processes sortable by `CPU` or `RAM`, with PID, CPU %, memory usage, and a `#1 top process` preview right in the fleet list
- **Zero-friction SSH** — reuses your existing `~/.ssh/config`, `ssh-agent`, keys, and `ProxyJump` rules, and auto-discovers hosts from `~/.ssh/config` for one-click setup.
- **Smart polling** — polls faster when inspecting a machine (`3s`), runs at your chosen cadence in the overview (`5s`), and slows down quietly in the background when the popover is closed.
- **Built-in self-updater** — checks GitHub Releases automatically, verifies SHA-256 + Developer ID signature, and updates &amp; relaunches in place.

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
