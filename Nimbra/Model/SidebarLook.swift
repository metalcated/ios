import SwiftUI

/// The sidebar's look (Settings › Appearance › Colors), as on the Mac's Sidebar
/// transparency: glass over what is behind it or, off, the theme's own colour alone. On at
/// first, as the system draws a sidebar. Kept on this device.
nonisolated enum SidebarLook {
    /// The `@AppStorage` key.
    static let transparencyKey = "SidebarTransparency"
    /// The sidebar starts as glass.
    static let transparencyByDefault = true

    /// Whether this device ever shows the sidebar, so whether Settings has the switch: every
    /// iPad (a narrow window can be made wider) and an unfolded iPhone Duo (`window`, safe
    /// areas included). Other iPhones have the tabs instead.
    static func hasSidebar(window: CGSize, isPhone: Bool) -> Bool {
        !isPhone || DuoPosture.isUnfoldedPhone(window: window, isPhone: isPhone)
    }
}

extension EnvironmentValues {
    /// This device shows the sidebar (`SidebarLook.hasSidebar`).
    @Entry var hasSidebar = false
}
