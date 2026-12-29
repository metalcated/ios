import Foundation
import Testing
import UIKit
@testable import Mirador

/// Everything the app draws is one flat colour, and what sits on it reads.
struct FlatColorsTests {
    private func contrast(_ a: UIColor, _ b: UIColor) -> Double {
        SpaceInk.RGB(a).contrast(with: SpaceInk.RGB(b))
    }

    @Test func nothingIsDrawnInAGradient() throws {
        // The two masks that let a row run out of sight at its ends.
        let allowed: Set = ["PhoneTabBarView.swift", "SpaceSwitcher.swift"]
        let source = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "Mirador")
        let files = try #require(FileManager.default.enumerator(at: source, includingPropertiesForKeys: nil))
        let code = files.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        #expect(code.count > 100)
        let found = try code.filter { !allowed.contains($0.lastPathComponent) }
            .filter { try String(contentsOf: $0, encoding: .utf8).contains(/(Linear|Radial|Angular|Elliptical|Mesh|CG)Gradient|[a-z]Gradient\(/) }
            .map(\.lastPathComponent)
        #expect(found.isEmpty)
    }

    @Test func initialsReadOnEveryAvatar() {
        for tone in Tone.allCases {
            #expect(SpaceInk.on(UIColor(rgb: tone.fill)) == .white)
        }
        // A colour someone picked stays as it was picked: only what is on it changes.
        for picked: UInt32 in [0x000000, 0xFFFFFF, 0xFFFF00, 0xFBBC04, 0x9AA0A6, 0xB3EFD3] {
            let fill = UIColor(rgb: picked)
            #expect(contrast(SpaceInk.on(fill), fill) >= 3)
        }
    }

    @Test(arguments: ThemeColors.allCases) func thePrimaryButtonsWordsReadInEveryTheme(_ theme: ThemeColors) {
        #expect(contrast(.white, UIColor(rgb: theme.values(dark: true).button)) >= 4.5)
        // One brand for both of a theme's sides.
        #expect(theme.values(dark: true).button == theme.values(dark: false).button)
        #expect(theme.values(dark: true).brand == theme.values(dark: false).brand)
    }
}
