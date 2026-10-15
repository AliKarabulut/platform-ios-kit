import SwiftUI

nonisolated enum LucideIcon: String, CaseIterable, Sendable {
    case house
    case search
    case bookOpen
    case layers3
    case userRound

    static let viewBoxSize: CGFloat = 24

    var elements: [LucideIconElement] {
        switch self {
        case .house:
            [
                .path("M15 21v-8a1 1 0 0 0-1-1h-4a1 1 0 0 0-1 1v8"),
                .path("M3 10a2 2 0 0 1 .709-1.528l7-6a2 2 0 0 1 2.582 0l7 6A2 2 0 0 1 21 10v9a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"),
            ]
        case .search:
            [
                .path("m21 21-4.34-4.34"),
                .circle(cx: 11, cy: 11, r: 8),
            ]
        case .bookOpen:
            [
                .path("M12 5v16"),
                .path("M20.001 19A2 2 0 0022 17V5a2 2 0 00-1.999-2L16 3.002A5 5 0 0012 5a5 5 0 00-4-2H4a2 2 0 00-2 2v12a2 2 0 001.999 2H8a5 5 0 014 2 5 5 0 014-2z"),
            ]
        case .layers3:
            [
                .path("M12.83 2.18a2 2 0 0 0-1.66 0L2.6 6.08a1 1 0 0 0 0 1.83l8.58 3.91a2 2 0 0 0 1.66 0l8.58-3.9a1 1 0 0 0 0-1.83z"),
                .path("M2 12a1 1 0 0 0 .58.91l8.6 3.91a2 2 0 0 0 1.65 0l8.58-3.9A1 1 0 0 0 22 12"),
                .path("M2 17a1 1 0 0 0 .58.91l8.6 3.91a2 2 0 0 0 1.65 0l8.58-3.9A1 1 0 0 0 22 17"),
            ]
        case .userRound:
            [
                .circle(cx: 12, cy: 8, r: 5),
                .path("M20 21a8 8 0 0 0-16 0"),
            ]
        }
    }

    var path: Path {
        var path = Path()
        for element in elements {
            switch element {
            case let .path(data):
                SVGPathData.append(data, to: &path)
            case let .circle(cx, cy, r):
                path.addEllipse(in: CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r))
            }
        }
        return path
    }
}

nonisolated enum LucideIconElement: Sendable {
    case path(String)
    case circle(cx: CGFloat, cy: CGFloat, r: CGFloat)
}

struct LucideIconView: View {
    let icon: LucideIcon
    var size: CGFloat = LucideIcon.viewBoxSize
    var strokeWidth: CGFloat = 2

