import AppKit
import SwiftUI

// MARK: - Live 3D Metal SceneKit preview

struct ScenePreviewView: NSViewRepresentable {
    let coat: Coat
    let theme: DeskTheme
    let showMat: Bool
    let showLitPreview: Bool

    func makeNSView(context: Context) -> PreviewCanvasView {
        let view = PreviewCanvasView()
        view.update(coat: coat, theme: theme, showMat: showMat, showLitPreview: showLitPreview)
        return view
    }

    func updateNSView(_ nsView: PreviewCanvasView, context: Context) {
        nsView.update(coat: coat, theme: theme, showMat: showMat, showLitPreview: showLitPreview)
    }

    final class PreviewCanvasView: NSView {
        private let scene3D = CatScene3D()
        private let imageView = NSImageView()

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            imageView.autoresizingMask = [.width, .height]
            imageView.imageScaling = .scaleProportionallyUpOrDown
            imageView.frame = bounds
            addSubview(imageView)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        func update(coat: Coat, theme: DeskTheme, showMat: Bool, showLitPreview: Bool) {
            var pose = Pose.defaultPose()
            if showLitPreview, let keyF = Geometry.keyById["f"] {
                pose.keys["f"] = 1.0
                pose.mouse.left = 1.0
                pose.paws.L = PawPose(x: keyF.cx, y: keyF.cy + 1, lift: 0, press: 1)
                pose.paws.R = PawPose(x: Geometry.mouse.x - 1, y: Geometry.mouse.y - 6, lift: 0, press: 0.5)
            }
            let size = CGSize(width: Geometry.scene.w / 2.0, height: Geometry.scene.h / 2.0)
            if let cg = scene3D.snapshot(
                size: size,
                scale: 2.0,
                pose: pose,
                coat: coat,
                theme: theme,
                options: RenderOptions(showMat: showMat, greenScreen: false)
            ) {
                imageView.image = NSImage(cgImage: cg, size: size)
            }
        }
    }
}

// MARK: - Custom Coat Editor

struct CoatEditorView: View {
    @ObservedObject var settings: Settings
    let initialCoat: Coat?
    let onClose: () -> Void

    @State private var coatId: String
    @State private var name: String
    @State private var base: Color
    @State private var useCustomInk: Bool
    @State private var ink: Color
    @State private var useBelly: Bool
    @State private var belly: Color
    @State private var blaze: Bool
    @State private var useCustomSocks: Bool
    @State private var socks: Color
    @State private var useStripes: Bool
    @State private var stripes: Color
    @State private var usePatches: Bool
    @State private var patch1: Color
    @State private var patch2: Color
    @State private var usePoints: Bool
    @State private var points: Color
    @State private var oddEyes: Bool
    @State private var eyeLeft: Color
    @State private var eyeRight: Color
    @State private var nose: Color
    @State private var innerEar: Color
    @State private var whisker: Color

    private let isEditingExistingCustom: Bool

    init(settings: Settings, initialCoat: Coat?, onClose: @escaping () -> Void) {
        self.settings = settings
        self.initialCoat = initialCoat
        self.onClose = onClose

        let source = initialCoat ?? Coats.defaultCoat
        let isExisting = initialCoat != nil && settings.customCoats.contains(where: { $0.id == initialCoat!.id })
        self.isEditingExistingCustom = isExisting

        _coatId = State(initialValue: isExisting ? source.id : "custom-\(UUID().uuidString.prefix(8))")
        _name = State(initialValue: isExisting ? source.name : (initialCoat != nil ? source.name : "My Custom Cat"))
        _base = State(initialValue: Color(hex: source.base))
        _useCustomInk = State(initialValue: source.ink != nil)
        _ink = State(initialValue: Color(hex: source.ink ?? Coats.defaultInk))
        _useBelly = State(initialValue: source.belly != nil)
        _belly = State(initialValue: Color(hex: source.belly ?? "#f8f4ec"))
        _blaze = State(initialValue: source.blaze ?? false)
        _useCustomSocks = State(initialValue: source.socks != nil)
        _socks = State(initialValue: Color(hex: source.socks ?? source.belly ?? "#f8f4ec"))
        _useStripes = State(initialValue: source.stripes != nil)
        _stripes = State(initialValue: Color(hex: source.stripes ?? "#6b4f3a"))
        _usePatches = State(initialValue: source.patches != nil)
        _patch1 = State(initialValue: Color(hex: source.patches?.first ?? "#ec943d"))
        _patch2 = State(initialValue: Color(hex: source.patches?.dropFirst().first ?? "#2f2825"))
        _usePoints = State(initialValue: source.points != nil)
        _points = State(initialValue: Color(hex: source.points ?? "#4c3a30"))

        switch source.eyes {
        case .single(let c):
            _oddEyes = State(initialValue: false)
            _eyeLeft = State(initialValue: Color(hex: c))
            _eyeRight = State(initialValue: Color(hex: c))
        case .odd(let l, let r):
            _oddEyes = State(initialValue: true)
            _eyeLeft = State(initialValue: Color(hex: l))
            _eyeRight = State(initialValue: Color(hex: r))
        }

        _nose = State(initialValue: Color(hex: source.nose))
        _innerEar = State(initialValue: Color(hex: source.innerEar))
        _whisker = State(initialValue: Color(hex: source.whisker))
    }

