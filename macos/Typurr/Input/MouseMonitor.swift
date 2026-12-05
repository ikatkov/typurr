import AppKit

/// Global mouse monitors for move/drag, buttons, and scroll wheel. Requires no macOS permissions.
final class MouseMonitor {
    var onMove: ((Double, Double) -> Void)?
    var onButton: ((MouseButtonKind, Bool) -> Void)?
    var onScroll: ((Double) -> Void)?

    private var monitors: [Any] = []

    deinit {
        stop()
    }

    func start() {
        guard monitors.isEmpty else { return }

        let moveMask: NSEvent.EventTypeMask = [
            .mouseMoved,
            .leftMouseDragged,
            .rightMouseDragged,
            .otherMouseDragged,
        ]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: moveMask, handler: { [weak self] e in
            self?.onMove?(Double(e.deltaX), Double(e.deltaY))
        }) {
            monitors.append(m)
        }

        let buttonMask: NSEvent.EventTypeMask = [
            .leftMouseDown, .leftMouseUp,
            .rightMouseDown, .rightMouseUp,
            .otherMouseDown, .otherMouseUp,
        ]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: buttonMask, handler: { [weak self] e in
            let kind: MouseButtonKind
            let isDown: Bool
            switch e.type {
            case .leftMouseDown: kind = .left; isDown = true
            case .leftMouseUp: kind = .left; isDown = false
            case .rightMouseDown: kind = .right; isDown = true
            case .rightMouseUp: kind = .right; isDown = false
            case .otherMouseDown: kind = .middle; isDown = true
            case .otherMouseUp: kind = .middle; isDown = false
            default: return
            }
            self?.onButton?(kind, isDown)
        }) {
            monitors.append(m)
        }

        if let m = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] e in
            let factor = e.hasPreciseScrollingDeltas ? 1.0 : 10.0
            self?.onScroll?(Double(e.scrollingDeltaY) * factor)
        }) {
            monitors.append(m)
        }
    }

    func stop() {
        for token in monitors {
            NSEvent.removeMonitor(token)
        }
        monitors.removeAll()
    }
}
