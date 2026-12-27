import SwiftUI

extension View {
    /// The panel the sidebar sits on, docked beside the list or floating over it: the theme's
    /// own colour, as opaque as Settings › Appearance › Sidebar opacity says.
    func sidebarPanel() -> some View {
        modifier(SidebarPanel())
    }
}

/// The colour over what is behind it and nothing else, as on the Mac: no blur and no glass.
/// Whole with Sidebar transparency off, and where iOS reduces transparency or increases
/// contrast.
private struct SidebarPanel: ViewModifier {
    @AppStorage(SidebarLook.transparencyKey) private var isTransparent = SidebarLook.transparencyByDefault
    @AppStorage(SidebarLook.opacityKey) private var opacity = SidebarLook.opacityByDefault
    @Environment(\.accessibilityReduceTransparency) private var reducesTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 26) }

    func body(content: Content) -> some View {
        let isSolid = !isTransparent || reducesTransparency || contrast == .increased
        content
            .frame(width: RegularColumnWidths.sidebarWidth)
            .background {
                shape.fill(Color.bgSidebar.opacity(isSolid ? 1 : SidebarLook.opacity(opacity)))
                    // The panel's edge: a theme's sidebar and list can be close to the same colour.
                    .overlay(shape.strokeBorder(Color.borderSubtle))
            }
    }
}
