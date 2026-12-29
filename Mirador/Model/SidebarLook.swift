import SwiftUI

/// The sidebar's look (Settings › Appearance › Colors), as the Mac's Sidebar transparency and
/// Sidebar opacity: the theme's own colour, whole or with what is behind it showing through.
/// Kept on this device.
nonisolated enum SidebarLook {
    /// The `@AppStorage` key.
    static let transparencyKey = "SidebarTransparency"
    /// What is behind the sidebar shows through until turned off.
    static let transparencyByDefault = true
    /// The `@AppStorage` key: how opaque the sidebar's colour is while it does, in percent.
    static let opacityKey = "SidebarOpacity"
    /// More than the Mac's 88: in portrait it is the list that shows through, whose text is
    /// then behind the sidebar's own.
    static let opacityByDefault = 95
    static let opacities = 10 ... 100

    /// `percent` as SwiftUI takes it, brought within `opacities`.
    static func opacity(_ percent: Int) -> Double {
        Double(min(max(percent, opacities.lowerBound), opacities.upperBound)) / 100
    }

    /// Whether this device ever shows the sidebar, so whether Settings has the switch: every
    /// iPad (a narrow window can be made wider) and an unfolded iPhone Duo (`window`, safe
    /// areas included). Other iPhones have the tabs, or a sidebar that is always solid.
    static func hasSidebar(window: CGSize, isPhone: Bool) -> Bool {
        !isPhone || DuoPosture.isUnfoldedPhone(window: window, isPhone: isPhone)
    }
}

extension EnvironmentValues {
    /// This device shows the sidebar (`SidebarLook.hasSidebar`).
    @Entry var hasSidebar = false
}
