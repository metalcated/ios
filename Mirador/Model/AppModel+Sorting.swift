import Foundation
import MiradorCore

/// Settings › Appearance › Focused inbox: how strict Focused is, what goes to Other, and the
/// senders put in one of the two for good. The same for every account that is Focused and
/// Other, but Gmail's, where Gmail's own categories decide.
extension AppModel {
    /// What the page shows. Opens the accounts for their senders; no network.
    func loadInboxSorting() async {
        guard let sorting = await engine(work: { $0.inboxSorting() }) else { return }
        inboxSorting = sorting
        await loadChosenSenders()
    }

    func loadChosenSenders() async {
        guard let senders = await engine(work: { $0.chosenSenders() }) else { return }
        chosenSenders = senders
    }

    /// The accounts whose inbox is Focused and Other.
    var focusedAccounts: [Account] { accounts.filter { isFocused($0.id) } }

    /// How strict Focused is. The kinds of mail the person did not set follow it. Disk, then
    /// network.
    func setSortingStrength(_ strength: SortingStrength) async {
        guard inboxSorting?.strength != strength else { return }
        inboxSorting?.strength = strength
        await changeSorting { try $0.setSortingStrength(strength: strength) }
    }

    /// Whether a kind of mail goes to Other, or stays in Focused. Disk, then network.
    func setGoesToOther(_ kind: SortedKind, _ on: Bool) async {
        guard inboxSorting?.takes(kind) != on else { return }
        inboxSorting?.set(kind, on)
        await changeSorting { try $0.setGoesToOther(kind: kind, on: on) }
    }

    /// Shown at once by the caller, kept by the engine, and as it was when that failed.
    private func changeSorting(_ change: @escaping @Sendable (any MailEngine) throws -> InboxSorting) async {
        guard await engine(report: true, work: change) != nil else { return await loadInboxSorting() }
        // As it is now: another change may have been made meanwhile.
        if let sorting = await engine(work: { $0.inboxSorting() }) { inboxSorting = sorting }
        await sortKeptAgain(Set(focusedAccounts.map(\.id)))
    }

    /// A sender's mail always in Other or always in Focused, or sorted like any other's again
    /// (nil). Disk, then network.
    func keep(_ sender: ChosenSender, inOther: Bool?) async {
        let category: InboxCategory? = inOther.map { $0 ? .forums : .updates }
        guard sender.inOther != inOther,
              await engine(for: sender.accountId, report: true, work: {
                  try $0.chooseSenderCategory(accountId: sender.accountId, address: sender.address, category: category)
              }) != nil else { return }
        await loadChosenSenders()
        await sortKeptAgain([sender.accountId])
    }

    /// Sorts what is kept of these accounts' inboxes again, shows it at once, and then brings
    /// it up to date. Disk, then network.
    private func sortKeptAgain(_ sorted: Set<Account.ID>) async {
        sortings += 1
        let sorting = sortings
        for account in sorted {
            _ = await engine(for: account) { try $0.sortInboxAgain(accountId: account) }
        }
        guard sorting == sortings else { return }
        await sortedAgain(sorted)
        for account in sorted { await refreshCounts(account) }
    }
}

nonisolated extension InboxSorting {
    /// Whether this kind of mail goes to Other now.
    func takes(_ kind: SortedKind) -> Bool {
        switch kind {
        case .newsletters: newsletters
        case .promotions: promotions
        case .lists: lists
        case .receipts: receipts
        }
    }

    mutating func set(_ kind: SortedKind, _ on: Bool) {
        switch kind {
        case .newsletters: newsletters = on
        case .promotions: promotions = on
        case .lists: lists = on
        case .receipts: receipts = on
        }
    }
}

extension ChosenSender: @retroactive Identifiable {
    public var id: String { "\(accountId) \(address)" }

    /// Their name, or else their address.
    nonisolated var shownName: String { name.isEmpty ? address : name }
}
