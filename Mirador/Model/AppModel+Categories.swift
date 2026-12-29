import Foundation
import MiradorCore

/// A sender whose mail can be put in a category for good ("Always show in…"), and where it
/// goes now.
nonisolated struct SenderSorting: Equatable, Sendable {
    let account: Account.ID
    let name: String
    let address: String
    /// Nil: Automatic, where their mail says it belongs.
    let chosen: InboxCategory?
    let choices: [InboxCategory]
    /// How the account's inbox is divided: it names the choices.
    let style: CategoryStyle
}

nonisolated extension InboxCategory {
    /// Its name in "Always show in…", as the account's inbox is divided.
    func title(in style: CategoryStyle) -> LocalizedStringResource {
        switch self {
        case .people: "People"
        case .newsletters: "Newsletters"
        case .updates: style == .importantOther ? "Focused" : "Notifications"
        case .forums: style == .importantOther ? "Other" : "Notifications"
        }
    }

    /// Whether it puts a sender's mail in Focused, of an inbox that is Focused and Other.
    var isFocused: Bool { self == .people || self == .updates }
}

/// Inbox categories, as on the Mac: how each account's inbox is divided (off, People,
/// Notifications and Newsletters, or Focused and Other, which one switch sets for every
/// account), which of it notifies, and the category a sender's mail always goes to. Off until
/// the person chooses, and nothing is ever moved in Gmail until Sort on Gmail too is turned on.
extension AppModel {
    // MARK: Focused inbox

    /// Whether any inbox is Focused and Other. Memory only.
    func loadFocusedInbox() async {
        guard let on = await engine(work: { $0.focusedInbox() }) else { return }
        focusedInbox = on
    }

    /// Settings › Appearance › Focused inbox: every account's inbox in Focused and Other, one
    /// added later too, or no longer. Each is sorted as it is next listed. Disk, then network.
    func setFocusedInbox(_ on: Bool) async {
        guard focusedInbox != on else { return }
        focusedInbox = on
        guard await engine(report: true, work: { try $0.setFocusedInbox(on: on) }) != nil else { return await loadFocusedInbox() }
        await dividedAgain(accounts.map(\.id))
    }

    /// One account's inbox in Focused and Other, or no longer: its own switch, under the one
    /// for all of them. Disk, then network.
    func setFocusedInbox(_ on: Bool, for account: Account.ID) async {
        guard isFocused(account) != on,
              await engine(for: account, report: true, work: { try $0.setAccountFocused(accountId: account, on: on) }) != nil else { return }
        await loadFocusedInbox()
        await dividedAgain([account])
    }

    func isFocused(_ account: Account.ID) -> Bool {
        categories[account]?.style == .importantOther
    }

    // MARK: An account's

    /// How an account's inbox is divided, for its settings and "Always show in…". Memory only.
    func loadCategories(_ account: Account.ID) async {
        guard let read = await engine(for: account, work: { try $0.inboxCategories(accountId: account) }) else { return }
        categories[account] = read
    }

    /// Settings › an account › Inbox categories: its inbox divided as `style` says, shown at
    /// once from the mail kept here and sorted as the inbox is next listed. Disk, then network.
    func setCategoryStyle(_ style: CategoryStyle, for account: Account.ID) async {
        guard categories[account]?.style != style,
              await engine(for: account, report: true, work: { try $0.setCategoryStyle(accountId: account, style: style) }) != nil else { return }
        await dividedAgain([account])
    }

    /// How these accounts' inboxes are divided is read again, all of them at once: the inbox
    /// goes to what it lists now in one step.
    private func dividedAgain(_ divided: [Account.ID]) async {
        var boxes: [Account.ID: [MailboxEntry]] = [:]
        for account in divided {
            await loadCategories(account)
            boxes[account] = await engine(for: account, work: { try $0.mailboxes(accountId: account) })
        }
        for (account, read) in boxes { mailboxes[account] = read }
        // MARK: Push: which mail notifies follows the style.
        await syncPush()
        await sortedAgain(Set(divided))
    }

    /// Sort on Gmail too: from then on Mirador moves automated mail out of Primary in Gmail
    /// itself, on every device. The screen explains it and asks first; off again, what was
    /// moved stays. Disk, then network.
    func setSortsOnGmail(_ on: Bool, for account: Account.ID) async {
        guard self.account(account)?.kind == .gmail,
              await engine(for: account, report: true, work: { try $0.setSortOnGmail(accountId: account, on: on) }) != nil else { return }
        await loadCategories(account)
        if on { await sortedAgain([account]) }
    }

    /// Notify only for important mail: People and Notifications, or Focused. The lists keep
    /// all of it. Disk.
    func setImportantOnly(_ on: Bool, for account: Account.ID) async {
        guard await engine(for: account, report: true, work: { try $0.setImportantOnly(accountId: account, on: on) }) != nil else { return }
        await loadCategories(account)
        // MARK: Push: the extension cannot tell what is important (`pushTellsTooMuch`).
        await syncPush()
    }

    /// Whether only the account's important mail notifies now.
    func notifiesImportantOnly(_ account: Account.ID) -> Bool {
        guard let sorting = categories[account] else { return false }
        return sorting.importantOnly && sorting.style != .off
    }

