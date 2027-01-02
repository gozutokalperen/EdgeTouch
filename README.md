<p align="center">
  <img src="docs/edgetouch-release-banner.png" alt="EdgeTouch v1.0.2" width="100%" />
</p>

<h1 align="center">EdgeTouch</h1>

<p align="center">
  Native macOS menu bar utility that turns the four edges of a MacBook Force Touch trackpad into smooth, continuous sliding controls.
</p>

<p align="center">
  <a href="https://github.com/gozutokalperen/EdgeTouch/releases/download/v1.0.2/EdgeTouch-1.0.2-universal.dmg">
    <img src="https://img.shields.io/badge/Download_for_macOS-EdgeTouch_v1.0.2_(DMG)-000000?style=for-the-badge&logo=apple&logoColor=white" alt="Download for macOS" height="44" />
  </a>
  &nbsp;&nbsp;
  <a href="https://github.com/gozutokalperen/EdgeTouch-CrossPlatform/releases/latest">
    <img src="https://img.shields.io/badge/Download_for_Windows-.EXE_%2F_.MSI-0078D4?style=for-the-badge&logo=windows11&logoColor=white" alt="Download for Windows" height="44" />
  </a>
  &nbsp;&nbsp;
  <a href="https://github.com/gozutokalperen/EdgeTouch-CrossPlatform/releases/latest">
    <img src="https://img.shields.io/badge/Download_for_Linux-.DEB_%2F_.AppImage-FCC624?style=for-the-badge&logo=linux&logoColor=black" alt="Download for Linux" height="44" />
  </a>
</p>

<p align="center">
  <sub>Windows &amp; Linux builds are maintained separately in <a href="https://github.com/gozutokalperen/EdgeTouch-CrossPlatform">EdgeTouch-CrossPlatform</a>.</sub>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Version-1.0.2-0A84FF?style=flat-square" alt="Version 1.0.2" />
  <img src="https://img.shields.io/badge/macOS-13.0%2B-34C759?style=flat-square" alt="macOS 13.0+" />
  <img src="https://img.shields.io/badge/Arch-Apple_Silicon_%26_Intel-BF5AF2?style=flat-square" alt="Universal Binary" />
  <img src="https://img.shields.io/badge/Languages-12_Auto-FFB800?style=flat-square" alt="12 Languages" />
</p>

---

## Quick Install

