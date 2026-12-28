import SwiftUI
import UIKit

extension View {
    /// A swipe from the screen's leading edge brings the phone's sidebar out, from `reach`
    /// points of it (the slim sidebar's whole width), before a row or a scroll under it takes
    /// the finger. Off while something else has that swipe: Back, over a list.
    func bringsSidebarOut(_ sidebar: PhoneSidebar, from reach: CGFloat, isEnabled: Bool) -> some View {
        background { SidebarEdgeSwipe(sidebar: sidebar, reach: reach, isEnabled: isEnabled) }
    }
}

/// Puts the pan on the window's root view, under which every page is: a gesture of SwiftUI's
/// loses to the lists' own inside the tabs' controllers. Search, Settings and Compose are
/// sheets, beside that view, and never have it.
private struct SidebarEdgeSwipe: UIViewRepresentable {
    let sidebar: PhoneSidebar
    let reach: CGFloat
    let isEnabled: Bool

    func makeUIView(context: Context) -> Anchor { Anchor() }

    func updateUIView(_ anchor: Anchor, context: Context) {
        anchor.swipe.sidebar = sidebar
        anchor.swipe.reach = reach
        anchor.pan.isEnabled = isEnabled
    }

    static func dismantleUIView(_ anchor: Anchor, coordinator: ()) {
        anchor.pan.view?.removeGestureRecognizer(anchor.pan)
    }

    final class Anchor: UIView {
        let swipe = Swipe()
        private(set) lazy var pan: UIPanGestureRecognizer = {
            let pan = UIPanGestureRecognizer(target: swipe, action: #selector(Swipe.moved))
            pan.maximumNumberOfTouches = 1
            pan.delegate = swipe
            return pan
        }()

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("Made in code") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            pan.view?.removeGestureRecognizer(pan)
            window?.rootViewController?.view.addGestureRecognizer(pan)
        }
    }

    final class Swipe: NSObject, UIGestureRecognizerDelegate {
        weak var sidebar: PhoneSidebar?
        var reach: CGFloat = 0

        @objc func moved(_ pan: UIPanGestureRecognizer) {
            guard let sidebar else { return }
            SidewaysPan.move(sidebar, with: pan, isRightToLeft: isRightToLeft(pan))
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let view = recognizer.view, sidebar?.isOut == false else { return false }
            let x = touch.location(in: view).x
            return (isRightToLeft(recognizer) ? view.bounds.width - x : x) <= reach
        }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let speed = pan.velocity(in: pan.view)
            let outward = isRightToLeft(pan) ? -speed.x : speed.x
            return outward > 1.5 * abs(speed.y)
        }

        /// A row's swipe and the list's scroll wait until this one says no.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer
        }

        private func isRightToLeft(_ recognizer: UIGestureRecognizer) -> Bool {
            recognizer.view?.effectiveUserInterfaceLayoutDirection == .rightToLeft
        }
    }
}
