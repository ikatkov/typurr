import AppKit
import Combine
import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings: Settings
    let brain: CatBrain
    let onResetPosition: () -> Void
    let onStartKeyboardTap: () -> Bool
    let onOpenCoatEditor: (Coat?) -> Void
    let onOpenThemeEditor: (DeskTheme?) -> Void

    var body: some View {
        TabView {
            CatSettingsTab(settings: settings, onOpenCoatEditor: onOpenCoatEditor)
                .tabItem { Label("Cat", systemImage: "pawprint") }

            DeskSettingsTab(settings: settings, onOpenThemeEditor: onOpenThemeEditor)
                .tabItem { Label("Desk", systemImage: "keyboard") }

            WindowSettingsTab(settings: settings, onResetPosition: onResetPosition)
                .tabItem { Label("Window", systemImage: "macwindow") }

            BehaviourSettingsTab(settings: settings, brain: brain)
                .tabItem { Label("Behaviour", systemImage: "sparkles") }

            PrivacySettingsTab(settings: settings, onStartKeyboardTap: onStartKeyboardTap)
                .tabItem { Label("Privacy", systemImage: "hand.raised") }

            GeneralSettingsTab(settings: settings)
                .tabItem { Label("General", systemImage: "gearshape") }
        }
        .padding(16)
        .frame(width: 540, height: 430)
    }
}

// MARK: - Cat Tab

private struct CatSettingsTab: View {
    @ObservedObject var settings: Settings
    let onOpenCoatEditor: (Coat?) -> Void

    private let columns = [GridItem(.adaptive(minimum: 145), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Coat")
                    .font(.headline)
                Spacer()
                Button("New custom coat…") {
                    onOpenCoatEditor(nil)
                }
            }

            ScrollView {
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(settings.allCoats) { coat in
                        CoatChip(
                            coat: coat,
                            isSelected: settings.coatId == coat.id,
                            isCustom: !Coats.builtIn.contains(where: { $0.id == coat.id }),
                            onSelect: { settings.coatId = coat.id },
                            onEdit: { onOpenCoatEditor(coat) },
                            onDuplicate: {
                                var copy = coat
                                copy.id = "custom-\(UUID().uuidString.prefix(8))"
                                copy.name = "\(coat.name) Copy"
                                onOpenCoatEditor(copy)
                            },
                            onDelete: {
                                settings.customCoats.removeAll { $0.id == coat.id }
                                if settings.coatId == coat.id {
                                    settings.coatId = Coats.defaultCoat.id
                                }
                            }
                        )
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(maxHeight: 205)

            Divider()

            Toggle("Eyes follow pointer", isOn: $settings.eyesFollowPointer)
            Toggle("Show key labels", isOn: $settings.showLabels)
            Toggle("Left-handed layout", isOn: $settings.leftHanded)
        }
        .padding(6)
    }
}

private struct CoatChip: View {
    let coat: Coat
    let isSelected: Bool
    let isCustom: Bool
    let onSelect: () -> Void
    let onEdit: () -> Void
    let onDuplicate: () -> Void
    let onDelete: () -> Void

    private var secondaryHex: String {
        let r = Coats.resolve(coat)
        return r.points ?? r.stripes ?? r.patches?.0 ?? r.belly ?? r.base
    }

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 8) {
                SplitSwatch(primary: coat.base, secondary: secondaryHex)
                    .frame(width: 18, height: 18)
                Text(coat.name)
                    .lineLimit(1)
                    .font(.callout)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isSelected ? Color.accentColor : Color.secondary.opacity(0.2), lineWidth: isSelected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            if isCustom {
                Button("Edit…", action: onEdit)
                Button("Delete", role: .destructive, action: onDelete)
            } else {
                Button("Duplicate as custom…", action: onDuplicate)
            }
        }
    }
}

// MARK: - Desk Tab

private struct DeskSettingsTab: View {
    @ObservedObject var settings: Settings
    let onOpenThemeEditor: (DeskTheme?) -> Void

