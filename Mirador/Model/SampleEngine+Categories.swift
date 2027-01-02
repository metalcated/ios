import Foundation
import MiradorCore

/// How the demo's inboxes are divided: whole, as the engine has them, until changed. The
/// sample's Gmail accounts start with Categories chosen, to show them.
nonisolated struct SampleCategories: Sendable {
    var kept: [String: InboxCategories] = [:]
    /// A sender's category as chosen, by account and lowercased address.
    var senders: [String: [String: InboxCategory]] = [:]
    /// Every account's inbox in Focused and Other, but for those set apart since.
    var halved = false
    /// How strict Focused is and what goes to Other, as chosen: the sample's mail is few, and
    /// only its newsletters and offers follow it.
    var rules = SampleRules()

    /// Categories chosen for the Gmail ones of `accounts`.
    static func chosen(for accounts: [Account]) -> SampleCategories {
        let style = InboxCategories(style: .categories, sortOnGmail: false, importantOnly: false, choices: [])
        return SampleCategories(kept: Dictionary(uniqueKeysWithValues: accounts.filter { $0.kind == .gmail }.map { ($0.id, style) }))
    }

    /// The category a sample thread is in: its sender's as chosen, else the sample's own.
    func category(of item: SampleData.Item) -> SplitCategory {
        let sender = item.thread.sender?.email.lowercased() ?? ""
        return switch senders[item.thread.id.account]?[sender] {
        case nil: item.category ?? .primary
        case .people: .primary
        case .updates, .forums: .updates
        case .newsletters: .promotions
        }
    }

    func isIn(_ split: SplitCategory, _ item: SampleData.Item) -> Bool {
        switch split {
        case .important: !isInOther(item)
        case .other: isInOther(item)
        default: category(of: item) == split
        }
    }

    /// The category its row names, as the engine's labels do: one of the half it is in, also
    /// where a choice put it there.
    func named(by item: SampleData.Item) -> SplitCategory? {
        let other = isInOther(item)
        if other == (item.category == .promotions) { return item.category }
        return other ? .promotions : .updates
    }

    private func isInOther(_ item: SampleData.Item) -> Bool {
        let sender = item.thread.sender?.email.lowercased() ?? ""
        if let chosen = senders[item.thread.id.account]?[sender] { return !chosen.isFocused }
        return item.category == .promotions && (rules.sorting.newsletters || rules.sorting.promotions)
    }
}

/// How strict Focused is, and the kinds of mail set apart from what that says, as the engine
/// has it: a kind is set only while it is not as the strength has it by itself.
nonisolated struct SampleRules: Sendable {
    private var strength = SortingStrength.balanced
    private var own: [SortedKind: Bool] = [:]

    var sorting: InboxSorting {
        InboxSorting(
            strength: strength, newsletters: takes(.newsletters), promotions: takes(.promotions),
            lists: takes(.lists), receipts: takes(.receipts)
        )
    }

    mutating func set(_ strength: SortingStrength) {
        self.strength = strength
        for (kind, on) in own { set(kind, on) }
    }

    mutating func set(_ kind: SortedKind, _ on: Bool) {
        own[kind] = on == byItself(kind) ? nil : on
    }

    private func takes(_ kind: SortedKind) -> Bool { own[kind] ?? byItself(kind) }

    private func byItself(_ kind: SortedKind) -> Bool {
        switch kind {
        case .newsletters, .promotions: true
        case .lists: strength != .relaxed
        case .receipts: strength == .strict
        }
    }
}

