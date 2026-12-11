import AppKit

struct NotchSwipe {
    enum Direction { case left, right, up, down }

    enum Update: Equatable {
        case horizontal(CGFloat)
        case recognized(Direction)
        case finished
    }

    private enum Sequence {
        case idle, ignored, tracking(CGPoint), handled
    }

    private var sequence = Sequence.idle

    mutating func update(
        phase: NSEvent.Phase, momentum: NSEvent.Phase, delta: CGPoint,
        inverted: Bool, overNotch: Bool
    ) -> Update? {
        guard momentum.isEmpty else { return nil }
        if !phase.intersection([.ended, .cancelled, .mayBegin]).isEmpty {
            sequence = .idle
            return .finished
        }
        if phase.contains(.began) {
            sequence = overNotch ? .tracking(.zero) : .ignored
        } else if phase.contains(.changed), case .idle = sequence {
            // A phased stream can arrive already in progress when the panel gains its scroll target.
            sequence = overNotch ? .tracking(.zero) : .ignored
        }
        guard !phase.intersection([.began, .changed]).isEmpty, case var .tracking(travel) = sequence else { return nil }

        // Use the physical finger direction for either macOS scroll preference.
        let sign: CGFloat = inverted ? -1 : 1
        travel.x -= sign * delta.x
        travel.y += sign * delta.y
        let horizontal = abs(travel.x)
        let vertical = abs(travel.y)
        let isHorizontal = horizontal > vertical * 1.35
        let horizontalThreshold: CGFloat = 22
        if horizontal >= horizontalThreshold, isHorizontal {
            sequence = .handled
            return .recognized(travel.x > 0 ? .right : .left)
        }
        if vertical >= 26, vertical > horizontal * 1.35 {
            sequence = .handled
            return .recognized(travel.y > 0 ? .up : .down)
        }
        sequence = .tracking(travel)
        return .horizontal(isHorizontal ? travel.x / horizontalThreshold : 0)
    }
}
