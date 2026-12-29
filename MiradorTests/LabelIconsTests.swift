import Testing
import UIKit
@testable import Mirador

/// Settings › Appearance › Label icons: labels in one colour or several, in every theme.
struct LabelIconsTests {
    private func traits(_ theme: ThemeColors, _ icons: LabelIcons, dark: Bool) -> UITraitCollection {
        UITraitCollection { traits in
            traits.userInterfaceStyle = dark ? .dark : .light
            traits.themeColors = theme
            traits.labelIcons = icons
        }
    }

    @Test(arguments: ThemeColors.allCases, [false, true])
    func labelsAreInOneColourOrSeveral(theme: ThemeColors, dark: Bool) {
        let one = traits(theme, .oneColor, dark: dark)
        let text = UIColor.textSecondary.resolvedColor(with: one)
        #expect(UIColor.labelTints.allSatisfy { $0.resolvedColor(with: one) == text })

        // Mono has none of its own to give: Mirador's.
        let several = traits(theme, .multicolor, dark: dark)
        let from = traits(theme == .mono ? .mirador : theme, .multicolor, dark: dark)
        let own = [UIColor.accent, .accentAmber, .accentRose, .accentSky, .accentMint]
        #expect(UIColor.labelTints.map { $0.resolvedColor(with: several) } == own.map { $0.resolvedColor(with: from) })

        // Until one is picked, each theme as it comes.
        let unpicked = traits(theme, .theme, dark: dark)
        let shown = UIColor.labelTints.map { $0.resolvedColor(with: unpicked) }
        #expect(shown == UIColor.labelTints.map { $0.resolvedColor(with: theme == .mono ? one : several) })
    }

    @Test func pickingWhatTheThemeComesWithAsksNothingOfTheOthers() {
        #expect(LabelIcons.picked(.oneColor, in: .mono) == .theme)
        #expect(LabelIcons.picked(.multicolor, in: .mono) == .multicolor)
        #expect(LabelIcons.picked(.multicolor, in: .nord) == .theme)
        #expect(LabelIcons.picked(.oneColor, in: .nord) == .oneColor)
        // What the row shows is what was picked.
        for theme in ThemeColors.allCases {
            for shown in LabelIcons.Shown.allCases {
                #expect(LabelIcons.picked(shown, in: theme).shown(in: theme) == shown)
            }
        }
    }
}
