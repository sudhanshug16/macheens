<img src="assets/icon.svg" width="64" height="64" alt="">

# macheens

A lightweight native macOS SwiftUI menu bar app for monitoring your macOS and Linux machines over SSH.

## Features

- **Menu bar status at a glance**: Online count (`4/5`), peak CPU `%` when hot, or compact icon-only mode.
- **Live SSH telemetry** (single round-trip per poll over multiplexed OpenSSH `ControlMaster`):
  - **CPU %** + recent history sparkline + load average
  - **RAM %** + used / total GB
  - **Battery %** & charging state (gracefully shows `AC` for desktops and servers)
  - **Lightweight Activity Monitor**: Top processes sortable by `CPU` or `RAM`, with PID, CPU %, and memory usage
- **Zero-friction SSH**: Reuses your existing `~/.ssh/config`, `ssh-agent`, keys, and `ProxyJump` rules, plus auto-discovers hosts from `~/.ssh/config`.
- **Smart polling**: Polls faster when the popover or machine detail is open, and slows down quietly in the background when closed.

## Run Locally

```bash
swift run macheens
```

## Build `.app`, `.zip`, and `.dmg`

```bash
./Scripts/bundle-app.sh --version 0.1.0
```

Outputs `dist/macheens.app`, `dist/macheens-v0.1.0-macos.zip`, `dist/macheens-v0.1.0-macos.dmg`, and `dist/SHA256SUMS.txt`. Pass `--universal` to build a universal `arm64 + x86_64` binary.

## Automated Releases

Every push to `main` triggers [`.github/workflows/release.yml`](.github/workflows/release.yml), which runs `swift test`, builds a universal (`arm64` + `x86_64`) macOS release (`v<VERSION>.<run_number>`), signs both `.app` and `.dmg` with Developer ID + Hardened Runtime, notarizes and staples them with Apple Notary Service, and publishes a GitHub Release with `.dmg`, `.zip`, and `SHA256SUMS.txt` attached.
