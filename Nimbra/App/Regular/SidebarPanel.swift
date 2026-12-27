import SwiftUI

extension View {
    /// The panel the sidebar sits on, docked beside the list or floating over it: the
    /// system's glass or, with Sidebar transparency off, the theme's own colour.
    func sidebarPanel() -> some View {
        modifier(SidebarPanel())
    }
}

/// One modifier for both looks, so the switch changes only what is behind the sidebar: the
/// sidebar itself keeps its place and what it has loaded.
private struct SidebarPanel: ViewModifier {
    @AppStorage(SidebarLook.transparencyKey) private var isTransparent = SidebarLook.transparencyByDefault

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 26) }

    func body(content: Content) -> some View {
        content
            .frame(width: RegularColumnWidths.sidebarWidth)
            .background {
                if !isTransparent {
                    // The hairline is the edge the glass had: a theme's sidebar and list can
                    // be close to the same colour.
                    shape.fill(Color.bgSidebar)
                        .overlay(shape.strokeBorder(Color.borderSubtle))
                }
            }
            .glassEffect(isTransparent ? .regular : .identity, in: shape)
    }
}