    private var draftCoat: Coat {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return Coat(
            id: coatId,
            name: trimmedName.isEmpty ? "Custom Cat" : trimmedName,
            base: base.toHexString(),
            ink: useCustomInk ? ink.toHexString() : nil,
            belly: useBelly ? belly.toHexString() : nil,
            blaze: useBelly && blaze ? true : nil,
            socks: useCustomSocks ? socks.toHexString() : nil,
            stripes: useStripes ? stripes.toHexString() : nil,
            patches: usePatches ? [patch1.toHexString(), patch2.toHexString()] : nil,
            points: usePoints ? points.toHexString() : nil,
            eyes: oddEyes ? .odd(eyeLeft.toHexString(), eyeRight.toHexString()) : .single(eyeLeft.toHexString()),
            nose: nose.toHexString(),
            innerEar: innerEar.toHexString(),
            whisker: whisker.toHexString()
        )
    }

    var body: some View {
        HStack(spacing: 16) {
            VStack(spacing: 10) {
                ScenePreviewView(
                    coat: draftCoat,
                    theme: settings.activeTheme,
                    showMat: settings.showMat,
                    showLitPreview: false
                )
                .frame(width: 260, height: 228)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.secondary.opacity(0.08))
                )

                Menu("Load preset from built-in…") {
                    ForEach(Coats.builtIn) { preset in
                        Button(preset.name) {
                            loadFromPreset(preset)
                        }
                    }
                }
            }

