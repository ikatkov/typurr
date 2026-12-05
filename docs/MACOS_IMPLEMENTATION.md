# Typurr: macOS architecture reference

Technical reference for the native macOS app in [`macos/`](../macos/).

## 1. Stack

| Concern | Implementation | Notes |
|---|---|---|
| Language & toolchain | Swift 5.10+, Xcode 16+, XcodeGen (`macos/project.yml`) | Zero third-party dependencies |
| Target | macOS 13.0+, universal (`arm64` + `x86_64`), Hardened Runtime | `LSUIElement = true` (menu-bar app, no Dock icon) |
| Window & UI | AppKit (`NSPanel`, `NSStatusItem`, `NSView`) + SwiftUI (Settings, Onboarding, Coat/Theme editors) | Low-level panel control without focus stealing |
| 3D character rendering | SceneKit (`SCNView` on Metal, 4× MSAA) + `CatScene3D` + `CatTextureGenerator` + `HandDrawnPostProcess.metal` (`SCNTechnique`) | Unlit 5-bone skeletal rig with GPU hand-drawn edge wobble and matte paper grain |
| 2D overlays | CoreGraphics in `CatOverlayView` layered over `SCNView` | Crisp un-mirrored Retina keycap bubbles, hearts, Zs, thought bubble, and projected nose bubble |
| Frame clock | `CADisplayLink` (`NSView.displayLink` on macOS 14+, timer fallback on macOS 13) | Adaptive 15 / 30 / 60–120 fps (ProMotion); pauses when hidden, occluded, or sleeping |
| Keyboard input | Listen-only `CGEventTap` (`.cgSessionEventTap`) | Uses **Input Monitoring** only (never Accessibility) |
| Mouse input | `NSEvent.addGlobalMonitorForEvents` + `NSEvent.mouseLocation` | Requires zero permissions |
| Global hotkeys | Carbon `RegisterEventHotKey` | Active even when click-through locked; rebindable in Settings |
| Layout labels | `TISCopyCurrentKeyboardLayoutInputSource` + `UCKeyTranslate` | Cached per input source; supports AZERTY, QWERTZ, JIS, etc. |
| Persistence & login | `UserDefaults` (`Settings`, `@Observable`) + `SMAppService.mainApp` | Custom coats/themes stored as JSON data |
| Tests | XCTest (`macos/TypurrTests/`) — 34 tests | Engine, keymap, input, settings, and live Metal 3D snapshot tests |

## 2. Source layout

```text
macos/
  project.yml                         XcodeGen spec
  Typurr/
    App/
      TypurrApp.swift                 @main entry point; AppDelegate adaptor
      AppDelegate.swift               Wires window, monitors, hotkeys, menu bar, and onboarding
      Settings.swift                  @Observable settings model backed by UserDefaults
    Engine/                           Pure simulation + 3D rendering engine
      BundleResource.swift            JSON data loader from app bundle
      Geometry.swift                  Scene anchors and keyboard/desk metrics (geometry.json)
      Keymap.swift                    mac virtual keycode → KeyInfo + hand lookup (keyboard.json)
      Coats.swift                     Built-in/custom coats, themes, color utilities
      Pose.swift                      Immutable-friendly Pose struct + Spring physics
      CatBrain.swift                  State machine, typing choreography, petting, particles
      CatScene3D.swift                5-bone SceneKit rig, telephoto camera, Metal SCNTechnique
      CatTextureGenerator.swift       Procedural 512×512 UV fur texture generator
      HandDrawnPostProcess.metal      GPU edge wobble, silhouette ink kiss, matte paper grain
      Painter.swift                   CoreGraphics drawing wrapper for overlays
      CatRenderer.swift               2D Retina overlay renderer (key bubbles, hearts, Zs, bubbles)
    Window/
      CatPanel.swift                  Borderless non-activating NSPanel
      CatWindowController.swift       Placement persistence, dynamic click-through, display clamping
      CatView.swift                   SCNView + CatOverlayView host; drag/pat/context-menu handling
      FrameClock.swift                CADisplayLink adaptive refresh + sleep/occlusion pause
    Input/
      KeyboardMonitor.swift           Listen-only CGEventTap + L/R modifier bitmask decoding
      MouseMonitor.swift              Global NSEvent move/click/scroll monitors
      HotKeys.swift                   Carbon RegisterEventHotKey manager
      LayoutLabels.swift              UCKeyTranslate cached glyph resolver
      InputPermission.swift           CGPreflightListenEventAccess / request / System Settings link
    UI/
      MenuBarController.swift         NSStatusItem + shared NSMenu (menu bar + right-click)
      SettingsView.swift              General, Appearance, Privacy, and Shortcuts tabs
      CoatEditorView.swift            Custom coat & desk theme editors with live 3D preview
      OnboardingView.swift            First-launch Input Monitoring explanation & live polling
      ShortcutRecorderView.swift      Interactive global shortcut recorder
      LaunchAtLogin.swift             SMAppService.mainApp wrapper
    Resources/
      Assets.xcassets                 AppIcon.appiconset, MenuBarIcon, MenuBarIconPrivacy
      Data/*.json                     Synced from art/data/ (keyboard, coats, themes, timing, geometry)
      Info.plist
      Typurr.entitlements
  TypurrTests/
    CatBrainTests.swift               Deterministic behavioral tests matching tools/test-demo.mjs
    KeymapTests.swift                 Keymap integrity and hand-assignment checks
    InputTests.swift                  Modifier bitmask and privacy-routing checks
    WindowAndSettingsTests.swift      Settings persistence and panel geometry checks
    RendererSnapshotTests.swift       Offscreen Metal SCNRenderer snapshots across poses, coats, themes
    TypurrSmokeTests.swift            Bundle resource loading sanity checks
  scripts/
    sync-art.sh                       Copies art/data/*.json and asset catalogs into Resources/
    release.sh                        Universal Release archive → sign → notarize → staple → DMG
```

