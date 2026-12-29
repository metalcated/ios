import Foundation
import MiradorCore
import Synchronization
@testable import Mirador

/// Inbox categories, and mail one message a row, as the engine answers for them.
nonisolated extension FakeEngine {
    // MARK: Inbox categories

    static func categories(
        _ style: CategoryStyle, sortOnGmail: Bool = false, importantOnly: Bool = false, choices: [InboxCategory] = []
    ) -> InboxCategories {
        InboxCategories(style: style, sortOnGmail: sortOnGmail, importantOnly: importantOnly, choices: choices)
    }

    func inboxCategories(accountId: String) throws -> InboxCategories {
        try failing("inboxCategories")
        return state.withLock { $0.categories[accountId] ?? Self.categories($0.halved ? .importantOther : .off) }
    }

    private func change(_ accountId: String, _ change: (inout InboxCategories) -> Void) throws {
        var categories = try inboxCategories(accountId: accountId)
        change(&categories)
        let changed = categories
        state.withLock { $0.categories[accountId] = changed }
    }

    func setCategoryStyle(accountId: String, style: CategoryStyle) throws {
        try record("setCategoryStyle \(accountId) \(style)", "setCategoryStyle")
        try change(accountId) { $0.style = style }
    }

    func focusedInbox() -> Bool {
        let on = state.withLock { state in state.accounts.filter { !$0.off }.map(\.id) }
        return on.contains { (try? inboxCategories(accountId: $0).style) == .importantOther }
    }

    func setAccountFocused(accountId: String, on: Bool) throws {
        try record("setAccountFocused \(accountId) \(on)", "setAccountFocused")
        try change(accountId) { $0.style = on ? .importantOther : .off }
        if !focusedInbox() { state.withLock { $0.halved = false } }
    }

    func inboxSorting() -> InboxSorting { state.withLock { $0.rules.sorting } }

    func setSortingStrength(strength: SortingStrength) throws -> InboxSorting {
        try record("setSortingStrength \(strength)", "setSortingStrength")
        return state.withLock { state in
            state.rules.set(strength)
            return state.rules.sorting
        }
    }

    func setGoesToOther(kind: SortedKind, on: Bool) throws -> InboxSorting {
        try record("setGoesToOther \(kind) \(on)", "setGoesToOther")
        return state.withLock { state in
            state.rules.set(kind, on)
            return state.rules.sorting
        }
    }

    /// The same senders in every account that is Focused and Other.
    func chosenSenders() -> [ChosenSender] {
        let (accounts, senders) = state.withLock { ($0.accounts.map(\.id), $0.senderCategories) }
        return accounts.filter { (try? inboxCategories(accountId: $0).style) == .importantOther }.flatMap { account in
            senders.sorted { $0.key < $1.key }
                .map { ChosenSender(accountId: account, address: $0.key, name: "", inOther: !$0.value.isFocused) }
        }
    }

    func sortInboxAgain(accountId: String) throws -> Bool {
        try record("sortInboxAgain \(accountId)", "sortInboxAgain")
        return state.withLock { state in
            let sorted = state.sortedAgain.filter { $0.key.account == accountId }
            for (key, rows) in sorted { state.cached[key] = rows }
            return !sorted.isEmpty
        }
    }

    func mailboxWasListed(accountId: String, mailbox: Mailbox) throws -> Bool {
        state.withLock { !$0.neverListed.contains(ListingKey(account: accountId, mailbox: mailbox)) }
    }

    func setFocusedInbox(on: Bool) throws {
        try record("setFocusedInbox \(on)", "setFocusedInbox")
        state.withLock { state in
            state.halved = on
            for id in state.categories.keys where on || state.categories[id]?.style != .categories {
                state.categories[id]?.style = on ? .importantOther : .off
            }
        }
    }

    func setImportantOnly(accountId: String, on: Bool) throws {
        try record("setImportantOnly \(accountId) \(on)", "setImportantOnly")
        try change(accountId) { $0.importantOnly = on }
    }

    func setSortOnGmail(accountId: String, on: Bool) throws {
        try record("setSortOnGmail \(accountId) \(on)", "setSortOnGmail")
        try change(accountId) { $0.sortOnGmail = on }
    }

    func senderCategory(accountId: String, address: String) throws -> InboxCategory? {
        try failing("senderCategory")
        return state.withLock { $0.senderCategories[address.lowercased()] }
    }

    func chooseSenderCategory(accountId: String, address: String, category: InboxCategory?) throws {
        try record("choose \(address) \(category.map { "\($0)" } ?? "automatic")", "chooseSenderCategory")
        state.withLock { $0.senderCategories[address.lowercased()] = category }
    }

    // MARK: One message a row

    /// `page` nil: the first, `messagePages[key]`; else the page of that name.
    func messagesPage(accountId: String, mailbox: Mailbox, page: String?, limit: UInt32) throws -> ThreadPage {
        try record("messages \(accountId) \(mailbox) \(page ?? "first") \(limit)", "messagesPage")
        try failing("messagesPage \(accountId)")
        return state.withLock { state in
            let answer = page.map { state.nextMessages[$0] } ?? state.messagePages[ListingKey(account: accountId, mailbox: mailbox)]
            return answer ?? ThreadPage(threads: [], nextPage: nil)
        }
    }

    /// One message, by its row's id; as the engine, gone when it is not there.
    func readMessage(accountId: String, rowId: String) throws -> MiradorCore.MailThread {
        try record("readMessage \(rowId)", "readMessage")
        guard let thread = state.withLock({ $0.threads[rowId] }) else { throw MiradorError.NotFound }
        return thread
    }

    func searchMessages(accountId: String, query: String, page: String?, limit: UInt32) throws -> ThreadPage {
        try record("searchMessages \(query)", "searchMessages")
        return state.withLock { $0.foundMessages }
    }

    func searchAttachmentFacts(accountId: String, query: String, threadIds: [String], newestMs: Int64) throws -> [AttachmentFacts] {
        try failing("searchAttachmentFacts")
        return state.withLock { state in
            threadIds.map { AttachmentFacts(files: state.withFiles.contains($0), invite: nil) }
        }
    }
}
