# Typurr: art & animation reference

Typurr's artwork is **100% procedural flat-illustrated 3D**: a unified 5-bone skeletal cat mesh with unlit UV-mapped fur textures, rendered through a telephoto `13.3°` camera and finished with a GPU hand-drawn post-process shader (static edge wobble, silhouette ink kiss, and multiplicative matte paper grain). There are no baked sprite sheets or external 3D model files.

The character rig and shader are implemented identically in [`demo/src/renderer3d.js`](../demo/src/renderer3d.js) (Three.js WebGL) and [`macos/Typurr/Engine/CatScene3D.swift`](../macos/Typurr/Engine/CatScene3D.swift) + [`HandDrawnPostProcess.metal`](../macos/Typurr/Engine/HandDrawnPostProcess.metal) (SceneKit/Metal). All coats and desk palettes live in [`demo/src/coats.js`](../demo/src/coats.js) and are exported to `art/data/*.json` by `node tools/export-art.mjs`.

| Asset | Path | Use |
|---|---|---|
| Key poses (PNG@2x + exact pose JSON) | `art/poses/` | Visual reference & pose fixtures |
| Pose contact sheet | `art/poses/_sheet.png` | README & visual overview |
| Coats (PNG) + sheet | `art/coats/` | Coat reference & thumbnails |
| Desk themes sheet | `art/themes/_sheet.png` | Palette reference |
| App icon | `art/icon/AppIcon.appiconset/` | Synced into `macos/Typurr/Resources/Assets.xcassets` |
| App icon master | `art/icon/AppIcon-1024.png` | Marketing, DMG icon |
| Menu-bar icons (template) | `art/menubar/MenuBarIcon.imageset`, `MenuBarIconPrivacy.imageset` | Synced into `Assets.xcassets` (`isTemplate = true`) |
| Animated tour | `art/demo.gif`, `art/demo.mp4` | README & motion reference |
| Step-by-step rig explainers | `art/explain/01-*.gif` … `05-*.gif` | README technical walkthrough |
| Data | `art/data/*.json` | Bundled into the macOS app (`keyboard`, `coats`, `themes`, `timing`, `geometry`) |

![poses](../art/poses/_sheet.png)

## 1. Visual style & shader rules

- **Flat unlit editorial aesthetic**: All meshes use pure unlit materials (`MeshBasicMaterial` on WebGL, `.constant` lighting model in SceneKit) so the cat reads as crisp storybook illustration rather than shaded 3D clay.
- **GPU hand-drawn finish**: A full-screen post-process pass (`HandDrawnPostProcess.metal` / WebGL post shader) applies:
  - Static two-octave fBm UV wobble (up to `1.15 px` on detected edges) so contours feel hand-inked without temporal flicker.
  - Subtle outer alpha silhouette darkening (`ink kiss`) so light and dark coats stay legible against any desktop wallpaper.
  - Multiplicative matte paper micro-grain (`±1.6%`) so dark coats and pupils remain velvety.
- **Readable on dark coats**: Dark coats (luminance `< 0.06`) automatically lighten fur creases, paw rims, and facial features; happy (`^`) and sleeping (`u`) eye crescents render in luminous iris colors so expressions read clearly on Tuxedo and Black coats.
- **Never mirror text**: Left-handed mode mirrors the 3D scene horizontally while the Retina 2D overlay layer draws keycap bubbles, hearts, `Z`s, and thought bubbles un-mirrored at mirrored screen coordinates.

## 2. Coordinate system & 5-bone rig

Scene coordinates live in a **480 × 420 y-down space** (`art/data/geometry.json`) mapped into the 3D world with a telephoto camera (`fov = 13.3°`, position `(0, 5.22, 16.33)`, look-at `(0, 1.06, 0.12)`):

