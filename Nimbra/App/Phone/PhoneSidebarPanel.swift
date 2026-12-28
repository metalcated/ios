import SwiftUI

/// The phone's sidebar over the page: the iPad's panel over a scrim, out from `start`, the slim
/// sidebar's side of it or the screen's edge. It goes with a tap or a swipe beside it.
struct PhoneSidebarPanel: View {
    let sidebar: PhoneSidebar
    @Binding var list: ListChoice
    let start: CGFloat
    /// The window's width.
    let screen: CGFloat
    /// The slim sidebar has the button, the calendar and Settings, and the accounts.
    let isBesideSlimSidebar: Bool
    @AppStorage(PhoneNavigation.accountsKey) private var listsAccounts = PhoneNavigation.accountsByDefault
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var direction
    @Environment(AppModel.self) private var app

    /// Around the panel, as on the iPad.
    static let inset: CGFloat = 8
    /// What still shows of the page beside it, to tap.
    private static let pageBeside: CGFloat = 40

    /// The iPad's width, less where the page would not show beside it.
    static func width(screen: CGFloat, start: CGFloat) -> CGFloat {
        max(0, min(RegularColumnWidths.sidebarWidth, screen - start - inset - pageBeside))
    }

    var body: some View {
        let width = Self.width(screen: screen, start: start)
        let distance = width + Self.inset
        ZStack(alignment: .topLeading) {
            // Under the slim sidebar too, for the status bar over it.
            Color.scrim
                .ignoresSafeArea()
                .opacity(sidebar.progress)
                .onTapGesture { sidebar.hide() }
                .accessibilityLabel(Text("Hide sidebar"))
                .accessibilityAddTraits(.isButton)
                .gesture(swipe(isEnabled: true))
            SidebarView(
                list: $list,
                hide: isBesideSlimSidebar ? nil : { sidebar.hide() },
                listsAccounts: !isBesideSlimSidebar || listsAccounts,
                listsCalendar: !isBesideSlimSidebar,
                listsSettings: !isBesideSlimSidebar,
                followsSpaces: false
            )
            .sidebarPanel(width: width, isSolid: true)
            // Where a sideways swipe steps the Spaces, it is theirs.
            .gesture(swipe(isEnabled: !app.hasSpaces))
            .padding(.leading, start + Self.inset)
            .padding(.vertical, Self.inset)
            // An offset is never mirrored: right to left, it comes from the right.
            .offset(x: reduceMotion ? 0 : (sidebar.progress - 1) * distance * (direction == .rightToLeft ? -1 : 1))
            .opacity(reduceMotion ? sidebar.progress : 1)
        }
        .allowsHitTesting(sidebar.isOut)
        .accessibilityHidden(!sidebar.isOut)
        .accessibilityAction(.escape) { sidebar.hide() }
        .onChange(of: distance, initial: true) { _, distance in sidebar.distance = distance }
        .onAppear { sidebar.appeared() }
    }

    private func swipe(isEnabled: Bool) -> SidebarSwipe {
        SidebarSwipe(sidebar: sidebar, isEnabled: isEnabled, isRightToLeft: direction == .rightToLeft)
    }
}

/// A sideways swipe on the sidebar, or beside it, that puts it away. UIKit's pan: a scroll of
/// the mailboxes stays theirs.
private struct SidebarSwipe: UIGestureRecognizerRepresentable {
    let sidebar: PhoneSidebar
    let isEnabled: Bool
    let isRightToLeft: Bool

    func makeCoordinator(converter: CoordinateSpaceConverter) -> SidewaysPan { SidewaysPan() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        pan.isEnabled = isEnabled
        return pan
    }

    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) {
        pan.isEnabled = isEnabled
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        SidewaysPan.move(sidebar, with: pan, isRightToLeft: isRightToLeft)
    }
}

/// Lets a pan start only sideways, and moves the sidebar with it.
final class SidewaysPan: NSObject, UIGestureRecognizerDelegate {
    func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
        let speed = pan.velocity(in: pan.view)
        return abs(speed.x) > 1.5 * abs(speed.y)
    }

    static func move(_ sidebar: PhoneSidebar, with pan: UIPanGestureRecognizer, isRightToLeft: Bool) {
        let way: CGFloat = isRightToLeft ? -1 : 1
        switch pan.state {
        case .began, .changed: sidebar.drag(by: way * pan.translation(in: pan.view).x)
        case .ended: sidebar.drop(velocity: way * pan.velocity(in: pan.view).x)
        case .cancelled, .failed: sidebar.drop(velocity: 0)
        default: break
        }
    }
}