### Direct DMG Download
1. Click **Download for macOS** above (or visit [GitHub Releases](https://github.com/gozutokalperen/EdgeTouch/releases)) to download `EdgeTouch-1.0.2-universal.dmg`.
2. Open the DMG and drag **EdgeTouch.app** into **Applications**.
3. If macOS Gatekeeper shows an unverified/damaged warning (ad-hoc signed build), run once in Terminal:
   ```bash
   xattr -cr /Applications/EdgeTouch.app
   ```

### One-Line Installer (No Gatekeeper Warning)
```bash
curl -fsSL https://raw.githubusercontent.com/gozutokalperen/EdgeTouch/main/scripts/install.sh | bash
```

Downloads the latest release archive from GitHub Releases, verifies its **SHA-256** checksum, installs `EdgeTouch.app` into `/Applications`, clears quarantine attributes automatically, and launches it.

### Homebrew Cask
```bash
brew install --cask --no-quarantine gozutokalperen/EdgeTouch/edgetouch
```

---

## Edge Mapping

| Edge Zone | Direction | Control | Default Range | Framework |
| --- | --- | --- | --- | --- |
| **Right Edge** | Vertical slide | System Volume | `X >= 0.88` | `CoreAudio` |
| **Left Edge** | Vertical slide | Built-in Display Brightness | `X <= 0.12` | `DisplayServices.framework` (dynamic) |
| **Top Edge** | Horizontal slide | Keyboard Backlight | `Y >= 0.88` | `CoreBrightness.framework` (dynamic) |
| **Bottom Edge** | Horizontal slide | Universal Media Scrub / Seek | `Y <= 0.12` | `MediaRemote` + AppleScript + `CGEvent` fallback |

---

## Features

- **Sleep Mode (Triple-Tap + Liquid Glass HUD):** Triple-tap the trackpad or toggle from the Main Window / Menu Bar (`⌘S`) to pause all edge gestures instantly. Shows a non-activating Liquid Glass notification HUD (`moon.zzz.fill` / `bolt.fill`) and keeps the menu bar icon synced.
- **Built-in GitHub Auto-Updates:** Pre-configured with the official [`appcast.xml`](https://raw.githubusercontent.com/gozutokalperen/EdgeTouch/main/appcast.xml) feed (`SUFeedURL`) and automatic GitHub Releases API fallback — checks on launch and every 6 hours, downloads `.zip`/`.dmg`, verifies SHA-256 & code signature, replaces `EdgeTouch.app`, and relaunches.
- **Launch at Login (Default ON):** Automatically registered via `SMAppService.mainApp` on first launch while respecting manual toggles in Settings.
- **Flicker-Free Keyboard Backlight:** Coalesced serial queue with EMA smoothing, ~28 Hz throttling, and zero-fade writes (`fadeSpeed: 0`).
- **Reliable Trackpad Detection:** Multi-device binding via `MTDeviceCreateList()`, sleep/wake recovery, deterministic gesture state machine, and auto-recovering `CGEventTap`.
- **Calibrated Edge Sensitivity:** Trackpad aspect-ratio normalization (`1.58:1`), 2.5% activation deadzone, palm/multi-finger rejection, and configurable edge width (8%–18%).
- **Native Liquid Glass HUD:** `NSGlassEffectView` on macOS 26+ with `.hudWindow` `NSVisualEffectView` fallback on macOS 13–25, instant optimistic tracking, jitter-free monospaced digits, and `0.6s` auto-fade.
- **Universal Media Scrubbing:** Works across Apple Music, Spotify, Apple TV, VLC, QuickTime Player, IINA, MPV, Safari, Chrome, Arc, Brave, Edge, Vivaldi, Opera, and Firefox.
- **12 Automatic System Languages:** `en`, `tr`, `de`, `fr`, `es`, `it`, `pt-BR`, `ru`, `ja`, `ko`, `zh-Hans`, `ar`.
- **Universal Binary (`arm64` + `x86_64`)** signed with **Hardened Runtime**.

---

## Permissions

### Accessibility (Recommended)
Required for cursor suppression while sliding and arrow-key / media-key scrubbing in browsers, IINA, and other apps:
1. Open **System Settings → Privacy & Security → Accessibility**.
2. Toggle **EdgeTouch** **ON**.

### Automation (Optional)
Approve Automation prompts when scrubbing **Spotify**, **Apple Music**, **TV**, **QuickTime Player**, or **VLC** directly.

---

## Build & Publish a Release

```bash
chmod +x scripts/*.sh
swift test

# Build Hardened-Runtime Universal .app + DMG
./scripts/sign_and_package.sh

# Generate versioned ZIP, appcast.json, and updated appcast.xml
./scripts/publish_release.sh 1.0.2 3 \
  https://github.com/gozutokalperen/EdgeTouch/releases/download/v1.0.2 \
  "Release notes here"
```

Upload `EdgeTouch-<version>-universal.dmg`, `EdgeTouch-<version>-universal.zip`, and `appcast.json` to the matching GitHub Release tag (`v<version>`), and push the updated `appcast.xml` to `main`.

For zero-warning Apple-notarized distribution (with a paid Apple Developer ID certificate):
```bash
./scripts/setup_notarization.sh
./scripts/sign_and_package.sh
```

---

<p align="center">
  <sub>GOZUTOK INSTRUMENTS &amp; SOLUTIONS CO.</sub>
</p>
