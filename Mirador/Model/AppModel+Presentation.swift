import Foundation

/// Where adding an account starts: the providers (09 · Add account), another address
/// straight away (10 · IMAP setup, from Welcome), Gmail with an app password (Welcome's
/// Google button while Google's sign-in is closed to new accounts), or the code a computer
/// shows (`ComputerScan`).
nonisolated enum AddAccountStart: Identifiable, Hashable, Sendable {
    case providers, otherAddress, gmail, computer

    var id: Self { self }
}

/// What the root view presents for the model: the add-account sheet and alerts.
extension AppModel {
    /// The alert, while it is up. Dismissing it clears it.
    var showsAlert: Bool {
        get { alert != nil }
        set { if !newValue { alert = nil } }
    }

    /// The alert, shown by the root view when no sheet covers it (the sheet shows its own).
    var showsRootAlert: Bool {
        get { alert != nil && addingAccount == nil && !showsSettings && !showsCalendarSheet }
        set { if !newValue { alert = nil } }
    }

    /// The notice that a calendar's server would not take changes made here, while nothing else
    /// is up. Read, it goes (`refusedChangesSeen`).
    var showsRefusedChanges: Bool {
        phase == .signedIn && calendar.list?.refused.isEmpty == false && calendar.sheet == nil && alert == nil
            && composer == nil && addingAccount == nil && !showsSettings && !isSearching && !isAskingForNotifications
    }

    /// Whether the window can say that a newer Mirador is there: the mail is in front, with
    /// nothing over it and no other toast or first-sync card in its place.
    var canTellOfUpdate: Bool {
        phase == .signedIn && toast == nil && firstSync(for: inboxKey) == nil && alert == nil && composer == nil
            && addingAccount == nil && !showsSettings && !isSearching && !isAskingForNotifications
    }

    /// The toast Settings shows over its pages: only what its filters say, and what a paired
    /// computer sent. Any other (Undo send) stays in the window, where its action can open what
    /// it needs to.
    var settingsToast: Toast? {
        guard showsSettings, let toast, toast.isAboutFilters || toast.isFromComputer else { return nil }
        return toast
    }

    /// The toast the window shows: the one up, unless Settings has it.
    var windowToast: Toast? { settingsToast == nil ? toast : nil }
}

extension MailError {
    /// The alert's title.
    var title: String {
        switch self {
        case .signedOut, .needsAppPassword: String(localized: "Signed out")
        case .notConfigured: String(localized: "Sign-in isn’t set up")
        case .offline: String(localized: "You’re offline")
        default: String(localized: "That didn’t work")
        }
    }
}
