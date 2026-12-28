import SwiftUI

/// How a phone gets around its mailboxes, accounts and calendar (Settings › Appearance ›
/// Navigation), as Android's. Kept on this iPhone. The iPad's and the unfolded iPhone Duo's
/// layouts are their own.
nonisolated enum PhoneNavigation: String, CaseIterable, Identifiable, Sendable {
    /// The Mac's slim sidebar at the left: accounts, mail and the calendar as icons. The
    /// sidebar slides out beside it.
    case slimSidebar = "slim-sidebar"
    /// The sidebar alone, out only while a mailbox is picked.
    case sidebar
    /// The tabs at the bottom: Inbox, Mailboxes and Calendar.
    case bottomBar = "bottom-bar"

    var id: Self { self }

    /// The `@AppStorage` key.
    static let key = "PhoneNavigation"
    static let byDefault = PhoneNavigation.slimSidebar
    /// The `@AppStorage` key of Accounts in the sidebar: they are listed there too while the
    /// slim sidebar beside it has them, as on the Mac.
    static let accountsKey = "SidebarAccounts"
    static let accountsByDefault = true
    /// Whether the phone's sidebar was in use before with several accounts
    /// (`AppModel.openPhoneSidebar`).
    static let openedKey = "sidebar.opened"

    /// Whether the mailboxes are in a sidebar, not in a tab.
    var hasSidebar: Bool { self != .bottomBar }

    /// Whether Settings offers it: on every iPhone, and in an iPad's window as narrow as one.
    static func isOffered(window: CGSize, isPhone: Bool) -> Bool {
        isPhone || AppLayout(width: window.width) == .compact
    }
}

extension EnvironmentValues {
    /// Settings has the choice (`PhoneNavigation.isOffered`).
    @Entry var offersPhoneNavigation = false
}
