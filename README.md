# EdgeTouch

Native macOS menu bar utility for Apple Silicon and Intel MacBooks that turns the four edges of the built-in Force Touch trackpad into smooth, continuous sliding controls.

*GOZUTOK INSTRUMENTS & SOLUTIONS CO.*

## Quick Install (Recommended — No Gatekeeper Warning)

```bash
curl -fsSL https://raw.githubusercontent.com/gozutokalperen/EdgeTouch/main/scripts/install.sh | bash
```

This downloads the latest release from GitHub Releases, verifies its **SHA-256** checksum, installs `EdgeTouch.app` into `/Applications`, clears quarantine attributes automatically, and launches it.

### Homebrew Cask
```bash
brew install --cask --no-quarantine gozutokalperen/EdgeTouch/edgetouch
```

### Manual DMG Install
Download `EdgeTouch-1.0.0-universal.dmg` from [GitHub Releases](https://github.com/gozutokalperen/EdgeTouch/releases/latest), drag `EdgeTouch.app` into `/Applications`, and if macOS shows a Gatekeeper warning run:
```bash
xattr -cr /Applications/EdgeTouch.app
```

---

## Edge Mapping

| Edge Zone | Direction | Control | Default Range | Framework |
| --- | --- | --- | --- | --- |
| **Right Edge** | Vertical slide | System Volume | `X >= 0.88` | `CoreAudio` |
| **Left Edge** | Vertical slide | Built-in Display Brightness | `X <= 0.12` | `DisplayServices.framework` (dynamic) |
| **Top Edge** | Horizontal slide | Keyboard Backlight | `Y >= 0.88` | `CoreBrightness.framework` (dynamic) |
| **Bottom Edge** | Horizontal slide | Universal Media Scrub / Seek | `Y <= 0.12` | `MediaRemote` + AppleScript + `CGEvent` fallback |

## Features

- **12 automatic system languages:** `en`, `tr`, `de`, `fr`, `es`, `it`, `pt-BR`, `ru`, `ja`, `ko`, `zh-Hans`, `ar`.
- **Native Liquid Glass HUD:** `NSGlassEffectView` on macOS 26+ with `.hudWindow` `NSVisualEffectView` fallback on macOS 13–25, instant optimistic tracking, jitter-free monospaced percentage readouts, and `0.6s` auto-fade.
- **Universal Media Scrubbing:** Works across Apple Music, Spotify, Apple TV, VLC, QuickTime Player, IINA, MPV, Safari, Chrome, Arc, Brave, Edge, Vivaldi, Opera, and Firefox with visible permission prompts.
- **Automatic Remote Updates:** Checks `https://github.com/gozutokalperen/EdgeTouch/releases/latest/download/appcast.json` on launch and every 6 hours, verifies SHA-256 + code signature, replaces `EdgeTouch.app`, and relaunches.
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

# Publish a new versioned update ZIP + appcast.json for auto-updates
./scripts/publish_release.sh 1.0.1 2 \
  https://github.com/gozutokalperen/EdgeTouch/releases/download/v1.0.1 \
  "Release notes here"
```

Upload `EdgeTouch-<version>-universal.dmg`, `EdgeTouch-<version>-universal.zip`, and `appcast.json` to the matching GitHub Release tag (`v<version>`).

For zero-warning Apple-notarized distribution (with a paid Apple Developer ID certificate):
```bash
./scripts/setup_notarization.sh
./scripts/sign_and_package.sh
```
