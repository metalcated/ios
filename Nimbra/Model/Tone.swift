import SwiftUI

/// An avatar's colours, the same six the desktop app uses: each one flat colour, deep enough
/// for white initials.
nonisolated enum Tone: CaseIterable, Hashable, Sendable {
    case violet, rose, amber, mint, sky, graphite

    /// Its colour, as `0xRRGGBB`.
    var fill: UInt32 {
        switch self {
        case .violet: 0x6E5CF6
        case .rose: 0xE0457F
        case .amber: 0xD9691E
        case .mint: 0x12936A
        case .sky: 0x2F7FE0
        case .graphite: 0x5B5A66
        }
    }

    /// The same tone for the same name, every time.
    static func `for`(_ name: String) -> Tone {
        let sum = name.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
        return allCases[sum % allCases.count]
    }
}

extension Color {
    nonisolated init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
