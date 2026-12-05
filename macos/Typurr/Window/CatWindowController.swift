import AppKit
import Combine

/// Owns the CatPanel, CatView, FrameClock, position persistence, screen clamping, click-through, and sleep/occlusion pause.
final class CatWindowController {
    let panel: CatPanel
    let catView: CatView
    private let brain: CatBrain
    private let settings: Settings
    private let clock: FrameClock

    private var cancellables = Set<AnyCancellable>()
    private var notificationObservers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []

    private var isOccluded: Bool = false
    private var isSystemAsleep: Bool = false
    private var lastReportedState: CatState = .awake

    var onStateChanged: ((CatState) -> Void)?

    init(brain: CatBrain, settings: Settings, contextMenuProvider: @escaping () -> NSMenu) {
        self.brain = brain
        self.settings = settings

        let initialSize = settings.sizePreset.size
        let initialOrigin = Self.defaultOrigin(for: initialSize)
        self.panel = CatPanel(contentRect: NSRect(origin: initialOrigin, size: initialSize))
        self.catView = CatView(frame: NSRect(origin: .zero, size: initialSize), brain: brain, settings: settings)
        self.catView.autoresizingMask = [.width, .height]
        self.catView.contextMenuProvider = contextMenuProvider
        self.panel.contentView = catView
        self.clock = FrameClock(hostView: catView)

        self.catView.onDidMoveWindow = { [weak self] in
            self?.persistCurrentOrigin()
        }

        self.clock.onTick = { [weak self] dt in
            self?.tick(dt)
        }

        applyAllSettings()
        restoreOrDefaultPosition()
        observeSettings()
        observeSystemEvents()

        if settings.isVisible {
            show()
        } else {
            hide()
        }
    }

