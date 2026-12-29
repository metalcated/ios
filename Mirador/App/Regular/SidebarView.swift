import MiradorCore
import SwiftUI

/// The kit's iPad/Sidebar, without its title: Search with the button that hides it, the accounts
/// (All inboxes first), the account's Split Inbox and mailboxes (or, with All inboxes, every
/// account's), its labels, and Settings at the foot. Picking one shows it in the list. A phone's
/// slim sidebar beside it has the button, the calendar and Settings, so it goes without, and it
/// lists the accounts as Settings says.
struct SidebarView: View {
    @Binding var list: ListChoice
    /// Hides the sidebar; nil where the slim sidebar's button does.
    let hide: (() -> Void)?
    var listsAccounts = true
    var listsCalendar = true
    var listsSettings = true
    /// Picks the list itself as another Space is shown.
    var followsSpaces = true
    @Environment(AppModel.self) private var app
    @State private var labelEdit: LabelEdit?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            // The list runs down to Settings' line, and scrolls its last row clear of it.
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        // MARK: Spaces: a Space with no account offers to add or move one.
                        if app.isInEmptySpace, let space = app.shownSpace {
                            EmptySpaceView(space: space)
                                .padding(.top, 8)
                            templates
                            if listsCalendar { calendar }
                        } else {
                            if listsAccounts { accounts }
                            templates
                            if listsCalendar { calendar }
                            if app.showsEveryAccount {
                                everyAccount
                            } else if let account = app.account {
                                // What is selected takes the account's colour, as on the Mac.
                                sections(of: account)
                                    .environment(\.accountTint, account.tint)
                            }
                        }
                    }
                }
                .contentMargins(.bottom, 8, for: .scrollContent)
                .scrollIndicators(.hidden)
                .scrollEdgeEffectStyle(.soft, for: .all)
                // MARK: Spaces: a sideways swipe steps, as on the phone's Mailboxes; the switcher,
                // as at the bottom of the Mac's sidebar.
                .stepsSpaces()
                SpaceSwitcher()
                    .padding(.top, 8)
                if listsSettings { footer }
            }
        }
        .padding(12)
        .frame(maxHeight: .infinity, alignment: .top)
        .toolbar(.hidden, for: .navigationBar)
        .task { await app.loadTemplates() }
        .task(id: app.accountID) {
            guard let id = app.accountID else { return }
            await app.showMailboxes(id)
        }
        .task(id: app.showsEveryAccount) {
            guard app.showsEveryAccount else { return }
            for account in app.spaceAccounts where account.id != app.accountID {
                await app.showMailboxes(account.id)
            }
        }
        .labelEditing($labelEdit)
        // Another Space shown: its All inboxes, or its account's inbox, where it opened.
        .onChange(of: app.activeSpace) {
            guard followsSpaces else { return }
            list = app.showsEveryAccount ? .listing(.allInboxes) : .inbox
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            SidebarSearchField { app.isSearching = true }
            if let hide { GlassIconButton(icon: .sidebar, label: "Hide sidebar", action: hide) }
        }
    }

    private var footer: some View {
        SidebarRow(icon: .settings, title: Text("Settings")) { app.showsSettings = true }
            .padding(.top, 8)
            .overlay(alignment: .top) { Rectangle().fill(Color.borderSubtle).frame(height: 1) }
    }

    // MARK: Accounts

    @ViewBuilder
    private var accounts: some View {
        if let space = app.shownSpace {
            header("ACCOUNTS · \(space.name.uppercased())")
        } else {
            header("ACCOUNTS")
        }
        if app.spaceAccounts.count > 1 {
            SidebarRow(
                icon: .mail, title: Text("All inboxes"), count: app.allInboxesUnread,
                isSelected: list == .listing(.allInboxes)
            ) {
                app.showsEveryAccount = true
                list = .listing(.allInboxes)
            }
        }
        ForEach(app.spaceAccounts) { account in
            // The account shown is picked too, unless every account's are (All inboxes). Its
            // nickname or full address, cut short with "…" when the sidebar is too narrow
            // for it, and its colour for the selection, as the Mac's sidebar.
            SidebarRow(
                title: Text(verbatim: account.nickname.isEmpty ? account.email : account.nickname), count: app.inboxUnread(account.id),
                isSelected: !app.showsEveryAccount && account.id == app.accountID
            ) {
                app.showsEveryAccount = false
                list = .inbox
                Task {
                    await app.selectAccount(account.id)
                    await app.selectSplit(nil)
                }
            } leading: {
                AccountAvatar(account: account, size: 24, initialsSize: 9)
            }
            .environment(\.accountTint, account.tint)
        }
    }

    // MARK: Templates

    /// The mail templates, apart from the accounts: all of them use the same.
    private var templates: some View {
        SidebarRow(icon: .fileText, title: Text("Templates"), count: app.templates.count, isSelected: list == .templates) {
            list = .templates
        }
        .padding(.top, 8)
    }

    // MARK: Calendar

    /// Every calendar's events, whichever account is shown.
    private var calendar: some View {
        SidebarRow(icon: .calendar, title: Text("Calendar"), isSelected: list == .calendar) {
            list = .calendar
        }
    }

    // MARK: Every account

    @ViewBuilder
    private var everyAccount: some View {
        if let space = app.shownSpace {
            header("MAILBOX · \(space.name.uppercased())")
        } else {
            header("MAILBOX · EVERY ACCOUNT")
        }
        ForEach(app.everyAccountMailboxes, id: \.self) { mailbox in
            row(mailbox, key: .every(mailbox), count: app.everyCount(mailbox))
            if mailbox == .snoozed { scheduled(.every) }
        }
    }

    // MARK: The account shown

    @ViewBuilder
    private func sections(of account: Account) -> some View {
        let name = account.name.uppercased()
        let nodes = LabelTree.nodes(app.labels(account.id), inbox: app.inboxFolders[account.id])
        let inside = nodes.filter(\.inInbox)
        let labels = nodes.filter { !$0.inInbox }
        // Focused and Other are over the list, and the inbox is one row.
        if app.hasSplitInbox(account.id), !app.isInboxHalved {
            header("INBOX CATEGORIES · \(name)")
            wholeInbox(of: account, holding: inside)
            ForEach(app.splits(account.id)) { category in
                inbox(category, icon: category.icon, title: Text(category.title))
            }
            header("MAILBOX · \(name)")
        } else {
            header("MAILBOX · \(name)")
            wholeInbox(of: account, holding: inside)
        }
        // An inbox that is not divided is listed there too, and has its row above.
        ForEach(app.mailboxes(account.id, in: .mailboxes).filter { $0.mailbox != .inbox }, id: \.mailbox) { entry in
            row(entry.mailbox, key: ListingKey(account: account.id, mailbox: entry.mailbox), count: app.count(entry.mailbox, in: account.id))
            if entry.mailbox == .snoozed { scheduled(ScheduledList(account: account.id)) }
        }
        if !labels.isEmpty {
            // An IMAP or Microsoft account has folders, as the Mac calls them; Gmail and JMAP labels.
            header(account.kind.hasLabels ? "LABELS · \(name)" : "FOLDERS · \(name)")
            ForEach(labels) { row($0, of: account) }
        }
        ForEach(app.sharedMailboxes(account.id)) { mailbox in
            header("SHARED · \(mailbox.name.uppercased())")
            ForEach(mailbox.places) { folder in
                let key = ListingKey(account: account.id, mailbox: .label(id: folder.id))
                SidebarRow(
                    icon: folder.role?.icon ?? .tag, title: Text(verbatim: folder.title), count: app.count(folder, in: account.id),
                    isSelected: list == .listing(key)
                ) {
                    list = .listing(key)
                }
            }
            ForEach(mailbox.folders) { node in
                let key = ListingKey(account: account.id, mailbox: .label(id: node.id))
                SidebarRow(
                    title: Text(verbatim: node.own), count: app.count(.label(id: node.id), in: account.id),
                    isSelected: list == .listing(key)
                ) {
                    list = .listing(key)
                } leading: {
                    Icon(.tag).foregroundStyle(node.tint)
                        .padding(.leading, 22 * CGFloat(node.depth))
                }
            }
        }
    }

    /// The inbox, with a menu to make a folder inside it where its server takes them, then
    /// those there.
    @ViewBuilder
    private func wholeInbox(of account: Account, holding inside: [LabelTree.Node]) -> some View {
        inbox(nil, icon: .inbox, title: Text("Inbox"))
            .contextMenu {
                if let folder = app.inboxFolders[account.id] {
                    Button { labelEdit = .new(account: account.id, thread: nil, inside: folder) } label: {
                        account.kind.hasLabels ? Text("New label inside…") : Text("New folder inside…")
                    }
                }
            }
        ForEach(inside) { row($0, of: account) }
    }

    /// One of the account's own labels in the tree, with its menu.
    private func row(_ node: LabelTree.Node, of account: Account) -> some View {
        let label = node.label
        let key = ListingKey(account: account.id, mailbox: .label(id: label.id))
        return SidebarRow(
            title: Text(verbatim: node.own), count: app.count(.label(id: label.id), in: account.id),
            isSelected: list == .listing(key)
        ) {
            list = .listing(key)
        } leading: {
            Icon(.tag).foregroundStyle(node.tint)
                .padding(.leading, 22 * CGFloat(node.depth))
        }
        .contextMenu {
            Button("Edit…") { labelEdit = .rename(label, account: account.id) }
            Button { labelEdit = .new(account: account.id, thread: nil, inside: label.name) } label: {
                account.kind.hasLabels ? Text("New label inside…") : Text("New folder inside…")
            }
            Button(role: .destructive) { labelEdit = .delete(label, account: account.id) } label: {
                account.kind.hasLabels ? Text("Delete label…") : Text("Delete folder…")
            }
        }
    }

    /// The inbox, or one of its split inbox categories.
    private func inbox(_ category: SplitCategory?, icon: MiradorIcon, title: Text) -> some View {
        SidebarRow(
            icon: icon, title: title, count: app.unreadCount(category),
            isSelected: list == .inbox && (app.isInboxHalved || app.shownSplit == category)
        ) {
            list = .inbox
            Task { await app.selectSplit(category) }
        }
    }

    private func row(_ mailbox: Mailbox, key: ListingKey, count: Int) -> some View {
        SidebarRow(
            icon: mailbox.icon, title: mailbox.title.map { Text($0) } ?? Text(verbatim: ""), count: count,
            isSelected: list == .listing(key)
        ) {
            list = .listing(key)
        }
    }

    /// The Send later messages, after Snoozed, only while something waits.
    @ViewBuilder
    private func scheduled(_ scheduled: ScheduledList) -> some View {
        let count = app.scheduled(in: scheduled).count
        if count > 0 {
            SidebarRow(icon: .clockArrowUp, title: Text("Scheduled"), count: count, isSelected: list == .scheduled(scheduled)) {
                list = .scheduled(scheduled)
            }
        }
    }

    private func header(_ title: LocalizedStringKey) -> some View {
        SectionHeader(title, color: .textTertiary)
            .padding(.leading, 8)
            .padding(.top, 14)
            .padding(.bottom, 4)
    }
}