- **Unified skinned body**: `pelvis → spine → chest → neck → head` linear-blend skinned lofted body. The pelvis stays planted on the desk so hind paws never slide when leaning toward the mouse.
- **Surface-conformed facial features**: Eyes, nose, startled `'o'` mouth, cheek blush, and whiskers are projected directly onto the head surface (`headSurfacePoint`) so they follow head yaw, pitch, and roll cleanly.
- **Fixed-length forelegs**: Each foreleg is rebuilt smoothly from its skinned shoulder to its wrist endpoint, strictly clamped to `MAX_LEG_LEN = 1.08`. Instead of rubber-band stretching to reach the mouse, the spine and chest lean ~30° sideways from the planted pelvis.
- **Connected solid paws**: Resting legs taper flush into the torso silhouette; wrist endpoints terminate inside solid opaque-rimmed paw spheres so paws never disconnect during rapid strikes or chest retreats.
- **Typing choreography**: On key press, the paw strikes straight down from the chest ready pose and rocks the keyboard (`kbShakeY`, `kbTiltZ`). On release, the paw retreats straight back to the mid-chest ready pose and lowers smoothly to the desk after `1.15 s` idle.
- **Desk props**: Compact `0.84×` 65% ANSI keyboard with individual depressible glowing keycaps, animated mouse with scroll wheel notches and lit buttons, and an optional stitched desk mat (`showMat: false` by default).

## 3. Coats

![coats](../art/coats/_sheet.png)

Procedural `512 × 512` UV fur textures (`CatTextureGenerator.swift` / `renderer3d.js`) paint each coat on demand from `coats.json` or the in-app custom coat editor:

- `belly`: chest bib + muzzle/chin (`blaze` adds a forehead stripe; tuxedo adds a white tail tip).
- `stripes`: forehead tabby "M", cheek stripes, curved flank stripes, tail rings, and arm rings.
- `patches`: deterministic organic blobs (calico and tortoiseshell).
- `points`: color-point ears, radial nose/face mask, tinted paws and tail tip (Siamese and Flame point).
- Independent per-eye iris colors (`Snow` is odd-eyed).

**Adding a built-in coat**: append to `COATS` in `demo/src/coats.js`, run `node tools/export-art.mjs`, and run `./macos/scripts/sync-art.sh`.

## 4. Desk themes

![themes](../art/themes/_sheet.png)

Each theme defines `case`, `caseSide`, `key`, `keyLip`, `keyMod`, `keyAccent`, `keyLit`, `mouse`, `mouseSide`, `mouseLit`, `mat`, `matStitch`, `bubble`, and `bubbleInk`. Accent caps highlight `Esc/\`` and `Return`; modifier caps tint non-character keys.

## 5. 2D Retina overlays

Drawn crisp on the un-mirrored 2D overlay layer (`CatOverlayView` / `#overlay`):

- **Key labels**: rounded tag with downward pointer, theme `bubble` fill + `bubbleInk` outline, heavy rounded system font, ease-out-back pop-in over `0.14 s`.
- **Zs**: path-drawn `Z` with light halo and ink stroke, drifting upward and right over `3.2 s` while asleep.
- **Hearts**: pink `#ff7d97` with ink outline and highlight dot, rising during head pats.
- **Thought bubble**: overlapping cloud puffs with a blue fish (`#6fa8dc`), bobbing gently during daydreaming.
- **Nose bubble**: translucent light-blue breathing bubble anchored to the 3D-projected nose position while asleep.

## 6. Icons

- **App icon** (`art/icon/AppIcon-1024.png` + `AppIcon.appiconset/`): Apple's 1024 macOS grid (824 rounded square, 100 px margin, r 185) with a warm sunny radial gradient and the 3D Tuxedo kitten pressing a glowing key while holding its other paw ready at its chest.
- **Menu-bar icons** (`art/menubar/`): 18 pt monochrome template silhouettes (`isTemplate = true`) for awake and privacy (closed eyes) states, automatically tinted by macOS for light and dark menu bars.

![menubar](../art/menubar/_preview.png)

## 7. Regenerating assets

```bash
cd tools && npm install && cd ..
node tools/export-art.mjs      # art/poses, coats, themes, icon, menubar, data
node tools/record-demo.mjs        # art/demo.gif + art/demo.mp4 (requires ffmpeg)
node tools/record-explainers.mjs  # art/explain/01..05 step-by-step GIFs (requires ffmpeg)
./macos/scripts/sync-art.sh    # sync data and asset catalogs into macos/Typurr/Resources
node --test tools/test-demo.mjs
```

Both export scripts drive headless Chrome/Chromium via `playwright-core` (set `CHROME_PATH` if Chrome is installed in a non-standard location).
