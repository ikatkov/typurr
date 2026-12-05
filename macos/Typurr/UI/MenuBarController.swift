import AppKit
import Combine

/// Owns the NSStatusItem and builds the shared NSMenu (menu bar + right-click on the cat) per SPEC §5.
final class MenuBarController: NSObject, NSMenuDelegate {
    private let settings: Settings
    private let statusItem: NSStatusItem
    let menu: NSMenu

    var currentStateProvider: () -> CatState = { .awake }
    var isPermissionGrantedProvider: () -> Bool = { InputPermission.isGranted }
    var onOpenOnboarding: () -> Void = {}
    var onOpenSettings: () -> Void = {}
    var onResetPosition: () -> Void = {}

    private var cancellables = Set<AnyCancellable>()

    init(settings: Settings) {
        self.settings = settings
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        self.menu = NSMenu()
        super.init()

        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu

        updateStatusIcon()
        rebuildMenu()

        settings.$privacyMode
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateStatusIcon()
            }
            .store(in: &cancellables)
    }

    func updateStatusIcon() {
        guard let button = statusItem.button else { return }
        let imageName = settings.privacyMode ? "MenuBarIconPrivacy" : "MenuBarIcon"
        let icon = NSImage(named: imageName)
        icon?.isTemplate = true
        button.image = icon
        button.toolTip = settings.privacyMode ? "Typurr (Privacy Mode)" : "Typurr"
    }

    func menuWillOpen(_ menu: NSMenu) {
        rebuildMenu()
    }

    func rebuildMenu() {
        menu.removeAllItems()

        // 1. State header (disabled)
        let stateText = currentStateProvider().menuLabel
        let header = NSMenuItem(title: "Typurr — \(stateText)", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        // Optional permission banner when Input Monitoring isn't granted
        if !isPermissionGrantedProvider() {
            let permItem = NSMenuItem(
                title: "Keyboard access needed…",
                action: #selector(handleOpenOnboarding),
                keyEquivalent: ""
            )
            permItem.target = self
            menu.addItem(permItem)
        }

        // 2. Hide/Show, Lock, Privacy
        let visItem = makeItem(
            title: settings.isVisible ? "Hide Cat" : "Show Cat",
            action: #selector(handleToggleVisible),
            combo: settings.hotkeyToggleVisible
        )
        menu.addItem(visItem)

        let lockItem = makeItem(
            title: "Lock in Place (click-through)",
            action: #selector(handleToggleLock),
            combo: settings.hotkeyToggleLock
        )
        lockItem.state = settings.locked ? .on : .off
        menu.addItem(lockItem)

        let privItem = makeItem(
            title: "Privacy Mode",
            action: #selector(handleTogglePrivacy),
            combo: settings.hotkeyTogglePrivacy
        )
        privItem.state = settings.privacyMode ? .on : .off
        menu.addItem(privItem)

        menu.addItem(.separator())

        // 3. Coat submenu
        let coatParent = NSMenuItem(title: "Coat", action: nil, keyEquivalent: "")
        let coatMenu = NSMenu()
        for coat in Coats.builtIn {
            let item = NSMenuItem(title: coat.name, action: #selector(handleSelectCoat(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = coat.id
            item.state = (settings.coatId == coat.id) ? .on : .off
            coatMenu.addItem(item)
        }
        if !settings.customCoats.isEmpty {
            coatMenu.addItem(.separator())
            for coat in settings.customCoats {
                let item = NSMenuItem(title: coat.name, action: #selector(handleSelectCoat(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = coat.id
                item.state = (settings.coatId == coat.id) ? .on : .off
                coatMenu.addItem(item)
            }
        }
        coatParent.submenu = coatMenu
        menu.addItem(coatParent)

        // 4. Desk theme submenu
        let deskParent = NSMenuItem(title: "Desk", action: nil, keyEquivalent: "")
        let deskMenu = NSMenu()
        for theme in Themes.builtIn {
            let item = NSMenuItem(title: theme.name, action: #selector(handleSelectTheme(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = theme.id
            item.state = (settings.themeId == theme.id) ? .on : .off
            deskMenu.addItem(item)
        }
        if !settings.customThemes.isEmpty {
            deskMenu.addItem(.separator())
            for theme in settings.customThemes {
                let item = NSMenuItem(title: theme.name, action: #selector(handleSelectTheme(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = theme.id
                item.state = (settings.themeId == theme.id) ? .on : .off
                deskMenu.addItem(item)
            }
        }
        deskParent.submenu = deskMenu
        menu.addItem(deskParent)

        // 5. Size submenu
        let sizeParent = NSMenuItem(title: "Size", action: nil, keyEquivalent: "")
        let sizeMenu = NSMenu()
        for preset in CatSizePreset.allCases {
            let item = NSMenuItem(title: preset.displayName, action: #selector(handleSelectSize(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = preset.rawValue
            item.state = (settings.sizePreset == preset) ? .on : .off
            sizeMenu.addItem(item)
        }
        sizeParent.submenu = sizeMenu
        menu.addItem(sizeParent)

        // 6. Opacity submenu
        let opacityParent = NSMenuItem(title: "Opacity", action: nil, keyEquivalent: "")
        let opacityMenu = NSMenu()
        for pct in [100, 80, 60, 40] {
            let item = NSMenuItem(title: "\(pct)%", action: #selector(handleSelectOpacity(_:)), keyEquivalent: "")
            item.target = self
            item.tag = pct
            let matches = Int((settings.opacity * 100.0).rounded()) == pct
            item.state = matches ? .on : .off
            opacityMenu.addItem(item)
        }
        opacityParent.submenu = opacityMenu
        menu.addItem(opacityParent)

        menu.addItem(.separator())

        // 7. Settings & Reset Position
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(handleOpenSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let resetItem = NSMenuItem(title: "Reset Position", action: #selector(handleResetPosition), keyEquivalent: "")
        resetItem.target = self
        menu.addItem(resetItem)

        menu.addItem(.separator())

        // 8. Quit
        let quitItem = NSMenuItem(
            title: "Quit Typurr",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        menu.addItem(quitItem)
    }

    private func makeItem(title: String, action: Selector, combo: HotKeyCombo) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: combo.keyEquivalentString)
        item.keyEquivalentModifierMask = combo.cocoaModifiers
        item.target = self
        return item
    }

    // MARK: - Actions

    @objc private func handleOpenOnboarding() { onOpenOnboarding() }
    @objc private func handleToggleVisible() { settings.isVisible.toggle() }
    @objc private func handleToggleLock() { settings.locked.toggle() }
    @objc private func handleTogglePrivacy() { settings.privacyMode.toggle() }

    @objc private func handleSelectCoat(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String {
            settings.coatId = id
        }
    }

    @objc private func handleSelectTheme(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String {
            settings.themeId = id
        }
    }

    @objc private func handleSelectSize(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let preset = CatSizePreset(rawValue: raw) {
            settings.sizePreset = preset
        }
    }

    @objc private func handleSelectOpacity(_ sender: NSMenuItem) {
        settings.opacity = Double(sender.tag) / 100.0
    }

    @objc private func handleOpenSettings() { onOpenSettings() }
    @objc private func handleResetPosition() { onResetPosition() }
}