nonisolated extension SampleEngine {
    /// The categories an account's inbox is divided in.
    func splits(_ accountId: String) throws -> [SplitCategory] {
        switch try inboxCategories(accountId: accountId).style {
        case .off: []
        case .categories: SplitCategory.categories
        case .importantOther: SplitCategory.halves
        }
    }

    private func isGmail(_ accountId: String) throws -> Bool {
        guard let account = accounts().first(where: { $0.id == accountId }) else { throw MiradorError.NotFound }
        return account.kind == .gmail
    }

    func inboxCategories(accountId: String) throws -> InboxCategories {
        let isGmail = try isGmail(accountId)
        var sorting = categoryBook.withLock { book in
            book.kept[accountId] ?? InboxCategories(
                style: book.halved ? .importantOther : .off, sortOnGmail: false, importantOnly: false, choices: []
            )
        }
        sorting.choices = switch sorting.style {
        case _ where isGmail && !sorting.sortOnGmail: []
        case .off: []
        case .categories: [.people, .forums, .newsletters]
        case .importantOther: [.updates, .forums]
        }
        return sorting
    }

    func setCategoryStyle(accountId: String, style: CategoryStyle) throws {
        var sorting = try inboxCategories(accountId: accountId)
        sorting.style = style
        categoryBook.withLock { $0.kept[accountId] = sorting }
    }

    func focusedInbox() -> Bool {
        let on = accounts().filter { !$0.off }
        return on.isEmpty ? categoryBook.withLock { $0.halved } : on.contains { style($0.id) == .importantOther }
    }

    private func style(_ accountId: String) -> CategoryStyle {
        (try? inboxCategories(accountId: accountId).style) ?? .off
    }

    func setAccountFocused(accountId: String, on: Bool) throws {
        try setCategoryStyle(accountId: accountId, style: on ? .importantOther : .off)
        if !focusedInbox() { try setFocusedInbox(on: false) }
    }

    // MARK: What goes to Other

    func inboxSorting() -> InboxSorting {
        categoryBook.withLock { $0.rules.sorting }
    }

    func setSortingStrength(strength: SortingStrength) throws -> InboxSorting {
        categoryBook.withLock { book in
            book.rules.set(strength)
            return book.rules.sorting
        }
    }

    func setGoesToOther(kind: SortedKind, on: Bool) throws -> InboxSorting {
        categoryBook.withLock { book in
            book.rules.set(kind, on)
            return book.rules.sorting
        }
    }

    func chosenSenders() -> [ChosenSender] {
        let senders = categoryBook.withLock { $0.senders }
        let names = state.withLock { state in
            Dictionary(state.items.compactMap(\.thread.sender).map { ($0.email.lowercased(), $0.name) }, uniquingKeysWith: { first, _ in first })
        }
        // Not in a Gmail account, but with Sort on Gmail too.
        let sorted = accounts().map(\.id).filter { style($0) == .importantOther && (try? inboxCategories(accountId: $0).choices.isEmpty) == false }
        return sorted.flatMap { account in
            (senders[account] ?? [:])
                .map { ChosenSender(accountId: account, address: $0.key, name: names[$0.key] ?? "", inOther: !$0.value.isFocused) }
                .sorted { $0.shownName.lowercased() < $1.shownName.lowercased() }
        }
    }

    /// Focused and Other everywhere, two senders put in one of them (`-FocusedInbox YES`).
    func makeSampleFocus() {
        try? setFocusedInbox(on: true)
        let account = SampleData.personal.id
        try? chooseSenderCategory(accountId: account, address: SampleData.elena.email, category: .updates)
        try? chooseSenderCategory(accountId: account, address: SampleData.stripe.email, category: .forums)
    }

    /// The sample sorts its mail as it lists it.
    func sortInboxAgain(accountId _: String) throws -> Bool { true }

    func mailboxWasListed(accountId _: String, mailbox _: Mailbox) throws -> Bool {
        !state.withLock { $0.unlisted }
    }

    /// Off again, an account in Categories keeps them.
    func setFocusedInbox(on: Bool) throws {
        categoryBook.withLock { book in
            book.halved = on
            book.kept = book.kept.mapValues { sorting in
                var sorting = sorting
                if on || sorting.style != .categories { sorting.style = on ? .importantOther : .off }
                return sorting
            }
        }
    }

    func setImportantOnly(accountId: String, on: Bool) throws {
        var sorting = try inboxCategories(accountId: accountId)
        sorting.importantOnly = on
        categoryBook.withLock { $0.kept[accountId] = sorting }
    }

    func setSortOnGmail(accountId: String, on: Bool) throws {
        guard try isGmail(accountId) else { throw MiradorError.Unsupported }
        var sorting = try inboxCategories(accountId: accountId)
        sorting.sortOnGmail = on
        categoryBook.withLock { $0.kept[accountId] = sorting }
    }

    func senderCategory(accountId: String, address: String) throws -> InboxCategory? {
        categoryBook.withLock { $0.senders[accountId]?[address.lowercased()] }
    }

    func chooseSenderCategory(accountId: String, address: String, category: InboxCategory?) throws {
        categoryBook.withLock { $0.senders[accountId, default: [:]][address.lowercased()] = category }
    }
}