    deinit {
        clock.stop()
        for obs in notificationObservers {
            NotificationCenter.default.removeObserver(obs)
        }
        for obs in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
        }
    }

    // MARK: - Visibility & lifecycle

    func show() {
        panel.orderFrontRegardless()
        catView.updateBackingScale()
        updateClockRunning()
    }

    func hide() {
        panel.orderOut(nil)
        clock.stop()
    }

    func resetPosition() {
        let size = settings.sizePreset.size
        let origin = Self.defaultOrigin(for: size)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        settings.saveWindowOrigin(origin, for: Self.displayFingerprint())
    }

    // MARK: - Settings application

    func applyAllSettings() {
        applySize()
        applyOpacity()
        applyWindowBehavior()
        applyClickThrough()
        applyBrainOptions()
        catView.renderFrame()
    }

    private func applySize() {
        let newSize = settings.sizePreset.size
        var frame = panel.frame
        if frame.size != newSize {
            // Keep bottom-right anchored when resizing so the cat stays docked nicely
            let deltaW = newSize.width - frame.width
            frame.origin.x -= deltaW
            frame.size = newSize
            frame = Self.clampFrameToScreens(frame)
            panel.setFrame(frame, display: true)
            catView.frame = NSRect(origin: .zero, size: newSize)
            catView.updateBackingScale()
            persistCurrentOrigin()
        }
    }

    private func applyOpacity() {
        panel.alphaValue = CGFloat(max(0.3, min(1.0, settings.opacity)))
    }

    private func applyWindowBehavior() {
        var behavior: NSWindow.CollectionBehavior = [.stationary, .ignoresCycle]
        if settings.showOnAllSpaces {
            behavior.insert(.canJoinAllSpaces)
        }
        if settings.floatOverFullScreen {
            behavior.insert(.fullScreenAuxiliary)
            panel.level = .statusBar
        } else {
            panel.level = .floating
        }
        panel.collectionBehavior = behavior
        panel.sharingType = settings.hideFromScreenRecordings ? .none : .readOnly
    }

    private func applyClickThrough() {
        if settings.locked {
            panel.ignoresMouseEvents = true
        }
    }

    private func applyBrainOptions() {
        brain.setOptions(
            mirrored: settings.leftHanded,
            privacy: settings.privacyMode,
            timing: settings.effectiveTiming,
            reduceMotion: settings.effectiveReduceMotion
        )
    }

    // MARK: - Frame tick

    private func tick(_ dt: Double) {
        let scale = Double(panel.frame.width) / Geometry.scene.w
        if scale > 0 {
            let m = NSEvent.mouseLocation
            let f = panel.frame
            let sx = (Double(m.x) - Double(f.minX)) / scale
            let sy = (Double(f.maxY) - Double(m.y)) / scale

            if settings.eyesFollowPointer {
                brain.pointerAt(sx, sy)
            } else {
                brain.pointerAt(nil, nil)
            }

            brain.tick(dt)

            if settings.locked {
                panel.ignoresMouseEvents = true
            } else if !catView.isInteracting {
                let insidePanel = m.x >= f.minX && m.x <= f.maxX && m.y >= f.minY && m.y <= f.maxY
                if insidePanel {
                    let hit = hitTestScene(x: sx, y: sy, pose: brain.pose, showMat: settings.showMat)
                    panel.ignoresMouseEvents = !hit
                } else {
                    panel.ignoresMouseEvents = false
                }
            }
        } else {
            brain.tick(dt)
        }

        catView.renderFrame()
        clock.targetFPS = brain.targetFPS

        if brain.state != lastReportedState {
            lastReportedState = brain.state
            onStateChanged?(brain.state)
        }
    }

    private func updateClockRunning() {
        let shouldRun = settings.isVisible && !isOccluded && !isSystemAsleep
        if shouldRun {
            clock.start()
        } else {
            clock.stop()
        }
    }

    // MARK: - Positioning & multi-display clamping

    static func displayFingerprint() -> String {
        let frames = NSScreen.screens
            .map { s -> String in
                let f = s.frame
                return "\(Int(f.origin.x)),\(Int(f.origin.y)),\(Int(f.size.width))x\(Int(f.size.height))"
            }
            .sorted()
        return frames.joined(separator: "|")
    }

    static func defaultOrigin(for size: NSSize) -> NSPoint {
        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let inset: CGFloat = 24
        return NSPoint(
            x: visible.maxX - size.width - inset,
            y: visible.minY + inset
        )
    }

    static func clampFrameToScreens(_ frame: NSRect) -> NSRect {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return frame }

        let totalArea = frame.width * frame.height
        guard totalArea > 0 else { return frame }

        // Check if at least 40% of the window is on some screen
        for screen in screens {
            let intersection = frame.intersection(screen.visibleFrame)
            if !intersection.isNull {
                let visibleArea = intersection.width * intersection.height
                if visibleArea / totalArea >= 0.40 {
                    return frame
                }
            }
        }

        // Clamp onto the nearest screen (or main screen)
        let targetScreen = screens.min(by: { a, b in
            let ca = NSPoint(x: a.visibleFrame.midX, y: a.visibleFrame.midY)
            let cb = NSPoint(x: b.visibleFrame.midX, y: b.visibleFrame.midY)
            let cf = NSPoint(x: frame.midX, y: frame.midY)
            return hypot(ca.x - cf.x, ca.y - cf.y) < hypot(cb.x - cf.x, cb.y - cf.y)
        }) ?? NSScreen.main ?? screens[0]

        let vf = targetScreen.visibleFrame
        let clampedX = max(vf.minX, min(vf.maxX - frame.width, frame.origin.x))
        let clampedY = max(vf.minY, min(vf.maxY - frame.height, frame.origin.y))
        return NSRect(origin: NSPoint(x: clampedX, y: clampedY), size: frame.size)
    }

    private func restoreOrDefaultPosition() {
        let size = settings.sizePreset.size
        let fp = Self.displayFingerprint()
        let rawOrigin = settings.savedWindowOrigin(for: fp) ?? Self.defaultOrigin(for: size)
        let clamped = Self.clampFrameToScreens(NSRect(origin: rawOrigin, size: size))
        panel.setFrame(clamped, display: true)
    }

    private func persistCurrentOrigin() {
        settings.saveWindowOrigin(panel.frame.origin, for: Self.displayFingerprint())
    }

    // MARK: - Observers

    private func observeSettings() {
        settings.$sizePreset
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.applySize() }
            .store(in: &cancellables)

        settings.$opacity
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.applyOpacity() }
            .store(in: &cancellables)

        Publishers.Merge3(
            settings.$showOnAllSpaces.dropFirst().map { _ in () },
            settings.$floatOverFullScreen.dropFirst().map { _ in () },
            settings.$hideFromScreenRecordings.dropFirst().map { _ in () }
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] in self?.applyWindowBehavior() }
        .store(in: &cancellables)

        settings.$locked
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] locked in
                if locked { self?.panel.ignoresMouseEvents = true }
            }
            .store(in: &cancellables)

        settings.$isVisible
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] visible in
                if visible { self?.show() } else { self?.hide() }
            }
            .store(in: &cancellables)

        Publishers.MergeMany([
            settings.$leftHanded.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            settings.$privacyMode.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            settings.$daydreamAfter.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            settings.$sleepAfter.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            settings.$reduceMotionOverride.dropFirst().map { _ in () }.eraseToAnyPublisher(),
        ])
        .receive(on: RunLoop.main)
        .sink { [weak self] in
            self?.applyBrainOptions()
            self?.catView.renderFrame()
        }
        .store(in: &cancellables)

        Publishers.MergeMany([
            settings.$coatId.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            settings.$themeId.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            settings.$customCoats.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            settings.$customThemes.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            settings.$showMat.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            settings.$greenScreen.dropFirst().map { _ in () }.eraseToAnyPublisher(),
        ])
        .receive(on: RunLoop.main)
        .sink { [weak self] in
            self?.catView.renderFrame()
        }
        .store(in: &cancellables)
    }

    private func observeSystemEvents() {
        let nc = NotificationCenter.default
        notificationObservers.append(
            nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                self?.restoreOrDefaultPosition()
            }
        )
        notificationObservers.append(
            nc.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: panel, queue: .main) { [weak self] _ in
                guard let self else { return }
                self.isOccluded = !self.panel.occlusionState.contains(.visible)
                self.updateClockRunning()
            }
        )
        notificationObservers.append(
            nc.addObserver(forName: NSWindow.didChangeBackingPropertiesNotification, object: panel, queue: .main) { [weak self] _ in
                self?.catView.updateBackingScale()
                self?.catView.renderFrame()
            }
        )

        let ws = NSWorkspace.shared.notificationCenter
        let pauseNames: [Notification.Name] = [
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.willSleepNotification,
            NSWorkspace.sessionDidResignActiveNotification,
        ]
        for name in pauseNames {
            workspaceObservers.append(
                ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    guard let self else { return }
                    self.isSystemAsleep = true
                    self.brain.clearAll()
                    self.updateClockRunning()
                }
            )
        }

        let wakeNames: [Notification.Name] = [
            NSWorkspace.screensDidWakeNotification,
            NSWorkspace.didWakeNotification,
            NSWorkspace.sessionDidBecomeActiveNotification,
        ]
        for name in wakeNames {
            workspaceObservers.append(
                ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    guard let self else { return }
                    self.isSystemAsleep = false
                    self.brain.clearAll()
                    self.updateClockRunning()
                }
            )
        }

        workspaceObservers.append(
            ws.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.applyBrainOptions()
            }
        )
    }
}
