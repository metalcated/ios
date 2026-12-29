import SwiftUI

/// The sidebar floats above the current mailbox with the rest of the window dimmed.
struct FloatingSidebar: View {
    @Binding var list: ListChoice
    let hide: () -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.scrim
                .ignoresSafeArea()
                .onTapGesture(perform: hide)
                .accessibilityLabel(Text("Hide sidebar"))
                .accessibilityAddTraits(.isButton)
            SidebarView(list: $list, hide: hide)
                .sidebarPanel()
                .padding(8)
                .transition(.move(edge: .leading).combined(with: .opacity))
        }
    }
}
