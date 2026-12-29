import SwiftUI
import Testing
import UIKit
@testable import Mirador

/// Settings › Appearance › Sidebar transparency: where the switch shows, what it starts as,
/// and the colour the sidebar takes with it off.
struct SidebarLookTests {
    @Test func everyIPadHasASidebarEvenInANarrowWindow() {
        #expect(SidebarLook.hasSidebar(window: CGSize(width: 1210, height: 834), isPhone: false))
        #expect(SidebarLook.hasSidebar(window: CGSize(width: 375, height: 834), isPhone: false))
    }

    @Test func onlyAnUnfoldedPhoneHasASidebar() {
        // The Duo open, held either way.
        #expect(SidebarLook.hasSidebar(window: CGSize(width: 951, height: 669), isPhone: true))
        #expect(SidebarLook.hasSidebar(window: CGSize(width: 669, height: 951), isPhone: true))
        // A Pro Max, and the Duo's cover.
        #expect(!SidebarLook.hasSidebar(window: CGSize(width: 440, height: 956), isPhone: true))
        #expect(!SidebarLook.hasSidebar(window: CGSize(width: 466, height: 678), isPhone: true))
    }

    @Test func theSidebarIsSeeThroughUntilTurnedOff() throws {
        let defaults = try #require(UserDefaults(suiteName: "SidebarLookTests"))
        defaults.removePersistentDomain(forName: "SidebarLookTests")
        #expect(DevicePreferences(defaults: defaults).sidebarTransparency)
        defaults.set(false, forKey: SidebarLook.transparencyKey)
        #expect(!DevicePreferences(defaults: defaults).sidebarTransparency)
        // Its opacity waits for when it is turned on.
        #expect(DevicePreferences(defaults: defaults).sidebarOpacity == SidebarLook.opacityByDefault)
        defaults.set(40, forKey: SidebarLook.opacityKey)
        #expect(DevicePreferences(defaults: defaults).sidebarOpacity == 40)
        defaults.removePersistentDomain(forName: "SidebarLookTests")
    }

    /// As on the Mac: never so clear that the sidebar is gone, and whole at 100%.
    @Test(arguments: [(-5, 0.1), (0, 0.1), (10, 0.1), (37, 0.37), (88, 0.88), (100, 1), (400, 1)])
    func theOpacityStaysInItsRange(_ percent: Int, _ drawn: Double) {
        #expect(SidebarLook.opacity(percent) == drawn)
    }

    /// Off, the sidebar is the theme's own colour and nothing shows through: the asset
    /// catalog's for Mirador and the palettes' for the others say the same thing.
    @Test(arguments: ThemeColors.allCases, [false, true])
    func theSolidSidebarIsExactlyTheThemesColour(theme: ThemeColors, dark: Bool) {
        let traits = UITraitCollection { traits in
            traits.userInterfaceStyle = dark ? .dark : .light
            traits.themeColors = theme
        }
        let shown = UIColor.bgSidebar.resolvedColor(with: traits)
        var (red, green, blue, alpha): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        #expect(shown.getRed(&red, green: &green, blue: &blue, alpha: &alpha))
        let hex = [red, green, blue].reduce(UInt32(0)) { $0 << 8 | UInt32(($1 * 255).rounded()) }
        #expect(hex == theme.values(dark: dark).sidebar)
        #expect(alpha == 1)
    }
}
