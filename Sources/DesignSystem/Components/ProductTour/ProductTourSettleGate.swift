import CoreGraphics
import Foundation

nonisolated enum ProductTourSettleGate {
    static let tolerance: CGFloat = 1
    static let timeout: TimeInterval = 8

    enum State: Equatable {
        case waiting(settledSince: TimeInterval?, last: ProductTourFrame?)
        case shown(ProductTourFrame)

        static let start = State.waiting(settledSince: nil, last: nil)

        var shownFrame: ProductTourFrame? {
            if case let .shown(frame) = self { return frame }
            return nil
        }
    }

    struct Observation {
        var now: TimeInterval
        var frame: ProductTourFrame?
        var sheetSettled: Bool
        var targetReady: Bool
    }

    static func framesAgree(_ left: ProductTourFrame, _ right: ProductTourFrame, tolerance: CGFloat = tolerance) -> Bool {
        abs(left.rect.minX - right.rect.minX) <= tolerance
            && abs(left.rect.minY - right.rect.minY) <= tolerance
            && abs(left.rect.width - right.rect.width) <= tolerance
            && abs(left.rect.height - right.rect.height) <= tolerance
    }

    static func observe(_ state: State, _ observation: Observation) -> State {
        switch state {
        case let .shown(frame):
            guard let next = observation.frame, !framesAgree(frame, next) else { return state }
            return .shown(next)
        case let .waiting(previousSince, last):
            let settledSince = previousSince ?? (observation.sheetSettled ? observation.now : nil)
            guard let frame = observation.frame else {
                return .waiting(settledSince: settledSince, last: nil)
            }
            if let settledSince, observation.now - settledSince >= timeout {
                return .shown(frame)
            }
            guard observation.sheetSettled, observation.targetReady else {
                return .waiting(settledSince: settledSince, last: nil)
            }
            if let last, framesAgree(last, frame) { return .shown(frame) }
            return .waiting(settledSince: settledSince, last: frame)
        }
    }
}