            VStack(spacing: 10) {
                Form {
                    TextField("Coat name", text: $name)

                    Section("Fur & Face") {
                        ColorPicker("Base fur", selection: $base, supportsOpacity: false)
                        ColorPicker("Nose", selection: $nose, supportsOpacity: false)
                        ColorPicker("Inner ear", selection: $innerEar, supportsOpacity: false)
                        ColorPicker("Whiskers", selection: $whisker, supportsOpacity: false)
                        Toggle("Custom outline ink", isOn: $useCustomInk)
                        if useCustomInk {
                            ColorPicker("Outline ink", selection: $ink, supportsOpacity: false)
                        }
                    }

                    Section("Eyes") {
                        Toggle("Odd eyes (different colors)", isOn: $oddEyes)
                        ColorPicker(oddEyes ? "Left eye" : "Eye color", selection: $eyeLeft, supportsOpacity: false)
                        if oddEyes {
                            ColorPicker("Right eye", selection: $eyeRight, supportsOpacity: false)
                        }
                    }

                    Section("Patterns") {
                        Toggle("Bib & muzzle (belly)", isOn: $useBelly)
                        if useBelly {
                            ColorPicker("Belly color", selection: $belly, supportsOpacity: false)
                            Toggle("Forehead blaze", isOn: $blaze)
                        }

                        Toggle("Custom paw socks", isOn: $useCustomSocks)
                        if useCustomSocks {
                            ColorPicker("Socks color", selection: $socks, supportsOpacity: false)
                        }

                        Toggle("Tabby stripes", isOn: $useStripes)
                        if useStripes {
                            ColorPicker("Stripe color", selection: $stripes, supportsOpacity: false)
                        }

                        Toggle("Calico / tortie patches", isOn: $usePatches)
                        if usePatches {
                            ColorPicker("Patch 1", selection: $patch1, supportsOpacity: false)
                            ColorPicker("Patch 2", selection: $patch2, supportsOpacity: false)
                        }

                        Toggle("Colour points (Siamese)", isOn: $usePoints)
                        if usePoints {
                            ColorPicker("Points color", selection: $points, supportsOpacity: false)
                        }
                    }
                }
                .formStyle(.grouped)

                HStack {
                    if isEditingExistingCustom {
                        Button("Delete", role: .destructive) {
                            settings.customCoats.removeAll { $0.id == coatId }
                            if settings.coatId == coatId {
                                settings.coatId = Coats.defaultCoat.id
                            }
                            onClose()
                        }
                    }
                    Spacer()
                    Button("Cancel", action: onClose)
                    Button("Save Coat") {
                        save()
                        onClose()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(16)
        .frame(width: 660, height: 470)
    }

    private func loadFromPreset(_ preset: Coat) {
        base = Color(hex: preset.base)
        useCustomInk = preset.ink != nil
        ink = Color(hex: preset.ink ?? Coats.defaultInk)
        useBelly = preset.belly != nil
        belly = Color(hex: preset.belly ?? "#f8f4ec")
        blaze = preset.blaze ?? false
        useCustomSocks = preset.socks != nil
        socks = Color(hex: preset.socks ?? preset.belly ?? "#f8f4ec")
        useStripes = preset.stripes != nil
        stripes = Color(hex: preset.stripes ?? "#6b4f3a")
        usePatches = preset.patches != nil
        patch1 = Color(hex: preset.patches?.first ?? "#ec943d")
        patch2 = Color(hex: preset.patches?.dropFirst().first ?? "#2f2825")
        usePoints = preset.points != nil
        points = Color(hex: preset.points ?? "#4c3a30")
        switch preset.eyes {
        case .single(let c):
            oddEyes = false
            eyeLeft = Color(hex: c)
            eyeRight = Color(hex: c)
        case .odd(let l, let r):
            oddEyes = true
            eyeLeft = Color(hex: l)
            eyeRight = Color(hex: r)
        }
        nose = Color(hex: preset.nose)
        innerEar = Color(hex: preset.innerEar)
        whisker = Color(hex: preset.whisker)
    }

    private func save() {
        let coat = draftCoat
        if let idx = settings.customCoats.firstIndex(where: { $0.id == coat.id }) {
            settings.customCoats[idx] = coat
        } else {
            settings.customCoats.append(coat)
        }
        settings.coatId = coat.id
    }
}

// MARK: - Custom Desk Theme Editor

struct ThemeEditorView: View {
    @ObservedObject var settings: Settings
    let initialTheme: DeskTheme?
    let onClose: () -> Void

    @State private var themeId: String
    @State private var name: String
    @State private var caseColor: Color
    @State private var caseSide: Color
    @State private var key: Color
    @State private var keyLip: Color
    @State private var keyMod: Color
    @State private var keyAccent: Color
    @State private var keyLit: Color
    @State private var mouse: Color
    @State private var mouseSide: Color
    @State private var mouseLit: Color
    @State private var mat: Color
    @State private var matStitch: Color
    @State private var bubble: Color
    @State private var bubbleInk: Color

    private let isEditingExistingCustom: Bool

    init(settings: Settings, initialTheme: DeskTheme?, onClose: @escaping () -> Void) {
        self.settings = settings
        self.initialTheme = initialTheme
        self.onClose = onClose

        let source = initialTheme ?? Themes.defaultTheme
        let isExisting = initialTheme != nil && settings.customThemes.contains(where: { $0.id == initialTheme!.id })
        self.isEditingExistingCustom = isExisting

        _themeId = State(initialValue: isExisting ? source.id : "custom-\(UUID().uuidString.prefix(8))")
        _name = State(initialValue: isExisting ? source.name : (initialTheme != nil ? source.name : "My Custom Desk"))
        _caseColor = State(initialValue: Color(hex: source.caseColor))
        _caseSide = State(initialValue: Color(hex: source.caseSide))
        _key = State(initialValue: Color(hex: source.key))
        _keyLip = State(initialValue: Color(hex: source.keyLip))
        _keyMod = State(initialValue: Color(hex: source.keyMod))
        _keyAccent = State(initialValue: Color(hex: source.keyAccent))
        _keyLit = State(initialValue: Color(hex: source.keyLit))
        _mouse = State(initialValue: Color(hex: source.mouse))
        _mouseSide = State(initialValue: Color(hex: source.mouseSide))
        _mouseLit = State(initialValue: Color(hex: source.mouseLit))
        _mat = State(initialValue: Color(hex: source.mat))
        _matStitch = State(initialValue: Color(hex: source.matStitch))
        _bubble = State(initialValue: Color(hex: source.bubble))
        _bubbleInk = State(initialValue: Color(hex: source.bubbleInk))
    }

    private var draftTheme: DeskTheme {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return DeskTheme(
            id: themeId,
            name: trimmed.isEmpty ? "Custom Desk" : trimmed,
            caseColor: caseColor.toHexString(),
            caseSide: caseSide.toHexString(),
            key: key.toHexString(),
            keyLip: keyLip.toHexString(),
            keyMod: keyMod.toHexString(),
            keyAccent: keyAccent.toHexString(),
            keyLit: keyLit.toHexString(),
            mouse: mouse.toHexString(),
            mouseSide: mouseSide.toHexString(),
            mouseLit: mouseLit.toHexString(),
            mat: mat.toHexString(),
            matStitch: matStitch.toHexString(),
            bubble: bubble.toHexString(),
            bubbleInk: bubbleInk.toHexString()
        )
    }

    var body: some View {
        HStack(spacing: 16) {
            VStack(spacing: 10) {
                ScenePreviewView(
                    coat: settings.activeCoat,
                    theme: draftTheme,
                    showMat: false,
                    showLitPreview: true
                )
                .frame(width: 260, height: 228)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.secondary.opacity(0.08))
                )

                Menu("Load preset from built-in…") {
                    ForEach(Themes.builtIn) { preset in
                        Button(preset.name) {
                            loadFromPreset(preset)
                        }
                    }
                }
            }

            VStack(spacing: 10) {
                Form {
                    TextField("Theme name", text: $name)

                    Section("Keyboard") {
                        ColorPicker("Case top", selection: $caseColor, supportsOpacity: false)
                        ColorPicker("Case front", selection: $caseSide, supportsOpacity: false)
                        ColorPicker("Keycap", selection: $key, supportsOpacity: false)
                        ColorPicker("Keycap lip", selection: $keyLip, supportsOpacity: false)
                        ColorPicker("Modifier cap", selection: $keyMod, supportsOpacity: false)
                        ColorPicker("Accent cap (Esc / Return)", selection: $keyAccent, supportsOpacity: false)
                        ColorPicker("Lit key glow", selection: $keyLit, supportsOpacity: false)
                    }

                    Section("Mouse & Desk Mat") {
                        ColorPicker("Mouse top", selection: $mouse, supportsOpacity: false)
                        ColorPicker("Mouse side", selection: $mouseSide, supportsOpacity: false)
                        ColorPicker("Mouse click highlight", selection: $mouseLit, supportsOpacity: false)
                        ColorPicker("Desk mat", selection: $mat, supportsOpacity: false)
                        ColorPicker("Mat stitch", selection: $matStitch, supportsOpacity: false)
                    }

                    Section("Key Labels") {
                        ColorPicker("Label bubble", selection: $bubble, supportsOpacity: false)
                        ColorPicker("Label text & border", selection: $bubbleInk, supportsOpacity: false)
                    }
                }
                .formStyle(.grouped)

                HStack {
                    if isEditingExistingCustom {
                        Button("Delete", role: .destructive) {
                            settings.customThemes.removeAll { $0.id == themeId }
                            if settings.themeId == themeId {
                                settings.themeId = Themes.defaultTheme.id
                            }
                            onClose()
                        }
                    }
                    Spacer()
                    Button("Cancel", action: onClose)
                    Button("Save Theme") {
                        save()
                        onClose()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(16)
        .frame(width: 660, height: 470)
    }

    private func loadFromPreset(_ preset: DeskTheme) {
        caseColor = Color(hex: preset.caseColor)
        caseSide = Color(hex: preset.caseSide)
        key = Color(hex: preset.key)
        keyLip = Color(hex: preset.keyLip)
        keyMod = Color(hex: preset.keyMod)
        keyAccent = Color(hex: preset.keyAccent)
        keyLit = Color(hex: preset.keyLit)
        mouse = Color(hex: preset.mouse)
        mouseSide = Color(hex: preset.mouseSide)
        mouseLit = Color(hex: preset.mouseLit)
        mat = Color(hex: preset.mat)
        matStitch = Color(hex: preset.matStitch)
        bubble = Color(hex: preset.bubble)
        bubbleInk = Color(hex: preset.bubbleInk)
    }

    private func save() {
        let theme = draftTheme
        if let idx = settings.customThemes.firstIndex(where: { $0.id == theme.id }) {
            settings.customThemes[idx] = theme
        } else {
            settings.customThemes.append(theme)
        }
        settings.themeId = theme.id
    }
}