    var body: some View {
        LucideIconShape(icon: icon)
            .stroke(style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

nonisolated struct LucideIconShape: Shape {
    let icon: LucideIcon

    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let scale = side / LucideIcon.viewBoxSize
        let transform = CGAffineTransform(translationX: rect.midX - side / 2, y: rect.midY - side / 2)
            .scaledBy(x: scale, y: scale)
        return icon.path.applying(transform)
    }
}

nonisolated enum SVGPathData {
    static func append(_ data: String, to path: inout Path) {
        var parser = Parser(data: Array(data.utf8))
        var command: UInt8 = 0
        var current = CGPoint.zero
        var subpathStart = CGPoint.zero
        var lastCubicControl: CGPoint?
        var lastQuadControl: CGPoint?

        while true {
            parser.skipSeparators()
            guard let next = parser.peek() else { return }
            if isCommand(next) {
                command = next
                parser.advance()
            } else if command == 0 {
                return
            } else if command == UInt8(ascii: "M") {
                command = UInt8(ascii: "L")
            } else if command == UInt8(ascii: "m") {
                command = UInt8(ascii: "l")
            } else if command == UInt8(ascii: "Z") || command == UInt8(ascii: "z") {
                return
            }
            let isRelative = command >= UInt8(ascii: "a")
            let origin = isRelative ? current : .zero
            var nextCubicControl: CGPoint?
            var nextQuadControl: CGPoint?

            switch command {
            case UInt8(ascii: "M"), UInt8(ascii: "m"):
                guard let point = parser.point(relativeTo: origin) else { return }
                path.move(to: point)
                current = point
                subpathStart = point
            case UInt8(ascii: "L"), UInt8(ascii: "l"):
                guard let point = parser.point(relativeTo: origin) else { return }
                path.addLine(to: point)
                current = point
            case UInt8(ascii: "H"), UInt8(ascii: "h"):
                guard let x = parser.number() else { return }
                current = CGPoint(x: origin.x + x, y: current.y)
                path.addLine(to: current)
            case UInt8(ascii: "V"), UInt8(ascii: "v"):
                guard let y = parser.number() else { return }
                current = CGPoint(x: current.x, y: origin.y + y)
                path.addLine(to: current)
            case UInt8(ascii: "C"), UInt8(ascii: "c"):
                guard let control1 = parser.point(relativeTo: origin),
                      let control2 = parser.point(relativeTo: origin),
                      let end = parser.point(relativeTo: origin)
                else { return }
                path.addCurve(to: end, control1: control1, control2: control2)
                nextCubicControl = control2
                current = end
            case UInt8(ascii: "S"), UInt8(ascii: "s"):
                guard let control2 = parser.point(relativeTo: origin),
                      let end = parser.point(relativeTo: origin)
                else { return }
                let control1 = reflect(lastCubicControl, around: current)
                path.addCurve(to: end, control1: control1, control2: control2)
                nextCubicControl = control2
                current = end
            case UInt8(ascii: "Q"), UInt8(ascii: "q"):
                guard let control = parser.point(relativeTo: origin),
                      let end = parser.point(relativeTo: origin)
                else { return }
                path.addQuadCurve(to: end, control: control)
                nextQuadControl = control
                current = end
            case UInt8(ascii: "T"), UInt8(ascii: "t"):
                guard let end = parser.point(relativeTo: origin) else { return }
                let control = reflect(lastQuadControl, around: current)
                path.addQuadCurve(to: end, control: control)
                nextQuadControl = control
                current = end
            case UInt8(ascii: "A"), UInt8(ascii: "a"):
                guard let rx = parser.number(),
                      let ry = parser.number(),
                      let rotation = parser.number(),
                      let largeArc = parser.flag(),
                      let sweep = parser.flag(),
                      let end = parser.point(relativeTo: origin)
                else { return }
                addArc(
                    to: &path,
                    from: current,
                    to: end,
                    rx: rx,
                    ry: ry,
                    rotationDegrees: rotation,
                    largeArc: largeArc,
                    sweep: sweep
                )
                current = end
            case UInt8(ascii: "Z"), UInt8(ascii: "z"):
                path.closeSubpath()
                current = subpathStart
            default:
                return
            }
            lastCubicControl = nextCubicControl
            lastQuadControl = nextQuadControl
        }
    }

    private static func isCommand(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "A"), UInt8(ascii: "a"), UInt8(ascii: "C"), UInt8(ascii: "c"),
             UInt8(ascii: "H"), UInt8(ascii: "h"), UInt8(ascii: "L"), UInt8(ascii: "l"),
             UInt8(ascii: "M"), UInt8(ascii: "m"), UInt8(ascii: "Q"), UInt8(ascii: "q"),
             UInt8(ascii: "S"), UInt8(ascii: "s"), UInt8(ascii: "T"), UInt8(ascii: "t"),
             UInt8(ascii: "V"), UInt8(ascii: "v"), UInt8(ascii: "Z"), UInt8(ascii: "z"):
            true
        default:
            false
        }
    }

    private static func reflect(_ control: CGPoint?, around point: CGPoint) -> CGPoint {
        guard let control else { return point }
        return CGPoint(x: 2 * point.x - control.x, y: 2 * point.y - control.y)
    }

    private static func addArc(
        to path: inout Path,
        from start: CGPoint,
        to end: CGPoint,
        rx: CGFloat,
        ry: CGFloat,
        rotationDegrees: CGFloat,
        largeArc: Bool,
        sweep: Bool
    ) {
        guard start != end else { return }
        var rx = abs(rx)
        var ry = abs(ry)
        guard rx > 0, ry > 0 else {
            path.addLine(to: end)
            return
        }
        let phi = rotationDegrees * .pi / 180
        let cosPhi = cos(phi)
        let sinPhi = sin(phi)
        let dx = (start.x - end.x) / 2
        let dy = (start.y - end.y) / 2
        let x1 = cosPhi * dx + sinPhi * dy
        let y1 = -sinPhi * dx + cosPhi * dy

        let lambda = (x1 * x1) / (rx * rx) + (y1 * y1) / (ry * ry)
        if lambda > 1 {
            rx *= sqrt(lambda)
            ry *= sqrt(lambda)
        }

        let numerator = rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1
        let denominator = rx * rx * y1 * y1 + ry * ry * x1 * x1
        var coefficient = denominator == 0 ? 0 : sqrt(max(0, numerator / denominator))
        if largeArc == sweep {
            coefficient = -coefficient
        }
        let cx1 = coefficient * (rx * y1 / ry)
        let cy1 = coefficient * -(ry * x1 / rx)
        let center = CGPoint(
            x: cosPhi * cx1 - sinPhi * cy1 + (start.x + end.x) / 2,
            y: sinPhi * cx1 + cosPhi * cy1 + (start.y + end.y) / 2
        )

        let startVector = CGPoint(x: (x1 - cx1) / rx, y: (y1 - cy1) / ry)
        let endVector = CGPoint(x: (-x1 - cx1) / rx, y: (-y1 - cy1) / ry)
        let startAngle = angle(from: CGPoint(x: 1, y: 0), to: startVector)
        var sweepAngle = angle(from: startVector, to: endVector)
        if !sweep, sweepAngle > 0 {
            sweepAngle -= 2 * .pi
        } else if sweep, sweepAngle < 0 {
            sweepAngle += 2 * .pi
        }

        let segmentCount = max(1, Int(ceil(abs(sweepAngle) / (.pi / 2))))
        let delta = sweepAngle / CGFloat(segmentCount)
        let tangentLength = 4 / 3 * tan(delta / 4)

        func point(at theta: CGFloat) -> CGPoint {
            let x = rx * cos(theta)
            let y = ry * sin(theta)
            return CGPoint(
                x: center.x + cosPhi * x - sinPhi * y,
                y: center.y + sinPhi * x + cosPhi * y
            )
        }

        func derivative(at theta: CGFloat) -> CGPoint {
            let x = -rx * sin(theta)
            let y = ry * cos(theta)
            return CGPoint(x: cosPhi * x - sinPhi * y, y: sinPhi * x + cosPhi * y)
        }

        var theta = startAngle
        var segmentStart = start
        for segment in 0 ..< segmentCount {
            let nextTheta = theta + delta
            let segmentEnd = segment == segmentCount - 1 ? end : point(at: nextTheta)
            let startTangent = derivative(at: theta)
            let endTangent = derivative(at: nextTheta)
            path.addCurve(
                to: segmentEnd,
                control1: CGPoint(
                    x: segmentStart.x + tangentLength * startTangent.x,
                    y: segmentStart.y + tangentLength * startTangent.y
                ),
                control2: CGPoint(
                    x: segmentEnd.x - tangentLength * endTangent.x,
                    y: segmentEnd.y - tangentLength * endTangent.y
                )
            )
            theta = nextTheta
            segmentStart = segmentEnd
        }
    }

