import CoreGraphics
import Foundation

nonisolated struct ProductTourTargetID: Hashable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
    let rawValue: String

    init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    init(stringLiteral value: String) {
        rawValue = value
    }

    var description: String { rawValue }
}

nonisolated struct ProductTourStep<Event: Sendable>: Identifiable, Sendable {
    enum Advance: Sendable {
        case next
        case event(name: String, accepts: @Sendable (Event) -> Bool)
    }

    enum Hint: Equatable, Sendable {
        case tap(ProductTourTargetID)
        case doubleTap(ProductTourTargetID)
        case pressDrag(ProductTourTargetID)

        var target: ProductTourTargetID {
            switch self {
            case let .tap(target), let .doubleTap(target), let .pressDrag(target): target
            }
        }
    }

    let key: String
    var target: ProductTourTargetID?
    var scope: String?
    var advance: Advance = .next
    var closesSheets = false
    var dims = true
    var hint: Hint?
    var followUpHint: Hint?
    var interactionTargets: [ProductTourTargetID] = []
    var settlesInSheet = false
    var reveals = false
    var isOptional = false

    var id: String { key }

    func accepts(_ event: Event) -> Bool {
        guard case let .event(_, accepts) = advance else { return false }
        return accepts(event)
    }

    var waitsForNext: Bool {
        if case .next = advance { return true }
        return false
    }
}

nonisolated enum ProductTourOutcome: String, Sendable {
    case completed
    case skipped
}

nonisolated struct ProductTourFrame: Equatable, Sendable {
    var rect: CGRect
    var radius: CGFloat = 0
    var firstWidth: CGFloat?
    var lastWidth: CGFloat?

    func isClose(to other: ProductTourFrame) -> Bool {
        abs(rect.minX - other.rect.minX) < 1
            && abs(rect.minY - other.rect.minY) < 1
            && abs(rect.width - other.rect.width) < 1
            && abs(rect.height - other.rect.height) < 1
            && radius == other.radius
    }
}