## 3. Windowing, hit-testing & frame clock

- **Non-activating panel (`CatPanel`)**: Borderless transparent `NSPanel` (`styleMask: [.borderless, .nonactivatingPanel]`), `level = .statusBar`, `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]`, `canBecomeKey = false`, `canBecomeMain = false`.
- **Display persistence**: Window origin is stored per sorted display-arrangement fingerprint and clamped on `didChangeScreenParametersNotification` so the cat remains visible when monitors connect or disconnect.
- **Dynamic click-through**: When unlocked, each tick maps `NSEvent.mouseLocation` into `480 × 420` scene units and updates `panel.ignoresMouseEvents = !hitTestScene(...)` (paused during active drags or pats). Lock mode (`⌘⌥L`) sets `ignoresMouseEvents = true` unconditionally.
- **Drag vs. pat (`CatView`)**: `CatView.hitTest(_:)` returns `self` so `SCNView` never steals mouse events. Pressing on the head (`hitTestHead`) enters a `0.12 s` pending window: moving `> 6 pt` within that window hands off to `window.performDrag(with:)`, while holding starts petting mode. Right-click or Ctrl-click opens the shared menu.
- **Adaptive refresh (`FrameClock`)**: Runs at up to `120 fps` on ProMotion displays (`60 fps` on standard panels) while `brain.isBusy` is true, `30 fps` while awake and idle, and `15 fps` while daydreaming or asleep. Stops completely when hidden, occluded, or when the Mac or display sleeps.

## 4. Input & privacy boundary

- **Listen-only `CGEventTap` (`KeyboardMonitor`)**: Listens for `.keyDown`, `.keyUp`, and `.flagsChanged` on `.cgSessionEventTap` with `.listenOnly`. Ignores autorepeat events, re-enables automatically on tap timeout, synthesizes a `120 ms` tap for Caps Lock (`0x39`), and decodes device-dependent `NX_DEVICE*KEYMASK` bits to distinguish left vs. right modifiers.
- **Privacy by construction**: When Privacy Mode is enabled, `AppDelegate` maps the keycode to a hand (`L` / `R` / `thumb`) and calls `brain.handDown` / `brain.handUp`. Key identities and labels never enter `CatBrain`, no keys glow, no labels render, and the menu-bar icon switches to `MenuBarIconPrivacy`.
- **Layout-aware labels (`LayoutLabels`)**: Uses `TISCopyCurrentKeyboardLayoutInputSource` + `UCKeyTranslate` for single-character printable keys, cached per input source and invalidated on `kTISNotifySelectedKeyboardInputSourceChanged`.
- **Permission flow (`InputPermission` + `OnboardingView`)**: Checks `CGPreflightListenEventAccess()`, requests via `CGRequestListenEventAccess()`, offers a direct link to System Settings (`Privacy_ListenEvent`), and polls while onboarding is open to start `KeyboardMonitor` immediately once granted.

## 5. Rendering pipeline

1. **Rig update (`CatScene3D.apply`)**: Maps `Pose` springs, paw targets, torso lean, head rotation, ear twitches, tail wave, keyboard shake, and mouse clicks onto the 5-bone SceneKit skeleton, procedural tapered forelegs (`MAX_LEG_LEN = 1.08`), surface-conformed facial shaders, and depressible keycaps.
2. **Metal pass (`SCNView` + `HandDrawnPostProcess.metal`)**: Renders the unlit 3D scene at 4× MSAA into a color target, then executes `handDrawnPostFragment` via `SCNTechnique` for static edge wobble, silhouette ink kiss, and multiplicative matte paper grain. The same `SCNTechnique` is attached to offscreen `SCNRenderer` snapshots used by `RendererSnapshotTests` and the Coat Editor preview.
3. **Retina 2D overlay (`CatOverlayView` + `CatRenderer`)**: Draws keycap bubbles, hearts, `Z`s, fish thought bubble, and the 3D-projected nose bubble on top of the `SCNView` whenever overlays are active.

## 6. Building, testing & releasing

```bash
# Sync shared JSON data and asset catalogs from ../art
./macos/scripts/sync-art.sh

# Generate Xcode project and run all 34 tests
cd macos
xcodegen generate
xcodebuild -scheme Typurr -destination 'platform=macOS' test

# Build universal Release archive + DMG
./scripts/release.sh
```
