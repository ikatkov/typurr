# Typurr 🐾

**A tiny cat that lives on your Mac desktop and types along with you.**

Press a key and it smashes the same key on its own keyboard, rocking the board as it goes. Move your pointer and its eyes track you across the screen; click or scroll and it leans over to grab its little mouse. Pat its head and it squints happily with floating hearts. Leave it alone and it daydreams about fish, then curls up for a nap until you wake it.

**[Try the live browser demo →](https://ikatkov.github.io/typurr/demo/)** *(no Mac required — type, move the mouse, and pat the cat right in your browser)*

![Typurr live demo](art/demo.gif)

---

## What it does

Desktop typing pets are fun until they hog CPU, block your clicks, replay the same two-frame loop, or ask for intrusive permissions. Typurr is a lightweight native Mac companion that sits transparently over your windows and reacts accurately to every key, click, and mouse movement — without stealing focus or sending a single byte off your Mac.

- **Mirrors every keystroke**: Every physical key maps to the matching key on the cat's 65% keyboard, with layout-aware keycap bubbles (QWERTY, AZERTY, QWERTZ, JIS). While you type, the cat looks down at the keyboard, holds its paws ready against its chest between bursts, and strikes straight down on every key before settling back onto the desk once you pause.
- **Follows your mouse naturally**: Move your pointer and its eyes track you across the screen, pupils widening as you get close. Click or scroll and it keeps its seat planted while leaning sideways to work its little mouse.
- **Stays out of your way**: Transparent areas pass clicks straight through to whatever app is underneath. Drag the cat anywhere, lock it completely click-through (`⌘⌥L`), hide it (`⌘⌥K`), or switch on Privacy Mode (`⌘⌥P`) so only paw motion appears and no key labels or glowing keys are ever shown.
- **Native and private**: Zero networking, zero telemetry, and zero third-party dependencies. Keystrokes exist only in memory while physically held down and are never logged or written to disk.

---

## Features & customization

| Capability | Details |
|---|---|
| **15 built-in coats + custom coat editor** | Tuxedo, Ginger tabby, Brown tabby, Calico, Tortoiseshell, Siamese, Flame point, Black, Snow (odd eyes), Blue, Gray & white, Ginger & white, Cream, Silver tabby, Cocoa — plus live custom coat creation |
| **4 desk themes + custom theme editor** | Oat, Midnight, Matcha, and Sakura palettes for the keyboard case, keycaps, accent keys, mouse, and optional desk mat |
| **Left-handed mode** | Mirrors the cat, keyboard, and mouse while keeping key labels, hearts, Zs, and thought bubbles un-mirrored and readable |
| **Streaming friendly** | Optional OBS green-screen fill (`#00B140`) and "Hide from screen recordings" (`NSWindow.SharingType.none`) |
| **Global shortcuts** | Hide/Show (`⌘⌥K`), Lock click-through (`⌘⌥L`), Privacy Mode (`⌘⌥P`) — all rebindable in Settings |
| **Display & power aware** | Adaptive 15–120 fps refresh via `CADisplayLink`; automatically pauses rendering when hidden, occluded, or when the display sleeps |

![Key poses](art/poses/_sheet.png)

![Built-in coats](art/coats/_sheet.png)

---

## Getting started

**[Download the latest macOS release →](https://github.com/ikatkov/typurr/releases/latest)** *(macOS 13+, Apple silicon & Intel universal)*

Open `Typurr.dmg`, drag **Typurr** into **Applications**, and launch it. On first launch, Typurr guides you through granting **Input Monitoring** (`System Settings → Privacy & Security → Input Monitoring`) for keyboard tracking; mouse tracking, eye tracking, petting, and idle animations work immediately even without it.

### Build from source

Requires Xcode 16+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`):

```bash
cd macos
xcodegen generate
xcodebuild -scheme Typurr -destination 'platform=macOS' test
```

Open `macos/Typurr.xcodeproj` in Xcode to run directly, or build a universal Release archive and DMG with `./macos/scripts/release.sh`.

Don't have a Mac handy? Try the **[live browser demo](https://ikatkov.github.io/typurr/demo/)** (or run it locally with `node tools/serve.mjs` and open `http://localhost:8123/demo/`).

---

## How it's implemented

Typurr is a native macOS menu-bar app written in **Swift**, **AppKit**, **SceneKit**, **Metal**, and **SwiftUI** with zero third-party runtime dependencies.

The central design choice is **2.5D flat-illustrated 3D**: instead of hand-coding dozens of 2D sprite frames or brittle perspective warps, Typurr animates a real 5-bone 3D skeletal cat rendered with 100% unlit flat materials through a telephoto camera (`13.3°` field of view), then runs a full-screen Metal post-processing shader that adds organic static edge wobble, silhouette ink kiss, and matte paper micro-grain. That gives continuous head turns, smooth 30° torso leans, and consistent proportions across every coat while reading on screen like hand-drawn editorial illustration.

```mermaid
flowchart LR
  subgraph Input["macOS Input Layer"]
    KB["KeyboardMonitor<br/>Listen-only CGEventTap"]
    MS["MouseMonitor<br/>Global NSEvent monitors"]
    HK["HotKeys<br/>Carbon RegisterEventHotKey"]
    CV["CatView<br/>Head pat & window drag"]
  end

  subgraph Privacy["Privacy Boundary"]
    PR{"Privacy Mode?"}
  end

  subgraph Engine["Simulation Engine (CatBrain)"]
    SM["State Machine<br/>awake / daydream / sleep / waking"]
    SP["Spring Physics<br/>head, body, paws, ears, tail"]
    PT["Particle Emitters<br/>labels, hearts, Zs, bubbles"]
  end

  subgraph Render["Two-Layer Rendering Pipeline"]
    S3D["CatScene3D (SceneKit)<br/>5-bone skinned rig + unlit fur UVs"]
    GPU["Metal Post-Process<br/>HandDrawnPostProcess.metal"]
    OV["Retina 2D Overlay<br/>CatOverlayView (CoreGraphics)"]
  end

  WIN["CatPanel (NSPanel)<br/>Transparent + dynamic click-through"]

  KB --> PR
  PR -- "Off: keyId + layout label" --> SM
  PR -- "On: hand only (L/R/thumb)" --> SM
  MS --> SM
  CV --> SM
  HK --> WIN
  SM --> SP --> S3D
  SM --> PT --> OV
  S3D --> GPU --> WIN
  OV --> WIN
```

### 1. Input capture & privacy boundary

Keyboard and pointer events flow through thin macOS adapters before reaching the engine so privacy rules are enforced structurally, not just visually:

```mermaid
sequenceDiagram
  autonumber
  participant User as User Input
  participant Tap as KeyboardMonitor (CGEventTap)
  participant Layout as LayoutLabels (UCKeyTranslate)
  participant Router as AppDelegate Input Router
  participant Brain as CatBrain (Pure Engine)

  User->>Tap: Physical key down (mac virtual keycode)
  Note over Tap: Listen-only .cgSessionEventTap<br/>Ignores key autorepeat, disambiguates L/R modifiers via NX_DEVICE masks
  Tap->>Router: onKey(keycode, isDown)
  Router->>Router: Lookup keyId + hand in keyboard.json
  alt Privacy Mode enabled
    Note over Router,Brain: Key identity stops here — only hand crosses into CatBrain
    Router->>Brain: handDown(L / R / thumb)
  else Normal mode
    Router->>Layout: label(for: keycode) via TIS + UCKeyTranslate
    Layout-->>Router: Layout-aware glyph (cached per input source)
    Router->>Brain: keyDown(keyId, label)
  end
```

| Subsystem | Implementation | Key invariant |
|---|---|---|
| **Keyboard (`KeyboardMonitor.swift`)** | Listen-only `CGEventTap` on `.cgSessionEventTap` (`CGPreflightListenEventAccess`). Re-enables itself on `.tapDisabledByTimeout`. | Never requires Accessibility permission; never writes keystrokes to disk or logs; respects Secure Keyboard Entry. |
| **Modifiers** | Inspects device-dependent `IOKit` `NX_DEVICE*KEYMASK` bits on `flagsChanged` plus `maskSecondaryFn` (`0x3F`). Caps Lock (`0x39`) synthesizes a `120 ms` tap. | Distinguishes left vs. right Shift, Command, Option, and Control so the correct paw strikes. |
| **Layout labels (`LayoutLabels.swift`)** | `TISCopyCurrentKeyboardLayoutInputSource` + `UCKeyTranslate`, cached per input source and invalidated on `kTISNotifySelectedKeyboardInputSourceChanged`. | Printable keys display the active layout's character (AZERTY, QWERTZ, JIS) while non-printables keep clean symbols (`⌘`, `⇧`, `⏎`, `space`). |
| **Mouse (`MouseMonitor.swift`)** | `NSEvent.addGlobalMonitorForEvents` for move, drag, button press/release, and scroll wheel; cursor position polled via `NSEvent.mouseLocation`. | Requires zero permissions; global monitors never mistake petting clicks on Typurr's own panel for desktop mouse activity. |
| **Hotkeys (`HotKeys.swift`)** | Carbon `RegisterEventHotKey` with persistent keycode/modifier bindings in `UserDefaults`. | Works even when the cat window is locked click-through or another app is focused. |

### 2. Deterministic simulation engine (`CatBrain`)

[CatBrain.swift](macos/Typurr/Engine/CatBrain.swift) is a pure, AppKit-free state machine that consumes input events and clamped `dt` steps (`≤ 0.05 s`) and produces a flat `Pose` value struct every frame. Randomness is injected so every behavior test is 100% deterministic.

| Mechanism | Behavior | Implementation detail |
|---|---|---|
| **Typing choreography** | Instant key release snaps the paw back to a mid-chest ready pose (`paw.ready`), cocks back and smashes straight down on every fresh keystroke, rocks the keyboard (`kbShakeY`, `kbTiltZ`), and smoothly lowers both paws back to the desk after `1.15 s` idle. | Each paw tracks `ready` (`0…1`), `smash` impact impulse, `lift`, and `press` independently of held-key state so rapid bursts feel punchy without hovering over keys. |
| **Mouse reach & torso lean** | Moving, clicking, or scrolling the desktop mouse assigns the mouse-side paw to the mouse anchor (`392, 349` in scene units) while the other paw remains free for simultaneous keyboard shortcuts (`mouse-and-key`). | Active reach distance drives lateral torso lean (`~30°` max) and head yaw/pitch from a firmly planted pelvis instead of extending limb length. |
| **Gaze & pupils** | Looks down at the keyboard (tracking the active key) while typing, and smoothly tracks cursor coordinates across the screen when idle or using the mouse. | Pupil offset, head yaw/pitch, and pupil dilation (`pupilRound`, slit-to-round) are driven by active key position during typing bursts and pointer proximity otherwise. |
| **Head petting** | Press-and-hold on the head enters petting mode after `0.12 s` (shorter drags move the window instead), tilts the head into the hand, suppresses mouse-paw hijacking while petting, wakes gently from sleep, and emits rising heart particles. | `hitTestHead` matches the 3D head silhouette; movement while petting biases head tilt toward the stroking direction. |
| **Idle lifecycle** | `awake` → `daydream` (after `45 s`, bobbing fish thought bubble) → `sleep` (after `180 s`, curled lower posture, closed crescents, floating `Z`s, breathing nose bubble) → `waking` (startled wide eyes + `'o'` mouth + head shake on input). | All timers are user-configurable; `isBusy` reports whether any spring, paw, or particle requires 60+ fps or can downshift to 30 / 15 fps. |

### 3. Flat hand-drawn 3D skeletal rig (`CatScene3D`)

[CatScene3D.swift](macos/Typurr/Engine/CatScene3D.swift) constructs the entire 3D character procedurally in code with zero external model files, layering five pieces together:

| Step 1 · 5-Bone Unified Body | Step 2 · Telephoto 2.5D Camera |
|---|---|
| ![5-bone unified body skeleton](art/explain/01-skeleton.gif) | ![Telephoto 2.5D camera dolly-zoom](art/explain/02-camera.gif) |
| **Step 3 · Procedural UV Fur & Surface-Conformed Face** | **Step 4 · Fixed-Length Forelegs & Chest Smash** |
| ![UV fur and surface-conformed face](art/explain/03-face-and-fur.gif) | ![Fixed-length forelegs and chest-retreat typing](art/explain/04-arms-and-lean.gif) |

| Component | Construction & design invariants |
|---|---|
| **5-bone unified body** | `pelvis → spine → chest → neck → head` linear-blend skinned mesh lofted from radial cross-sections (`48 × 56` grid) with full kitten cheeks, smooth neck transition, and soft belly tapering inward above the paws. Pelvis stays planted on the desk so hind paws never drift sideways during a lean. |
| **Telephoto 2.5D camera** | Perspective camera at `(0, 5.22, 16.33)` looking at `(0, 1.06, 0.12)` with `13.3°` vertical FOV. Flattens depth foreshortening so 3D rotation reads as clean 2D editorial illustration. |
| **Procedural UV fur textures** | [CatTextureGenerator.swift](macos/Typurr/Engine/CatTextureGenerator.swift) paints `512 × 512` UV fur sheets on demand via CoreGraphics for all 15 built-in coats plus custom user coats: base fur, bib/muzzle/belly, tabby M + cheek/flank/arm stripes, deterministic organic calico/tortie patches, and radial Siamese/Flame colorpoint masks. |
| **Surface-conformed face** | Eyes, nose, startled mouth, cheek blush, and whiskers are projected directly onto the head surface (`headSurfacePoint`) with tiny outward offset — zero protruding spheres or floating decals. Eye shaders render flat almond irises, dynamic slit/round pupils, eyelids, and luminous iris-colored happy/sleep crescents that remain legible on black coats. |
| **Fixed-length forelegs & locked paws** | Each front leg is rebuilt per frame as a smooth tapered mesh from its skinned shoulder anchor to the wrist endpoint, clamped strictly to a fixed anatomical length (`MAX_LEG_LEN = 1.08`). Resting legs taper flush into the torso silhouette (eliminating parallel-tube seams or Tuxedo chest steps), and wrist endpoints terminate deep inside solid opaque-rimmed paw spheres so paws never disconnect. |
| **Desk props** | 65% mechanical keyboard (`0.84×` compact scale with individual raised keycaps that depress and glow when pressed, rocking on `kbShakeY`/`kbTiltZ`), mouse with animated scroll wheel notches and lit L/R buttons, and an optional stitched desk mat (hidden by default). |

### 4. Metal hand-drawn post-process pass & Retina 2D overlay

A raw 3D render — even unlit — looks slightly too geometrically smooth. Typurr finishes every frame with a lightweight full-screen Metal fragment shader ([HandDrawnPostProcess.metal](macos/Typurr/Engine/HandDrawnPostProcess.metal)) attached as an `SCNTechnique` on the 4× MSAA `SCNView` (and on offscreen `SCNRenderer` snapshots):

![Metal hand-drawn post-process and Retina 2D overlays](art/explain/05-postprocess.gif)

1. **Static fBm edge wobble**: Samples two-octave value noise in screen-pixel space (static, not time-varying, so there is zero boiling or flicker) and perturbs UV coordinates up to `1.15 px` weighted by a 4-tap color/alpha edge detector (`edgeMask`). Straight polygon edges read like hand-inked contours.
2. **Silhouette ink kiss**: Detects outer alpha boundaries (`aEdge`) and subtly darkens only the outermost pixel fringe (`0.04`), giving the character a crisp sticker-like separation against any light or dark wallpaper.
3. **Multiplicative matte paper grain**: Applies `±1.6%` multiplicative micro-grain (`col.rgb * (1.0 + grain)`) rather than additive noise so dark coats (Tuxedo, Black) and pupils stay velvety instead of speckled.

Above the Metal `SCNView` sits a transparent Retina `CatOverlayView` ([CatView.swift](macos/Typurr/Window/CatView.swift)) that draws crisp CoreGraphics vector overlays — keycap bubbles, hearts, `Z`s, daydream thought bubble, and the 3D-projected sleeping nose bubble — always un-mirrored even in left-handed mode.

### 5. Windowing, click-through & display-synced frame pacing

- **Non-activating floating panel (`CatPanel.swift`)**: Borderless, transparent `NSPanel` (`.borderless`, `.nonactivatingPanel`) at `.statusBar` level with `.canJoinAllSpaces`, `.fullScreenAuxiliary`, `.stationary`, and `.ignoresCycle`, overriding `canBecomeKey` and `canBecomeMain` to `false` so Typurr never interrupts typing focus.
- **Per-frame dynamic click-through (`CatWindowController.swift`)**: When unlocked, each tick converts `NSEvent.mouseLocation` to scene space and sets `panel.ignoresMouseEvents = !hitTestScene(...)`, skipping updates during active drags or pats. Locking (`⌘⌥L`) sets `ignoresMouseEvents = true` permanently.
- **Drag vs. pat disambiguation (`CatView.swift`)**: `CatView` overrides `hitTest(_:)` so `SCNView` never steals mouse events. Left-clicking the head starts a pending pat; dragging more than `6 pt` within `0.12 s` converts smoothly into `window.performDrag(with:)`, while holding enters petting mode.
- **Adaptive display-synced clock (`FrameClock.swift`)**: Uses `NSView.displayLink` (`CADisplayLink`) on macOS 14+ with `CAFrameRateRange` targeting up to `120 fps` on ProMotion displays when active, stepping down to `30 fps` when idle and `15 fps` when daydreaming or asleep, and stopping completely when hidden, occluded, or sleeping.

### 6. Verification & asset tooling

```bash
# Run all 35 native macOS tests (brain, keymap, input, settings & Metal 3D snapshots)
cd macos && xcodebuild -scheme Typurr -destination 'platform=macOS' test
```

Bundled data tables (`macos/Typurr/Resources/Data/*.json`), app/menu-bar icon sets, and documentation media (`art/demo.gif`, pose/coat/theme sheets) are generated reproducibly by the headless tooling in `tools/` and synced into the app bundle via `./macos/scripts/sync-art.sh`.

---

## Repository layout

```text
macos/
  project.yml                 XcodeGen project spec (macOS 13+ universal)
  Typurr/
    App/                      TypurrApp, AppDelegate, Settings
    Engine/                   CatBrain, CatScene3D, CatTextureGenerator,
                              HandDrawnPostProcess.metal, Coats, Keymap, Geometry, Pose
    Input/                    KeyboardMonitor, MouseMonitor, LayoutLabels,
                              HotKeys, InputPermission
    Window/                   CatPanel, CatView, CatWindowController, FrameClock
    UI/                       MenuBarController, SettingsView, CoatEditorView,
                              OnboardingView, ShortcutRecorderView, LaunchAtLogin
    Resources/                Assets.xcassets, Data/*.json, Info.plist
  TypurrTests/                35 XCTests (brain, keymap, input, settings, Metal 3D snapshots)
  scripts/                    sync-art.sh · release.sh
art/                          Generated poses/, coats/, themes/, icon/, menubar/, data/, demo.gif/mp4
tools/                        Local dev server, headless asset export, demo recording & tests
demo/                         Live browser demo hosted on GitHub Pages
docs/                         ART.md · MACOS_IMPLEMENTATION.md
```

---

## License

Released under the [MIT License](LICENSE).
