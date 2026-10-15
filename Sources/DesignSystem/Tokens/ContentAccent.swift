import SwiftUI

nonisolated enum ContentAccent {
    private static let accentRamp: [UInt32] = [
        0x5B5BD6, 0x34C759, 0xAF52DE, 0x0A84FF, 0x9B6B52, 0x477D78, 0x8A6A3B, 0x485866,
    ]

    private static let surfaceRamp: [UInt32] = [
        0xE4E4F5, 0xE1EDE4, 0xE6E1F2, 0xD9DDE6, 0xEFE6DC, 0xDEDAD3, 0xDBD7CF, 0xE2E2EE,
    ]

    static func hash(_ value: String) -> UInt32 {
        var hash: UInt32 = 0x811C_9DC5
        for codeUnit in value.utf16 {
            hash ^= UInt32(codeUnit)
            hash = hash &* 0x0100_0193
        }
        return hash
    }

    static func accent(for id: String) -> Color {
        color(accentRamp[Int(hash(id) % UInt32(accentRamp.count))])
    }

    static func surface(for id: String) -> Color {
        color(surfaceRamp[Int(hash(id) % UInt32(surfaceRamp.count))])
    }

    private static func color(_ hex: UInt32) -> Color {
        Color(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
