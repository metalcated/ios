import SwiftUI

/// Inbox, Mailboxes (Snoozed is a mailbox) and Calendar, with the app's own Liquid Glass bar
/// over them (`PhoneTabBarView`): the tabs in a pill, and the Spaces and Compose beside it.
/// Compose opens the composer, or a new event on the calendar; it is never a tab of its own.
/// With a sidebar in the bar's place (`PhoneNavigation`), Compose alone is at the foot: the
/// mailboxes slide out from the left (`PhoneSidebarPanel`), from the slim sidebar
/// (`SlimSidebar`) or from a button in each list's bar.
/// The system's `TabView` keeps each tab's page and stack, its bar hidden: that one cannot
/// fold into an icon.
struct MainTabView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var direction
    @Binding var navigation: MailboxNavigation
    /// On the unfolded Duo in portrait, Mailboxes opens as a floating sidebar. The Spaces are
    /// at its foot, one tap away, and it follows a switch with the list it shows, so the bar
    /// has no Space button here.
    var usesFloatingSidebar = false
    /// What an iPhone has in Settings › Appearance › Navigation.
    var phoneNavigation = PhoneNavigation.bottomBar
    @State private var showsSidebar = false
    @State private var phoneSidebar = PhoneSidebar()
    /// Where Mail goes back to from the calendar.
    @State private var mailTab = AppTab.inbox
    @State private var bar = PhoneTabBar()
    /// The bottom safe area (the home indicator's), the keyboard left out.
    @State private var bottomInset: CGFloat = 0
    /// The width inside the safe area: narrower than an iPhone in an iPhone Duo's Split View.
    @State private var width: CGFloat?
    /// The whole window's, safe areas included: wider than any iPhone on the Duo's cover.
    @State private var windowWidth: CGFloat?
    @State private var toastAlignment = ToastAlignment()
    @State private var toastTop: CGFloat?
    /// An open thread with its action bar where the tab bar was shows the toast over it.
    @State private var toastHost = ThreadToastHost()
    /// How many times each tab was tapped while open (`tabReselections`).
    @State private var reselections: [AppTab: Int] = [:]

    var body: some View {
        TabView(selection: $navigation.tab) {
            ForEach(AppTab.allCases) { tab in
                Tab(value: tab) {
                    content(tab)
                        .toolbarVisibility(.hidden, for: .tabBar)
                } label: {
                    Label {
                        Text(tab.title)
                    } icon: { Image(tab.icon.rawValue) }
                }
            }
        }
        .background {
            Color.clear
                .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { bottomInset = $0 }
                .ignoresSafeArea(.keyboard, edges: .bottom)
        }
        .overlay { tabBar }
        .accessibilityHidden(showsSidebar || (phoneSidebar.isOut && hasPhoneSidebar))
        .overlay {
            if showsSidebar {
                FloatingSidebar(list: sidebarList) {
                    withAnimation(.smooth) { showsSidebar = false }
                }
            }
        }
        .overlay { if hasPhoneSidebar { besidePages } }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onWindowSizeChange { windowWidth = $0.width }
        .onAppear {
            if usesFloatingSidebar || hasPhoneSidebar, navigation.tab == .mailboxes, navigation.mailboxPath.isEmpty {
                navigation.tab = .inbox
            }
            if hasPhoneSidebar {
                navigation.putAllInboxesInInbox()
                app.openPhoneSidebar()
                #if DEBUG
                // `-ShowSidebar YES`: the sidebar is out at launch, for screenshots.
                if DemoLaunch.bool("ShowSidebar") { phoneSidebar.show() }
                #endif
            }
        }
        // MARK: The phone's sidebar
        .onChange(of: hasPhoneSidebar) { _, hasSidebar in changedNavigation(hasSidebar: hasSidebar) }
        .onChange(of: app.showsEveryAccount) { _, every in
            if hasPhoneSidebar { app.inboxMergesAccounts = every }
        }
        // With a second account there are All inboxes, and it opens on them, once.
        .onChange(of: app.spaceAccounts.count > 1) { _, several in
            if several, hasPhoneSidebar { app.openPhoneSidebar() }
        }
        // It never waits behind a thread or Search.
        .onChange(of: bar.isListShown) { _, isShown in
            if !isShown { phoneSidebar.hide() }
        }
        .onChange(of: app.isSearching) { _, isSearching in
            if isSearching { phoneSidebar.hide() }
        }
        .onGeometryChange(for: ToastAlignment.self) { proxy in
            .window(leadingInset: proxy.safeAreaInsets.leading, trailingInset: proxy.safeAreaInsets.trailing)
        } action: { toastAlignment = $0 }
        // Another Space shown: a mailbox left open in the one before is not its own. (The
        // sidebar picks the list itself.)
        .onChange(of: app.activeSpace) { before, _ in
            guard !before.isEmpty, !usesFloatingSidebar else { return }
            // With a phone's sidebar, the Space opens on its own Inbox, or All inboxes.
            if hasPhoneSidebar { navigation.tab = .inbox }
            navigation.mailboxPath = []
        }
        // A tapped reminder's event is on the calendar, not under the sidebar.
        .onChange(of: navigation.tab) { before, tab in
            if tab == .calendar {
                showsSidebar = false
                mailTab = before
            }
        }
        // A tapped notification's thread opens in the Inbox (`InboxView` pushes it), also
        // when the tap started the app and the tabs are only now on screen.
        .onChange(of: app.notifiedThread, initial: true) { _, notified in
            if notified != nil {
                navigation.tab = .inbox
                showsSidebar = false
                phoneSidebar.hide()
            }
        }
    }

    // MARK: The phone's sidebar

    private var hasPhoneSidebar: Bool { !usesFloatingSidebar && phoneNavigation.hasSidebar }
    private var hasSlimSidebar: Bool { hasPhoneSidebar && phoneNavigation == .slimSidebar }
    /// The slim sidebar's room beside each list.
    private var slimSidebarRoom: CGFloat { hasSlimSidebar ? SlimSidebar.width : 0 }

    /// The slim sidebar, and the sidebar that slides out from behind it.
    private var besidePages: some View {
        ZStack(alignment: .leading) {
            if phoneSidebar.isPresented {
                PhoneSidebarPanel(
                    sidebar: phoneSidebar, list: phoneSidebarList, start: slimSidebarRoom, screen: width ?? 0,
                    isBesideSlimSidebar: hasSlimSidebar
                )
            }
            // It goes under a thread, and stays beside a list that is selecting, whose rows keep
            // their places. Reduce Motion fades it in place.
            if hasSlimSidebar, bar.isListShown || !reduceMotion {
                slimSidebar
                    .offset(x: bar.isListShown || reduceMotion ? 0 : 2 * SlimSidebar.width * (direction == .rightToLeft ? 1 : -1))
                    .allowsHitTesting(bar.isListShown)
                    .accessibilityHidden(!bar.isListShown)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        // VoiceOver stays in the two while the sidebar is out: hiding the page under them does
        // not reach the lists inside the tabs' controllers.
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(phoneSidebar.isOut ? .isModal : [])
        .bringsSidebarOut(
            phoneSidebar, from: hasSlimSidebar ? SlimSidebar.width : Self.edgeReach,
            isEnabled: navigation.isAtList && bar.isShown
        )
    }

    private var slimSidebar: some View {
        SlimSidebar(
            showsCalendar: navigation.tab == .calendar, isSidebarOut: phoneSidebar.isOut,
            toggleSidebar: { phoneSidebar.toggle() },
            // The sidebar, when out, stays: the mailboxes in it are now this account's.
            pick: { account in
                app.endSelecting()
                showInbox()
                Task { await app.pickInSidebar(account) }
            },
            // Back to what was listed before the calendar; from a mailbox, to the Inbox.
            showMail: {
                phoneSidebar.hide()
                app.endSelecting()
                if navigation.tab == .calendar { navigation.tab = mailTab } else { showInbox() }
            },
            showCalendar: {
                phoneSidebar.hide()
                app.endSelecting()
                if navigation.tab == .calendar { app.showToday() } else { navigation.list = .calendar }
            },
            showSettings: {
                phoneSidebar.hide()
                app.showsSettings = true
            }
        )
    }

    /// The Inbox's list, from its top when it is already shown.
    private func showInbox() {
        if navigation.list == .inbox, navigation.isAtList { reselections[.inbox, default: 0] += 1 }
        navigation.list = .inbox
        navigation.backToList()
    }

    /// All inboxes in it is the Inbox itself, every account's in one.
    private var phoneSidebarList: Binding<ListChoice> {
        Binding {
            navigation.list == .inbox && app.isInboxMerged ? .listing(.allInboxes) : navigation.list
        } set: { list in
            app.endSelecting()
            phoneSidebar.hide()
            switch list {
            case .inbox, .listing(.allInboxes):
                app.inboxMergesAccounts = list != .inbox
                showInbox()
            default:
                navigation.list = list
                navigation.backToList()
            }
        }
    }

    /// Changed in Settings: what the other way left open is not in this one's reach.
    private func changedNavigation(hasSidebar: Bool) {
        guard !usesFloatingSidebar else { return }
        phoneSidebar.hide()
        app.endSelecting()
        navigation = MailboxNavigation()
        if hasSidebar { app.openPhoneSidebarFromTabs() } else { app.inboxMergesAccounts = true }
    }

    /// How near the screen's edge a swipe brings the sidebar out, without the slim one.
    private static let edgeReach: CGFloat = 24

    // MARK: The bar

    /// Over every page, at the height the system's bar floats, the keyboard passing over it.
    private var tabBar: some View {
        // Alone, the tabs are centred on the window (the Duo's cover), as their toast is.
        let alignment = showsSpaces || hasPhoneSidebar ? ToastAlignment() : toastAlignment
        return ZStack(alignment: .bottom) {
            // Reduce Motion fades it in place.
            if bar.isShown || !reduceMotion {
                Group {
                    if hasPhoneSidebar {
                        ComposeButton(
                            size: TabBarGeometry.height, glyphSize: TabBarGeometry.composeIconSize,
                            writesEvent: navigation.tab == .calendar, action: compose
                        )
                        // Its icon grows only as far as the bar's.
                        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    } else {
                        PhoneTabBarView(
                            bar: bar, tab: navigation.tab, showsSpaces: showsSpaces, isIconOnly: isIconOnly,
                            choose: choose, compose: compose
                        )
                    }
                }
                .padding(.horizontal, TabBarGeometry.margin)
                .padding(.leading, alignment.leading)
                .padding(.trailing, alignment.trailing)
                .padding(.bottom, TabBarGeometry.bottomGap)
                // Past the edge, its shadow included.
                .offset(y: bar.isShown || reduceMotion ? 0 : TabBarGeometry.height + 2 * TabBarGeometry.bottomGap)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .ignoresSafeArea(edges: .bottom)
        .allowsHitTesting(bar.isShown)
        .accessibilityHidden(!bar.isShown)
    }

    /// A new message, or a new event on the calendar.
    private func compose() {
        Task { await navigation.tab == .calendar ? app.startEvent() : app.compose() }
    }

    private var showsSpaces: Bool { app.hasSpaces && !usesFloatingSidebar }

    private func choose(_ tab: AppTab) {
        if usesFloatingSidebar, tab == .mailboxes {
            withAnimation(.smooth) { showsSidebar = true }
            return
        }
        // The open tab tapped again: back to its first page, or up to the top.
        if navigation.tab == tab { reselections[tab, default: 0] += 1 }
        if usesFloatingSidebar, tab == .calendar {
            navigation.list = .calendar
        } else if usesFloatingSidebar {
            app.showsEveryAccount = false
            navigation.list = .inbox
        } else {
            navigation.tab = tab
        }
    }

    /// Picking any sidebar row (including the current one) dismisses the floating panel.
    private var sidebarList: Binding<ListChoice> {
        Binding {
            navigation.list
        } set: { list in
            app.endSelecting()
            if list == .inbox { app.inboxMergesAccounts = false }
            withAnimation(.smooth) {
                navigation.list = list
                navigation.readerThread = nil
                showsSidebar = false
            }
        }
    }

    private func content(_ tab: AppTab) -> some View {
        Group {
            switch tab {
            case .inbox: InboxView(path: $navigation.inboxPages, reservesHeaderSpace: usesFloatingSidebar)
            case .mailboxes:
                if usesFloatingSidebar || hasPhoneSidebar {
                    if let key = navigation.mailbox {
                        MailboxListView(
                            key: key, portraitPath: $navigation.mailboxPages, reservesHeaderSpace: usesFloatingSidebar,
                            onPortraitAccountSelected: { navigation.list = .inbox }
                        )
                        .id(key)
                    } else if let scheduled = navigation.scheduled {
                        NavigationStack { ScheduledView(list: scheduled).showsSidebarInBar() }
                            .besideSlimSidebar()
                            .id(scheduled)
                    } else if navigation.showsTemplates {
                        NavigationStack { TemplatesView().showsSidebarInBar() }
                            .besideSlimSidebar()
                    } else {
                        Color.bgList.ignoresSafeArea()
                    }
                } else {
                    MailboxesView(path: $navigation.mailboxPath)
                }
            case .calendar:
                CalendarView(leading: hasPhoneSidebar && !hasSlimSidebar ? showSidebar : nil)
                    .besideSlimSidebar()
            }
        }
        // MARK: Sending
        // Notices (sending, undo) sit just above the tab bar, which the safe area here does not
        // count: each page keeps that room itself (`clearsTabBar`).
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                // MARK: First sync
                // Where the toast sits, while none is up; an open thread has mail, so not
                // over its bar.
                if app.windowToast == nil, !toastHost.isShown {
                    FirstSyncNotice(key: app.inboxKey)
                }
                // A thread shows it over its action bar instead (`ThreadToastHost`).
                if let toast = app.windowToast, !toastHost.isShown {
                    ToastView(toast: toast) { action in
                        Task { await app.run(action) }
                    }
                    // Centred on the window (the Duo's cover), only here: the toasts over a
                    // thread's or a selection's bar stay centred on that bar.
                    .environment(\.toastAlignment, toastAlignment)
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { toastTop = $0 }
                    .id(toast.id)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding(.leading, slimSidebarRoom)
            .offset(y: -tabBarRoom)
        }
        .animation(.smooth(duration: 0.25), value: app.windowToast)
        .environment(\.threadToastHost, toastHost)
        .environment(\.inboxZeroToastTop, app.windowToast == nil || toastHost.isShown ? nil : toastTop)
        .environment(\.phoneTabBar, bar)
        .environment(\.tabBarRoom, tabBarRoom)
        .foldsSpacesOnTap(bar)
        // Narrower than any iPhone: the Inbox's row and the thread's actions take less room.
        .environment(\.inboxHeaderIsNarrow, isNarrow)
        .environment(\.inboxHeaderTitleLeads, isIconOnly)
        // The iPhone Duo's cover (wider than any iPhone): a bare Inbox zero.
        .environment(\.inboxZeroIsBare, (windowWidth ?? 0) > Self.widestPhone)
        .environment(\.threadActionsAreCompact, isNarrow)
        .environment(\.threadActionsMatchTabBarHeight, usesFloatingSidebar)
        .environment(\.tabReselections, reselections[tab] ?? 0)
        .environment(\.phoneSidebar, hasPhoneSidebar ? phoneSidebar : nil)
        .environment(\.slimSidebarRoom, slimSidebarRoom)
        // The tabs' Inbox is every account's; a sidebar's, what is picked in it.
        .onAppear {
            if !usesFloatingSidebar, !hasPhoneSidebar { app.inboxMergesAccounts = true }
        }
    }

    private var showSidebar: ListColumn.SidebarButton {
        ListColumn.SidebarButton(label: "Show sidebar", leadingInset: FloatingChrome.margin) { phoneSidebar.show() }
    }

    /// As wide as an iPhone (or not measured yet).
    private var isPhoneWidth: Bool {
        guard let windowWidth else { return true }
        return windowWidth >= FloatingChrome.narrowWidth && windowWidth <= Self.widestPhone
    }

    /// What the bar covers of the pages, over the safe area.
    private var tabBarRoom: CGFloat { TabBarGeometry.room(safeArea: bottomInset) }

    private var isNarrow: Bool {
        (width ?? .infinity) < FloatingChrome.narrowWidth
    }

    /// The tab bar's items lose their names (Figma: Duo/Tab Bar · Compact, a 309 pt Split
    /// View half).
    private var isIconOnly: Bool {
        (width ?? .infinity) < Self.iconOnlyWidth
    }

    private static let iconOnlyWidth: CGFloat = 340
    private static let widestPhone = DuoPosture.widestPhoneWidth
}

/// Whether an open thread, or a list's selection bar, shows the tabs' toast over its
/// action bar where the tab bar was (the toast would sit on the bar otherwise).
@Observable
final class ThreadToastHost {
    fileprivate(set) var isShown = false
    /// The thread (or list) showing it, so one left late never takes it from the next one.
    @ObservationIgnored private var owner: AnyHashable?

    func show(by owner: some Hashable) {
        self.owner = AnyHashable(owner)
        if !isShown { isShown = true }
    }

    func leave(by owner: some Hashable) {
        guard self.owner == AnyHashable(owner) else { return }
        self.owner = nil
        isShown = false
    }
}

extension EnvironmentValues {
    /// Where an open thread takes over the tabs' toast (`ThreadToastHost`); nil outside the
    /// tabs.
    @Entry var threadToastHost: ThreadToastHost?
    /// Counts taps on the tab already open: its stack goes back to its first page, or that
    /// page scrolls up to the top, as Apple's apps do.
    @Entry var tabReselections = 0
}
