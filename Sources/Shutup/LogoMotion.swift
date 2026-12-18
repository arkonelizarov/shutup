import AppKit

/// Moves the menu bar logo towards its new pose like a soft spring. It only runs while something moves.
@MainActor final class LogoMotion: ObservableObject {
    @Published private(set) var position = Logo.off
    private var target = Logo.off
    private var speed: CGFloat = 0
    private var timer: Timer?
    private var last = 0.0

    func move(to target: CGFloat) {
        self.target = target
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            stop()
        } else if timer == nil, position != target {
            last = CACurrentMediaTime()
            let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.step(to: CACurrentMediaTime()) }
            }
            // Keeps moving while a menu is open.
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
    }

    private func step(to now: Double) {
        let elapsed = min(now - last, 0.05)
        last = now
        // Critically damped: no overshoot, and a change of direction halfway stays smooth.
        let stiffness: CGFloat = 14, distance = position - target
        let push = speed + stiffness * distance, decay = exp(-stiffness * elapsed)
        speed = (speed - stiffness * push * elapsed) * decay
        position = target + (distance + push * elapsed) * decay
        if abs(target - position) < 0.004, abs(speed) < 0.04 { stop() }
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        speed = 0
        position = target
    }
}