    private let columns = [GridItem(.adaptive(minimum: 145), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Desk Theme")
                    .font(.headline)
                Spacer()
                Button("New custom theme…") {
                    onOpenThemeEditor(nil)
                }
            }

            ScrollView {
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(settings.allThemes) { theme in
                        ThemeChip(
                            theme: theme,
                            isSelected: settings.themeId == theme.id,
                            isCustom: !Themes.builtIn.contains(where: { $0.id == theme.id }),
                            onSelect: { settings.themeId = theme.id },
                            onEdit: { onOpenThemeEditor(theme) },
                            onDuplicate: {
                                var copy = theme
                                copy.id = "custom-\(UUID().uuidString.prefix(8))"
                                copy.name = "\(theme.name) Copy"
                                onOpenThemeEditor(copy)
                            },
                            onDelete: {
                                settings.customThemes.removeAll { $0.id == theme.id }
                                if settings.themeId == theme.id {
                                    settings.themeId = Themes.defaultTheme.id
                                }
                            }
                        )
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(maxHeight: 200)

            Divider()

            Toggle("Show desk mat", isOn: $settings.showMat)
            Toggle("Green screen background (#00B140 for OBS chroma key)", isOn: $settings.greenScreen)
        }
        .padding(6)
    }
}

private struct ThemeChip: View {
    let theme: DeskTheme
    let isSelected: Bool
    let isCustom: Bool
    let onSelect: () -> Void
    let onEdit: () -> Void
    let onDuplicate: () -> Void
    let onDelete: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 8) {
                SplitSwatch(primary: theme.caseColor, secondary: theme.mat)
                    .frame(width: 18, height: 18)
                Text(theme.name)
                    .lineLimit(1)
                    .font(.callout)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isSelected ? Color.accentColor : Color.secondary.opacity(0.2), lineWidth: isSelected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            if isCustom {
                Button("Edit…", action: onEdit)
                Button("Delete", role: .destructive, action: onDelete)
            } else {
                Button("Duplicate as custom…", action: onDuplicate)
            }
        }
    }
}

struct SplitSwatch: View {
    let primary: String
    let secondary: String

