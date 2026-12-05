import AppKit
import QuartzCore

/// Display-synced high-refresh frame clock (up to 60–120 fps on ProMotion) that pauses when occluded/hidden/asleep.
final class FrameClock: NSObject {
    var onTick: ((Double) -> Void)?
    var targetFPS: Int = 60 {
        didSet {
            if targetFPS != oldValue {
                updateRate()
            }
        }
    }

    private(set) var isRunning: Bool = false
    private weak var hostView: NSView?
    private var displayLink: AnyObject? // CADisplayLink on macOS 14+
    private var fallbackTimer: DispatchSourceTimer?
    private var lastTickTime: CFTimeInterval = 0
    private var lastRenderTime: CFTimeInterval = 0

    init(hostView: NSView) {
        self.hostView = hostView
        super.init()
    }

    deinit {
        stop()
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        let now = CACurrentMediaTime()
        lastTickTime = now
        lastRenderTime = now

        if #available(macOS 14.0, *), let view = hostView {
            let link = view.displayLink(target: self, selector: #selector(handleDisplayLink(_:)))
            let maxFPS: Float = targetFPS >= 60 ? 120 : Float(max(30, targetFPS))
            link.preferredFrameRateRange = CAFrameRateRange(
                minimum: Float(min(30, max(15, targetFPS))),
                maximum: maxFPS,
                preferred: maxFPS
            )
            link.add(to: .main, forMode: .common)
            self.displayLink = link
        } else {
            startFallbackTimer()
        }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false

        if #available(macOS 14.0, *), let link = displayLink as? CADisplayLink {
            link.invalidate()
        }
        displayLink = nil

        fallbackTimer?.cancel()
        fallbackTimer = nil
    }

    private func updateRate() {
        guard isRunning else { return }
        if #available(macOS 14.0, *), let link = displayLink as? CADisplayLink {
            let maxFPS: Float = targetFPS >= 60 ? 120 : Float(max(30, targetFPS))
            link.preferredFrameRateRange = CAFrameRateRange(
                minimum: Float(min(30, max(15, targetFPS))),
                maximum: maxFPS,
                preferred: maxFPS
            )
        } else {
            startFallbackTimer()
        }
    }

    private func startFallbackTimer() {
        fallbackTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        let intervalMs = max(8, Int((1000.0 / Double(max(15, targetFPS))).rounded()))
        timer.schedule(
            deadline: .now(),
            repeating: .milliseconds(intervalMs),
            leeway: .milliseconds(1)
        )
        timer.setEventHandler { [weak self] in
            self?.step()
        }
        timer.resume()
        fallbackTimer = timer
    }

    @available(macOS 14.0, *)
    @objc private func handleDisplayLink(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        if targetFPS < 60 {
            let minInterval = 1.0 / Double(max(15, targetFPS))
            if now - lastRenderTime < minInterval * 0.85 {
                return
            }
        }
        lastRenderTime = now
        step(now: now)
    }

    private func step(now: CFTimeInterval = CACurrentMediaTime()) {
        let dt = min(max(0, now - lastTickTime), 0.05)
        lastTickTime = now
        onTick?(dt)
    }
}