    /// These accounts' inboxes are divided otherwise now: their categories' lists are made
    /// again, and the inbox shown is listed.
    func sortedAgain(_ sorted: Set<Account.ID>) async {
        listings = listings.filter { key, _ in
            SplitCategory(key.mailbox) == nil || (!sorted.contains(key.account) && !key.isEveryAccount)
        }
        // The category shown may be gone: the whole inbox then, or Focused.
        if let split, !inboxSplits.contains(split) { self.split = nil }
        await showInbox()
    }

    // MARK: A sender's

    /// Whether a thread's menu offers "Always show in…": only while Mirador sorts the account's
    /// inbox (never a Gmail that is not sorted there), and for someone else's mail.
    func sortsSender(_ id: MailThread.ID) -> Bool {
        guard categories[id.account]?.choices.isEmpty == false else { return false }
        guard let address = thread(id)?.sender?.email, !address.isEmpty else { return true }
        return !isOwnAddress(address)
    }

    /// Whether a thread's menu in `half` of an inbox offers the other one for its sender
    /// ("Always show in Other"): where `sortsSender` does, and nobody else but the account
    /// wrote in it, or it would stay for the others.
    func movesSender(_ id: MailThread.ID, from half: SplitCategory) -> Bool {
        guard half.otherHalf != nil, categories[id.account]?.style == .importantOther, sortsSender(id), let thread = thread(id) else { return false }
        return others(in: thread).count == 1
    }

    /// Who wrote in the thread besides the accounts' own addresses, as far as its row says.
    private func others(in thread: MailThread) -> Set<String> {
        let wrote = thread.senders.map(\.email) + [thread.sender?.email ?? ""]
        return Set(wrote.map { $0.lowercased() }.filter { !$0.isEmpty && !isOwnAddress($0) })
    }

    /// "Always show in Focused" or "Always show in Other", from a list's menu: the sender's
    /// mail, that in the list too, goes there from now on.
    func alwaysShow(_ id: MailThread.ID, in half: SplitCategory) async {
        guard let sender = await senderSorting(id) else { return }
        let category: InboxCategory = half == .other ? .forums : .updates
        guard sender.choices.contains(category) else { return }
        await alwaysShow(sender, in: category)
    }

    /// The thread's sender and where their mail goes. Nil when nobody else wrote it, or when
    /// it cannot be asked: a failure is never shown as Automatic. Network when the thread was
    /// not read yet.
    func senderSorting(_ id: MailThread.ID) async -> SenderSorting? {
        let account = id.account
        guard let sorting = await engine(for: account, report: true, work: { try $0.inboxCategories(accountId: account) }),
              !sorting.choices.isEmpty,
              let person = await sender(of: id), !person.email.isEmpty, !isOwnAddress(person.email) else { return nil }
        let address = person.email
        // As read, nil included: only a failure is no answer.
        let read = await engine(for: account, report: true) { [try $0.senderCategory(accountId: account, address: address)] }
        guard let chosen = read?.first else { return nil }
        return SenderSorting(
            account: account, name: person.name.isEmpty ? address : person.name, address: address,
            chosen: chosen, choices: sorting.choices, style: sorting.style
        )
    }

    /// "Always show in…": the sender's mail goes to `category` from now on, or with nil where
    /// it says it belongs. The engine keeps the choice; on Gmail it also asks for their
    /// conversations to be moved and does not say when Gmail refused, so the toast only says
    /// what is known. Network.
    func alwaysShow(_ sender: SenderSorting, in category: InboxCategory?) async {
        let account = sender.account
        let address = sender.address
        guard await engine(for: account, report: true, work: {
            try $0.chooseSenderCategory(accountId: account, address: address, category: category)
        }) != nil else { return }
        // Their mail kept here moves at once, and the lists below are read from it.
        _ = await engine(for: account) { try $0.sortInboxAgain(accountId: account) }
        let onGmail = self.account(account)?.kind == .gmail
        show(Toast(icon: .inbox, text: Self.sorted(sender, in: category, onGmail: onGmail), duration: Toast.telling))
        // The lists on screen are read again. Any other category's is as it is next shown,
        // and not left with mail that moved.
        let shown = Set([inboxKey, lastShown].compactMap(\.self).filter(\.mailbox.isInboxLike))
        listings = listings.filter { key, _ in SplitCategory(key.mailbox) == nil || shown.contains(key) }
        // Out of the half it leaves at once.
        if sender.style == .importantOther, let category {
            let leaves: Mailbox = category.isFocused ? .other : .priority
            for key in shown where key.mailbox == leaves {
                listings[key]?.threads.removeAll { $0.id.account == account && others(in: $0) == [address.lowercased()] }
            }
        }
        for key in shown { await refreshListing(key) }
        await refreshCounts(account)
    }

    static func sorted(_ sender: SenderSorting, in category: InboxCategory?, onGmail: Bool) -> String {
        let name = sender.name
        guard let category else { return String(localized: "Mirador sorts mail from \(name) by itself again.") }
        let place = String(localized: category.title(in: sender.style))
        return onGmail
            ? String(localized: "Mirador will ask Gmail to keep mail from \(name) in \(place).")
            : String(localized: "Mail from \(name) now goes to \(place).")
    }
}
