import AppKit
import Combine
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    let settings = Settings()
    let brain = CatBrain()
    private let layoutLabels = LayoutLabels()
    private let keyboardMonitor = KeyboardMonitor()
    private let mouseMonitor = MouseMonitor()
    private let hotKeys = HotKeys()

    private var inputRouter: InputRouter?
    private var menuBarController: MenuBarController?
    private var windowController: CatWindowController?
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private var editorWindow: NSWindow?

    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menuBar = MenuBarController(settings: settings)
        menuBar.currentStateProvider = { [weak self] in self?.brain.state ?? .awake }
        menuBar.isPermissionGrantedProvider = { InputPermission.isGranted }
        menuBar.onOpenOnboarding = { [weak self] in self?.showOnboarding() }
        menuBar.onOpenSettings = { [weak self] in self?.showSettings() }
        menuBar.onResetPosition = { [weak self] in self?.windowController?.resetPosition() }
        self.menuBarController = menuBar

        let router = InputRouter(labels: layoutLabels, brain: brain, settings: settings)
        self.inputRouter = router

        keyboardMonitor.onKey = { [weak router] code, isDown in
            router?.handleKey(code: code, isDown: isDown)
        }
        if InputPermission.isGranted {
            _ = keyboardMonitor.start()
        }

        mouseMonitor.onMove = { [weak self] dx, dy in
            self?.brain.mouseMoved(dx: dx, dy: dy)
        }
        mouseMonitor.onButton = { [weak self] kind, isDown in
            self?.brain.mouseButton(kind, down: isDown)
        }
        mouseMonitor.onScroll = { [weak self] dy in
            self?.brain.scroll(dy)
        }
        mouseMonitor.start()

        hotKeys.onAction = { [weak self] action in
            guard let self else { return }
            switch action {
            case .toggleVisible:
                self.settings.isVisible.toggle()
            case .toggleLock:
                self.settings.locked.toggle()
            case .togglePrivacy:
                self.settings.privacyMode.toggle()
            }
        }
        registerHotKeys()

        Publishers.Merge3(
            settings.$hotkeyToggleVisible.dropFirst().map { _ in () },
            settings.$hotkeyToggleLock.dropFirst().map { _ in () },
            settings.$hotkeyTogglePrivacy.dropFirst().map { _ in () }
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] in self?.registerHotKeys() }
        .store(in: &cancellables)

        windowController = CatWindowController(
            brain: brain,
            settings: settings,
            contextMenuProvider: { [weak menuBar] in
                menuBar?.rebuildMenu()
                return menuBar?.menu ?? NSMenu()
            }
        )

        // Show first-run onboarding card next to the cat if Input Monitoring is not yet granted
        // Skip during XCTest host runs so automated tests don't pop UI windows
        let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        if !isRunningTests && !settings.hasCompletedOnboarding && !InputPermission.isGranted {
            showOnboarding()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        keyboardMonitor.stop()
        mouseMonitor.stop()
        hotKeys.unregisterAll()
    }

    private func registerHotKeys() {
        hotKeys.register(
            toggleVisible: settings.hotkeyToggleVisible,
            toggleLock: settings.hotkeyToggleLock,
            togglePrivacy: settings.hotkeyTogglePrivacy
        )
    }

    // MARK: - Windows

    func showSettings() {
        if let win = settingsWindow {
            NSApp.activate(ignoringOtherApps: true)
            win.makeKeyAndOrderFront(nil)
            return
        }

        let rootView = SettingsView(
            settings: settings,
            brain: brain,
            onResetPosition: { [weak self] in self?.windowController?.resetPosition() },
            onStartKeyboardTap: { [weak self] in self?.keyboardMonitor.start() ?? false },
            onOpenCoatEditor: { [weak self] coat in self?.showCoatEditor(editing: coat) },
            onOpenThemeEditor: { [weak self] theme in self?.showThemeEditor(editing: theme) }
        )

        let hosting = NSHostingController(rootView: rootView)
        let window = NSWindow(contentViewController: hosting)
        window.title = "Typurr Settings"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.level = .floating
        window.isReleasedWhenClosed = false
        window.center()
        self.settingsWindow = window

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func showOnboarding() {
        if let win = onboardingWindow {
            NSApp.activate(ignoringOtherApps: true)
            win.makeKeyAndOrderFront(nil)
            return
        }

        let rootView = OnboardingView(
            onStartKeyboardTap: { [weak self] in self?.keyboardMonitor.start() ?? false },
            onDismiss: { [weak self] in
                self?.settings.hasCompletedOnboarding = true
                self?.onboardingWindow?.close()
                self?.onboardingWindow = nil
            }
        )

        let hosting = NSHostingController(rootView: rootView)
        let window = NSWindow(contentViewController: hosting)
        window.title = "Typurr Setup"
        window.styleMask = [.titled, .closable]
        window.level = .floating
        window.isReleasedWhenClosed = false

        // Position next to the cat panel if possible
        if let catFrame = windowController?.panel.frame,
           let screen = windowController?.panel.screen ?? NSScreen.main {
            let vf = screen.visibleFrame
            let w: CGFloat = 360
            let h: CGFloat = 260
            var x = catFrame.minX - w - 16
            if x < vf.minX + 16 { x = min(vf.maxX - w - 16, catFrame.maxX + 16) }
            let y = max(vf.minY + 24, min(vf.maxY - h - 24, catFrame.minY))
            window.setFrameOrigin(NSPoint(x: x, y: y))
        } else {
            window.center()
        }

        self.onboardingWindow = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func showCoatEditor(editing coat: Coat?) {
        editorWindow?.close()
        let view = CoatEditorView(settings: settings, initialCoat: coat) { [weak self] in
            self?.editorWindow?.close()
            self?.editorWindow = nil
        }
        presentEditorWindow(title: coat == nil ? "New Custom Coat" : "Edit Coat", rootView: view)
    }

    func showThemeEditor(editing theme: DeskTheme?) {
        editorWindow?.close()
        let view = ThemeEditorView(settings: settings, initialTheme: theme) { [weak self] in
            self?.editorWindow?.close()
            self?.editorWindow = nil
        }
        presentEditorWindow(title: theme == nil ? "New Custom Desk Theme" : "Edit Desk Theme", rootView: view)
    }

    private func presentEditorWindow<V: View>(title: String, rootView: V) {
        let hosting = NSHostingController(rootView: rootView)
        let window = NSWindow(contentViewController: hosting)
        window.title = title
        window.styleMask = [.titled, .closable]
        window.level = .floating
        window.isReleasedWhenClosed = false
        window.center()
        self.editorWindow = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}
