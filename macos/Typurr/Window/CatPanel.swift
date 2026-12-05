import AppKit

/// Borderless, transparent, non-activating always-on-top NSPanel for the cat scene.
final class CatPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false                   // art draws its own soft shadows
        level = .statusBar                  // above normal + floating windows
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isMovable = true                    // moved only via performDrag(with:) from CatView
        isMovableByWindowBackground = false // so pressing the head can become a pat
        isReleasedWhenClosed = false
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
