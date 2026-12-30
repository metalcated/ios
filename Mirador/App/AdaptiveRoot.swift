import SwiftUI
import UIKit

/// The signed-in app, laid out for the window's width (`AppLayout`): a sidebar or the tabs on an
/// iPhone (`PhoneNavigation`), the full-width mailbox or reader on an upright iPhone Duo, and the
/// split layouts on wider windows.
struct AdaptiveRoot: View {
    @Environment(AppModel.self) private var app
    @State private var window: Window?
    @AppStorage(PhoneNavigation.key) private var phoneNavigation = PhoneNavigation.byDefault
    /// Search's toasts, shown over a thread opened from it (the tabs' host is under the sheet).
    @State private var searchToasts = ThreadToastHost()
    @State private var navigation = MailboxNavigation(
        tab: DemoLaunch.string("Tab") == "mailboxes" ? .mailboxes : DemoLaunch.string("Tab") == "calendar" ? .calendar : .inbox,
        inboxThread: DemoLaunch.string("Open").map { MailThread.ID(account: SampleData.work.id, thread: $0) }
    )

    var body: some View {
        @Bindable var app = app
        Group {
            if let window {
                switch AppLayout(width: window.width) {
                case .compact: MainTabView(navigation: $navigation, phoneNavigation: phoneNavigation)
                case .duo:
                    if DuoPosture.usesSinglePanePortrait(window: window.size, isPhone: UIDevice.current.userInterfaceIdiom == .phone) {
                        MainTabView(navigation: $navigation, usesFloatingSidebar: true)
                            .environment(\.horizontalSizeClass, .compact)
                    } else {
                        DuoSplitView(navigation: $navigation)
                    }
                case .regular: RegularSplitView(navigation: $navigation)
                }
            } else {
                Color.bgList.ignoresSafeArea()
            }
        }
        // A reminder tapped, or an invitation's event opened: the calendar comes in front, in
        // whichever layout is on screen.
        .onChange(of: app.calendar.isAskedFor, initial: true) { _, isAskedFor in
            guard isAskedFor else { return }
            navigation.list = .calendar
            app.calendar.isAskedFor = false
        }
        .tellsOfUpdate()
        // Search is an app-wide action, even with an empty inbox or when the layout changes.
        // Its own toast host: a thread opened from it shows the toast (Undo send) over its
        // action bar, as one opened in the tabs does (`ThreadToastHost`).
        .sheet(isPresented: $app.isSearching) {
            SearchView()
                .environment(\.threadToastHost, searchToasts)
                .environment(\.threadActionsAreCompact, (window?.width ?? .infinity) < FloatingChrome.narrowWidth)
        }
        .environment(\.usesDuoSideReaderToolbar, window.map {
            DuoPosture.usesVerticalReaderToolbar(
                window: CGSize(width: $0.width, height: $0.height), sideInset: $0.sideInset,
                isPhone: UIDevice.current.userInterfaceIdiom == .phone
            )
        } ?? false)
        .environment(\.showsDuoInboxListActions, window.map {
            DuoPosture.isUnfoldedPhone(
                window: CGSize(width: $0.width, height: $0.height),
                isPhone: UIDevice.current.userInterfaceIdiom == .phone
            )
        } ?? false)
        // The Duo can put its status indicators beside the content, leaving no top inset.
        // The Duo's tab and navigation stacks can lay their bars at the window's top
        // despite added safe-area padding. Reserve real layout space for the missing inset.
        .padding(.top, max(0, FloatingChrome.margin - (window?.topInset ?? FloatingChrome.margin)))
        .background(Color.bgList.ignoresSafeArea())
        .onGeometryChange(for: Window.self) { proxy in
            Window(
                width: proxy.size.width + proxy.safeAreaInsets.leading + proxy.safeAreaInsets.trailing,
                height: proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom,
                sideInset: max(proxy.safeAreaInsets.leading, proxy.safeAreaInsets.trailing),
                topInset: proxy.safeAreaInsets.top
            )
        } action: { measured in
            // On the first regular-width layout, restore the account scope as before.
            if window == nil {
                let portrait = DuoPosture.usesSinglePanePortrait(window: measured.size, isPhone: UIDevice.current.userInterfaceIdiom == .phone)
                if (AppLayout(width: measured.width) == .regular || portrait), app.showsEveryAccount {
                    navigation.list = .listing(.allInboxes)
                } else if portrait {
                    app.inboxMergesAccounts = true
                }
            }
            // Wider than the phone's sidebar is for: All inboxes is a list of its own there.
            if let window, AppLayout(width: window.width) == .compact, AppLayout(width: measured.width) != .compact,
               phoneNavigation.hasSidebar, app.isInboxMerged {
                navigation.takeAllInboxesFromInbox()
            }
            window = measured
        }
    }

    private nonisolated struct Window: Equatable, Sendable {
        let width: CGFloat
        let height: CGFloat
        let sideInset: CGFloat
        let topInset: CGFloat
        var size: CGSize { CGSize(width: width, height: height) }
    }
}
