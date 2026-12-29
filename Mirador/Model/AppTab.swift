import Foundation

/// The tab bar's tabs.
nonisolated enum AppTab: CaseIterable, Identifiable {
    case inbox, mailboxes, calendar

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .inbox: "Inbox"
        case .mailboxes: "Mailboxes"
        case .calendar: "Calendar"
        }
    }

    var icon: MiradorIcon {
        switch self {
        case .inbox: .inbox
        case .mailboxes: .sidebar
        case .calendar: .calendar
        }
    }
}