    private static func angle(from u: CGPoint, to v: CGPoint) -> CGFloat {
        let dot = u.x * v.x + u.y * v.y
        let length = sqrt((u.x * u.x + u.y * u.y) * (v.x * v.x + v.y * v.y))
        guard length > 0 else { return 0 }
        let value = acos(min(1, max(-1, dot / length)))
        return (u.x * v.y - u.y * v.x) < 0 ? -value : value
    }

    private struct Parser {
        let data: [UInt8]
        var index = 0

        init(data: [UInt8]) {
            self.data = data
        }

        func peek() -> UInt8? {
            index < data.count ? data[index] : nil
        }

        mutating func advance() {
            index += 1
        }

        mutating func skipSeparators() {
            while let byte = peek(), byte == UInt8(ascii: " ") || byte == UInt8(ascii: ",")
                || byte == UInt8(ascii: "\n") || byte == UInt8(ascii: "\t") || byte == UInt8(ascii: "\r") {
                advance()
            }
        }

        mutating func point(relativeTo origin: CGPoint) -> CGPoint? {
            guard let x = number(), let y = number() else { return nil }
            return CGPoint(x: origin.x + x, y: origin.y + y)
        }

        mutating func flag() -> Bool? {
            skipSeparators()
            guard let byte = peek() else { return nil }
            switch byte {
            case UInt8(ascii: "0"):
                advance()
                return false
            case UInt8(ascii: "1"):
                advance()
                return true
            default:
                return nil
            }
        }

        mutating func number() -> CGFloat? {
            skipSeparators()
            let start = index
            if let byte = peek(), byte == UInt8(ascii: "-") || byte == UInt8(ascii: "+") {
                advance()
            }
            var sawDigit = false
            while let byte = peek(), isDigit(byte) {
                advance()
                sawDigit = true
            }
            if let byte = peek(), byte == UInt8(ascii: ".") {
                advance()
                while let byte = peek(), isDigit(byte) {
                    advance()
                    sawDigit = true
                }
            }
            guard sawDigit else {
                index = start
                return nil
            }
            if let byte = peek(), byte == UInt8(ascii: "e") || byte == UInt8(ascii: "E") {
                let exponentStart = index
                advance()
                if let sign = peek(), sign == UInt8(ascii: "-") || sign == UInt8(ascii: "+") {
                    advance()
                }
                var sawExponentDigit = false
                while let byte = peek(), isDigit(byte) {
                    advance()
                    sawExponentDigit = true
                }
                if !sawExponentDigit {
                    index = exponentStart
                }
            }
            guard let text = String(bytes: data[start ..< index], encoding: .utf8),
                  let value = Double(text)
            else {
                index = start
                return nil
            }
            return CGFloat(value)
        }

        private func isDigit(_ byte: UInt8) -> Bool {
            byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9")
        }
    }
}

#Preview("Lucide icons") {
    VStack(spacing: 24) {
        HStack(spacing: 24) {
            ForEach(LucideIcon.allCases, id: \.self) { icon in
                LucideIconView(icon: icon, size: 48, strokeWidth: 2)
            }
        }
        HStack(spacing: 24) {
            ForEach(LucideIcon.allCases, id: \.self) { icon in
                LucideIconView(icon: icon, size: 19, strokeWidth: 2.5)
            }
        }
        .foregroundStyle(AppColor.accent)
    }
    .padding()
}
