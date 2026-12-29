import SwiftUI

/// The phone's sidebar, as state: whether it is out, and how far while it slides or a finger
/// moves it (`PhoneSidebarPanel` draws it).
@Observable
final class PhoneSidebar {
    /// Out, or on its way there.
    private(set) var isOut = false
    /// 0 put away, 1 out.
    private(set) var progress: CGFloat = 0
    /// On screen: from before it comes out until it has gone.
    private(set) var isPresented = false
    /// How far it slides, once laid out.
    @ObservationIgnored var distance: CGFloat = 1
    /// Where the finger took it from.
    @ObservationIgnored private var held: CGFloat?

    func show() { settle(out: true) }
    func hide() { settle(out: false) }
    func toggle() { settle(out: !isOut) }

    /// The panel is on screen, still away: from here it slides, unless a finger has it.
    func appeared() {
        if held == nil { settle(out: isOut) }
    }

    /// A finger has moved `x` points since it came down, out when positive.
    func drag(by x: CGFloat) {
        let from = held ?? progress
        held = from
        isPresented = true
        progress = min(1, max(0, from + x / max(distance, 1)))
    }

    /// The finger lifted at `velocity` points a second, out when positive.
    func drop(velocity: CGFloat) {
        guard held != nil else { return }
        held = nil
        settle(out: Self.settlesOut(at: progress, velocity: velocity / max(distance, 1)))
    }

    /// Whether a sidebar let go at `progress`, moving at `velocity` sidebars a second, ends
    /// out: the way it was thrown, else the nearer.
    static func settlesOut(at progress: CGFloat, velocity: CGFloat) -> Bool {
        if abs(velocity) > fling { return velocity > 0 }
        return progress > 0.5
    }

    /// A quicker swipe than this goes its own way wherever the sidebar is.
    private static let fling: CGFloat = 1.2

    private func settle(out: Bool) {
        held = nil
        if isOut != out { isOut = out }
        // First laid out where it comes from (`appeared`).
        if out, !isPresented {
            isPresented = true
            return
        }
        guard isPresented else { return }
        withAnimation(Self.animation, completionCriteria: .logicallyComplete) {
            progress = out ? 1 : 0
        } completion: { [weak self] in
            guard let self, !isOut, held == nil, progress == 0 else { return }
            isPresented = false
        }
    }

    /// Without a bounce, past which the page would show beside it.
    private static let animation = Animation.smooth(duration: 0.3)
}

extension EnvironmentValues {
    /// The phone's sidebar, for the pages it has in place of the tabs; nil with the bottom bar
    /// and on the wider layouts.
    @Entry var phoneSidebar: PhoneSidebar?
    /// What the slim sidebar covers of a page's leading side; 0 without it.
    @Entry var slimSidebarRoom: CGFloat = 0
}

extension View {
    /// A page beside the slim sidebar, which stays while the page is up. A thread has the whole
    /// screen, and goes without.
    func besideSlimSidebar() -> some View {
        modifier(SlimSidebarRoom())
    }
}

private struct SlimSidebarRoom: ViewModifier {
    @Environment(\.slimSidebarRoom) private var room

    func body(content: Content) -> some View {
        content
            .padding(.leading, room)
            // Where the slim sidebar was, as it slides away under a thread.
            .background { if room > 0 { Color.bgList.ignoresSafeArea() } }
    }
}

extension View {
    /// The button that shows a phone's sidebar, in the system bar of a page without the Inbox's
    /// row; none beside the slim sidebar, which has it.
    func showsSidebarInBar() -> some View {
        modifier(SidebarInBar())
    }
}

private struct SidebarInBar: ViewModifier {
    @Environment(\.phoneSidebar) private var sidebar
    @Environment(\.slimSidebarRoom) private var room

    func body(content: Content) -> some View {
        content.toolbar {
            if let sidebar, room == 0 {
                ToolbarItem(placement: .topBarLeading) {
                    Button { sidebar.show() } label: {
                        Label { Text("Show sidebar") } icon: { Icon(.sidebar) }
                    }
                }
            }
        }
    }
}

/// The same on the Inbox's row, whose glass it sits on.
struct ShowSidebarButton: View {
    let sidebar: PhoneSidebar

    var body: some View {
        Button { sidebar.show() } label: { ChromeIcon(icon: .sidebar) }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Show sidebar"))
    }
}