    var body: some View {
        Circle()
            .fill(
                LinearGradient(
                    stops: [
                        .init(color: Color(hex: primary), location: 0.0),
                        .init(color: Color(hex: primary), location: 0.52),
                        .init(color: Color(hex: secondary), location: 0.52),
                        .init(color: Color(hex: secondary), location: 1.0),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay(Circle().stroke(Color.primary.opacity(0.2), lineWidth: 1))
    }
}

// MARK: - Window Tab

private struct WindowSettingsTab: View {
    @ObservedObject var settings: Settings
    let onResetPosition: () -> Void

    var body: some View {
        Form {
            Picker("Size", selection: $settings.sizePreset) {
                ForEach(CatSizePreset.allCases) { preset in
                    Text("\(preset.displayName) (\(Int(preset.widthPoints)) pt)").tag(preset)
                }
            }
            .pickerStyle(.segmented)

            HStack {
                Text("Opacity")
                Slider(value: $settings.opacity, in: 0.3...1.0, step: 0.05)
                Text("\(Int((settings.opacity * 100).rounded()))%")
                    .monospacedDigit()
                    .frame(width: 42, alignment: .trailing)
            }

            Toggle("Lock in place (click-through)", isOn: $settings.locked)
            Toggle("Show on all Spaces", isOn: $settings.showOnAllSpaces)
            Toggle("Float over full-screen apps", isOn: $settings.floatOverFullScreen)
            Toggle("Hide from screen recordings", isOn: $settings.hideFromScreenRecordings)

            HStack {
                Spacer()
                Button("Reset Position", action: onResetPosition)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Behaviour Tab

private struct BehaviourSettingsTab: View {
    @ObservedObject var settings: Settings
    let brain: CatBrain

    private enum ReduceMotionChoice: Int, CaseIterable, Identifiable {
        case system = 0
        case on = 1
        case off = 2

        var id: Int { rawValue }
    }

    private var reduceMotionSelection: Binding<ReduceMotionChoice> {
        Binding(
            get: {
                switch settings.reduceMotionOverride {
                case nil: return .system
                case true?: return .on
                case false?: return .off
                }
            },
            set: { choice in
                switch choice {
                case .system: settings.reduceMotionOverride = nil
                case .on: settings.reduceMotionOverride = true
                case .off: settings.reduceMotionOverride = false
                }
            }
        )
    }

    var body: some View {
        Form {
            Picker("Daydream after", selection: $settings.daydreamAfter) {
                Text("15 seconds").tag(15.0)
                Text("45 seconds").tag(45.0)
                Text("2 minutes").tag(120.0)
                Text("Never").tag(0.0)
            }

            Picker("Sleep after", selection: $settings.sleepAfter) {
                Text("1 minute").tag(60.0)
                Text("3 minutes").tag(180.0)
                Text("5 minutes").tag(300.0)
                Text("10 minutes").tag(600.0)
                Text("30 minutes").tag(1800.0)
                Text("Never").tag(0.0)
            }

            Picker("Reduce motion", selection: reduceMotionSelection) {
                Text("Follow System (\(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? "On" : "Off"))")
                    .tag(ReduceMotionChoice.system)
                Text("On").tag(ReduceMotionChoice.on)
                Text("Off").tag(ReduceMotionChoice.off)
            }

            Section("Preview State") {
                HStack {
                    Button("Wake up") { brain.forceState(.awake) }
                    Button("Daydream now") { brain.forceState(.daydream) }
                    Button("Sleep now") { brain.forceState(.sleep) }
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Privacy Tab

private struct PrivacySettingsTab: View {
    @ObservedObject var settings: Settings
    let onStartKeyboardTap: () -> Bool

    @State private var isGranted: Bool = InputPermission.isGranted
    @State private var tapNeedsRelaunch: Bool = false

    private let pollTimer = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section {
                Toggle("Privacy Mode", isOn: $settings.privacyMode)
                Text("In Privacy Mode, only the hand (left, right, or thumb) reaches the cat. No keys light up and no key labels are displayed.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Shortcut") {
                ShortcutRecorderRow(
                    title: "Toggle Privacy Mode",
                    combo: $settings.hotkeyTogglePrivacy,
                    defaultCombo: .defaultTogglePrivacy
                )
            }

            Section("Keyboard Access (Input Monitoring)") {
                HStack {
                    if isGranted {
                        Label("Granted", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Label("Not granted", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                    Spacer()
                    if !isGranted {
                        Button("Allow Access") {
                            _ = InputPermission.requestAccess()
                            refresh()
                        }
                    }
                    Button("Open System Settings") {
                        InputPermission.openSystemSettings()
                    }
                }
                if tapNeedsRelaunch {
                    HStack {
                        Text("Relaunch Typurr to activate the keyboard tap.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Relaunch Typurr") {
                            InputPermission.relaunchApp()
                        }
                    }
                }
                Text("Typurr has no networking, never stores keystrokes, and ignores password fields automatically via macOS Secure Event Input.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { refresh() }
        .onReceive(pollTimer) { _ in refresh() }
    }

    private func refresh() {
        let granted = InputPermission.isGranted
        isGranted = granted
        if granted {
            tapNeedsRelaunch = !onStartKeyboardTap()
        } else {
            tapNeedsRelaunch = false
        }
    }
}

// MARK: - General Tab

private struct GeneralSettingsTab: View {
    @ObservedObject var settings: Settings
    @State private var launchAtLogin: Bool = LaunchAtLogin.isEnabled

    private var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(v) (\(b))"
    }

    var body: some View {
        Form {
            Section("Startup") {
                Toggle("Launch Typurr at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { newVal in
                        _ = LaunchAtLogin.setEnabled(newVal)
                        launchAtLogin = LaunchAtLogin.isEnabled
                    }
            }

            Section("Global Shortcuts") {
                ShortcutRecorderRow(
                    title: "Hide / Show Cat",
                    combo: $settings.hotkeyToggleVisible,
                    defaultCombo: .defaultToggleVisible
                )
                ShortcutRecorderRow(
                    title: "Lock in Place",
                    combo: $settings.hotkeyToggleLock,
                    defaultCombo: .defaultToggleLock
                )
                ShortcutRecorderRow(
                    title: "Privacy Mode",
                    combo: $settings.hotkeyTogglePrivacy,
                    defaultCombo: .defaultTogglePrivacy
                )
            }

            Section("About Typurr") {
                HStack {
                    Text("Version")
                    Spacer()
                    Text(appVersion)
                        .foregroundStyle(.secondary)
                }
                Text("100% local & offline. Zero telemetry, zero network requests, zero keystroke logging.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - SwiftUI Color <-> Hex bridge

extension Color {
    init(hex: String) {
        let (r, g, b) = ColorUtils.hexToRgb(hex)
        self.init(.sRGB, red: r / 255.0, green: g / 255.0, blue: b / 255.0, opacity: 1.0)
    }

    func toHexString() -> String {
        let nsColor = NSColor(self).usingColorSpace(.sRGB) ?? NSColor.black
        return ColorUtils.rgbToHex(
            Double(nsColor.redComponent * 255.0),
            Double(nsColor.greenComponent * 255.0),
            Double(nsColor.blueComponent * 255.0)
        )
    }
}
