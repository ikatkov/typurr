# Typurr for macOS

**A tiny cat that lives on your Mac desktop and types along with you.**

Typurr is a native macOS 13+ (Apple silicon + Intel universal) menu-bar app written in Swift, AppKit, SceneKit, Metal, and SwiftUI with **zero third-party dependencies** and **zero networking**.

## Features

- **Types along**: 65% ANSI keyboard mirrors every physical key with layout-aware keycap bubbles (AZERTY, QWERTZ, JIS, etc.) and chest-retreat key smashes with tactile keyboard shake.
- **Mouse & eyes**: Leans naturally from its planted seat to hold its little mouse when you move, click, or scroll; pupils follow your pointer across the screen (round when close, slit when far).
- **Pat & idle life**: Press and hold on the cat's head to make it purr with happy eyes and floating hearts. Leave it idle to daydream about fish, then fall asleep with floating Zs and a nose bubble.
- **15 built-in coats & 4 desk themes** plus **custom Coat & Desk Theme editors** with live 3D Metal preview.
- **Click-through & streaming friendly**: Transparent areas pass clicks through automatically; lock completely with `⌘⌥L`; optional OBS green screen (`#00B140`) and "Hide from screen recordings".
- **Left-handed mode**: Flips the scene while keeping the keyboard and labels readable.

## Install

1. Open `Typurr.dmg` and drag **Typurr** into **Applications**.
2. Launch **Typurr** — the cat appears bottom-right above the Dock and a small cat icon appears in your menu bar (no Dock icon, not in `⌘-Tab`).

> **Signing note**: Public distribution uses a Developer ID certificate + notarization via `macos/scripts/release.sh`. On machines without a Developer ID certificate, `release.sh` produces a locally signed Apple Development (or ad-hoc) universal build suitable for personal use on your Mac.

## Input Monitoring Permission

On first launch, Typurr shows an onboarding card explaining why it needs **Input Monitoring** (`System Settings → Privacy & Security → Input Monitoring`):

- Typurr uses a **listen-only** `CGEventTap` (`CGPreflightListenEventAccess` / `CGRequestListenEventAccess`) — it does **not** require Accessibility permission.
- Without Input Monitoring granted, mouse tracking, eye tracking, head pats, and idle/sleep animations still work.
- Password fields and terminals with Secure Keyboard Entry automatically block the event tap (expected macOS behaviour).

## Global Shortcuts (Rebindable in Settings)

| Action | Default Shortcut |
|---|---|
| Hide / Show Cat | `⌘⌥K` |
| Lock in Place (click-through) | `⌘⌥L` |
| Privacy Mode | `⌘⌥P` |
| Open Settings (from menu) | `⌘,` |
| Quit Typurr (from menu) | `⌘Q` |

## Privacy Statement

1. **No networking**: Typurr contains no `URLSession`, sockets, analytics, telemetry, or update checks.
2. **No keystroke storage or logging**: Active key IDs live strictly in RAM while the key is physically held down and are never written to disk, `UserDefaults`, or logs.
3. **Privacy Mode (`⌘⌥P`)**: Enforced in the input adapter *before* the cat engine — only the hand (`left` / `right` / `thumb`) reaches the cat. No keys glow, no key labels appear, and the menu-bar icon closes its eyes.

## Building & Testing from Source

Requires Xcode 16+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
# Sync art data and asset catalogs from ../art
./macos/scripts/sync-art.sh

# Generate Xcode project and run all unit + renderer snapshot tests
cd macos
xcodegen generate
xcodebuild -scheme Typurr -destination 'platform=macOS' test

# Build universal Release archive + DMG
./scripts/release.sh
```
