import Foundation
import MiradorCore

/// Mail filters, as the Mac has them (`settings_filters.rs`, the engine's `filters.rs`): what
/// new mail must match, and what is then done to it. The engine keeps them on this device and
/// runs them in `checkForChanges`, wherever the check comes from, and once after the app
/// opens over what arrived while it was closed (`sweepFilters`).
extension AppModel {
    // MARK: Reading

    /// The account's filters, in the order they run. Disk.
    func loadFilters(_ account: Account.ID) async {
        let list = await engine(for: account, work: { try $0.filters(accountId: account) })
        guard accounts.contains(where: { $0.id == account }) else { return }
        guard let list else {
            unreadableFilters.insert(account)
            return
        }
        unreadableFilters.remove(account)
        filters[account] = list
    }

    /// Every account's filters, and the labels and folders they name. Disk.
    func loadAllFilters() async {
        for account in accounts {
            await loadFilters(account.id)
            if mailboxes[account.id] == nil { await loadMailboxes(account.id) }
        }
    }

    /// How many filters the accounts have together.
    var filterCount: Int { accounts.reduce(0) { $0 + (filters[$1.id]?.count ?? 0) } }

    // MARK: Forms

    /// Who a filter for mail like this thread's looks for: the sender of its latest message
    /// not from the account. Nil when there is none, and in a shared mailbox, whose mail
    /// filters never see.
    func filterSender(of id: MailThread.ID) -> String? {
        guard let thread = thread(id), !isInSharedMailbox(id) else { return nil }
        let own = Set(account(id.account)?.addresses.map { $0.lowercased() } ?? [])
        let senders = thread.messages.isEmpty ? [thread.sender?.email].compactMap(\.self) : thread.messages.reversed().map(\.from.email)
        return senders.first { !$0.isEmpty && !own.contains($0.lowercased()) }
    }

    /// Filter messages like this: a new filter with the thread's sender and subject.
    func filterForm(like id: MailThread.ID) -> FilterForm? {
        guard let account = account(id.account), let sender = filterSender(of: id) else { return nil }
        let subject = thread(id)?.subject ?? ""
        return FilterForm(account: account, sender: sender, subject: subject == "(no subject)" ? "" : subject, row: id.thread)
    }

    /// Whether a row of a mailbox offers a filter for mail like it: not one with only the
    /// user's own words in it.
    func canFilterLike(_ id: MailThread.ID, in mailbox: Mailbox) -> Bool {
        !isInSharedMailbox(id) && mailbox != .drafts && (mailbox != .sent || filterSender(of: id) != nil)
    }

    /// The same from its row, where only the user's own message may be known of the thread: the
    /// engine then says who else wrote, and a filter for no one in particular is made when no
    /// one did. Network then.
    func filterForm(likeRow id: MailThread.ID) async -> FilterForm? {
        if let form = filterForm(like: id) { return form }
        guard let account = account(id.account), let thread = thread(id),
              let offered = await engine(for: id.account, report: true, work: { try $0.suggestConditions(accountId: id.account, rowId: id.thread) })
        else { return nil }
        guard let sender = offered.first(where: { $0.offer == .sender })?.condition.values.first else { return FilterForm(account: account) }
        return FilterForm(account: account, sender: sender, subject: thread.subject == "(no subject)" ? "" : thread.subject, row: id.thread)
    }

    /// What else the engine offers for mail like the one the form is made from. Disk, or
    /// network when the message is not kept.
    func loadOffers(_ form: FilterForm) async {
        guard let row = form.row, form.offers.isEmpty else { return }
        let account = form.account
        if let offered = await engine(for: account, work: { try $0.suggestConditions(accountId: account, rowId: row) }) { form.offer(offered) }
    }

    /// The page of one of the account's filters, or of a new one (nil).
    func filterForm(_ filter: MailFilter.ID?, in account: Account.ID) -> FilterForm? {
        guard let account = self.account(account) else { return nil }
        guard let filter else { return FilterForm(account: account) }
        return filters[account.id]?.first { $0.id == filter }.map { FilterForm(account: account, changing: $0) }
    }

    /// The labels and folders a filter can still name; empty when they are not known.
    func filterPlaces(_ account: Account.ID) -> Set<String> {
        Set(labels(account).map(\.id))
    }

    /// Whether a label or folder it names is gone.
    func hasLostPlace(_ places: [String], in account: Account.ID) -> Bool {
        let known = filterPlaces(account)
        return !known.isEmpty && !places.allSatisfy(known.contains)
    }

    // MARK: Counting

    /// How long a change waits before it is counted.
    nonisolated static let filterCountWait: Duration = .milliseconds(400)

    /// Finds the mail the form catches now, once it stays the same a moment, and whether it
    /// matches the one it is made from. Nothing is said for what a filter cannot look for, but
    /// what is wrong with a pattern, nor when it fails. Network.
    func countMatches(_ form: FilterForm) async {
        let (kept, account, row) = (form.kept, form.account, form.row)
        form.found = nil
        form.fits = nil
        guard !kept.isEmpty else {
            form.isCounting = false
            return
        }
        form.isCounting = true
        try? await clock.sleep(Self.filterCountWait)
        func isStill() -> Bool { form.kept == kept && !Task.isCancelled }
        guard isStill() else { return }
        // With something to do, so only what it looks for can be refused.
        let asked = MailFilter(id: form.original?.id ?? "", query: kept.query, rule: kept.rule, markRead: true)
        let judged = await engine(for: account) { engine -> (problem: FilterProblem?, fits: Bool?) in
            let problem = try engine.filterProblem(accountId: account, filter: asked)
            guard problem?.isAboutMatch != true, let row else { return (problem, nil) }
            return (problem, try? engine.filterMatchesMessage(accountId: account, rowId: row, filter: asked))
        }
        guard isStill() else { return }
        if case .badPattern(let pattern, let why) = judged?.problem { form.badPattern = (pattern, why) }
        guard let judged, judged.problem?.isAboutMatch != true else {
            form.isCounting = false
            return
        }
        form.fits = judged.fits
        let found = await engine(for: account) { try $0.filterMatches(accountId: account, filter: asked, limit: FilterForm.mostListed) }
        guard isStill() else { return }
        form.isCounting = false
        form.found = accounts.contains { $0.id == account } ? found : nil
    }

    /// The rows of the mail a filter catches, a message each, the newest first.
    func caught(_ found: FilterMatches, in account: Account.ID) -> [MailThread] {
        let names = labelNames(account)
        return found.rows.map { MailThread(row: $0, account: account, labelNames: names) }.sorted { $0.date > $1.date }
    }

    // MARK: Saving

    /// Saves the form's filter, or says on it why not. As it is kept; nil when it was refused,
    /// or is being saved already. Disk.
    func save(_ form: FilterForm) async -> MailFilter? {
        guard !form.isSaving else { return nil }
        form.isSaving = true
        defer { form.isSaving = false }
        let account = form.account
        let filter = form.filter(known: filterPlaces(account))
        form.refusal = nil
        let done = await engine(for: account) { engine -> (FilterProblem?, MailFilter?) in
            if let problem = try engine.filterProblem(accountId: account, filter: filter) { return (problem, nil) }
            return (nil, try engine.saveFilter(accountId: account, filter: filter))
        }
        guard let kept = done?.1 else {
            if case .badPattern(let pattern, let why) = done?.0 { form.badPattern = (pattern, why) }
            form.refusal = done?.0.map(FilterForm.Refusal.init) ?? .notSaved
            return nil
        }
        guard accounts.contains(where: { $0.id == account }) else { return kept }
        if let index = filters[account]?.firstIndex(where: { $0.id == kept.id }) {
            filters[account]?[index] = kept
        } else {
            filters[account, default: []].append(kept)
        }
        return kept
    }

    /// After the page closed on a saved filter: says so, and does it to the mail already there
    /// when that was asked. The filter stays whatever becomes of that. Network when asked.
    func finishSaving(_ kept: MailFilter, from form: FilterForm) async {
        let account = form.account
        let said = form.isNew ? String(localized: "Filter created") : String(localized: "Filter saved")
        let applies = form.appliesToExisting && form.offersExisting
        tell(applies ? Toast(icon: .sort, text: said, duration: nil, progress: 0) : Toast(icon: .sort, text: said))
        // MARK: Push: an account with filters is told by the app's own check.
        async let pushed: Void = syncPush()
        if applies {
            let changed = await engine(for: account) { try $0.applyFilter(accountId: account, filter: kept) }
            if let changed, changed > 0 {
                reached(account)
                tell(Toast(icon: .check, text: String(localized: "Done to \(Int(changed)) messages.", comment: "After a filter was applied to mail already there."), duration: Toast.telling))
                await relist(account)
            } else if changed != nil {
                // Nothing matched any more: the engine throws when it could not be done.
                reached(account)
                tell(Toast(icon: .sort, text: said))
            } else {
                tell(Toast(icon: .alert, text: String(localized: "It could not be applied to existing messages. Check your connection, then edit the filter to try again."), duration: Toast.telling))
            }
        }
        await pushed
    }

    /// Shows a toast about a filter, over Settings while it is open (`settingsToast`).
    private func tell(_ toast: Toast, undo: (@MainActor () async -> Void)? = nil) {
        var toast = toast
        toast.isAboutFilters = true
        show(toast, undo: undo)
    }

    // MARK: Deleting

    /// Deletes a filter at once, with Undo; put back when it is refused. What it did to mail
    /// stays. Disk.
    func deleteFilter(_ id: MailFilter.ID, in account: Account.ID) async {
        guard let index = filters[account]?.firstIndex(where: { $0.id == id }), let filter = filters[account]?.remove(at: index) else { return }
        let done: Void? = await engine(for: account, report: true) { try $0.deleteFilter(accountId: account, filterId: id) }
        guard done != nil else {
            putBack(filter, at: index, in: account)
            return
        }
        // Six seconds, as the Mac's Undo pill.
        tell(Toast(icon: .trash, text: String(localized: "Filter deleted"), duration: .seconds(6))) { [weak self] in
            await self?.undoDelete(filter, at: index, in: account)
        }
        await syncPush()
    }

    /// Undo on Filter deleted: made again, then moved to its place, in its own account
    /// whatever is shown since. Disk.
    private func undoDelete(_ filter: MailFilter, at index: Int, in account: Account.ID) async {
        guard accounts.contains(where: { $0.id == account }) else { return }
        var again = filter
        again.id = ""
        let wanted = again
        guard let kept = await engine(for: account, report: true, work: { engine in
            let kept = try engine.saveFilter(accountId: account, filter: wanted)
            // Last rather than lost when it cannot be moved.
            try? engine.moveFilter(accountId: account, filterId: kept.id, to: UInt32(index))
            return kept
        }) else { return }
        putBack(kept, at: index, in: account)
        await loadFilters(account)
        await syncPush()
    }

    private func putBack(_ filter: MailFilter, at index: Int, in account: Account.ID) {
        guard accounts.contains(where: { $0.id == account }) else { return }
        var list = filters[account] ?? []
        list.insert(filter, at: min(index, list.count))
        filters[account] = list
    }

    // MARK: Running

    /// Filters what arrived while Mirador was closed, once per account and run, beside the rest:
    /// nothing waits for it. One that fails is tried again at the next refresh.
    func startFilterSweep() {
        guard filterSweep == nil, accounts.contains(where: { !sweptFilters.contains($0.id) }) else { return }
        filterSweep = Task {
            await sweepFilters()
            filterSweep = nil
        }
    }

    /// Filters an account's inbox again, once a sweep under way is done: Gatekeeper let mail in
    /// that its filters left alone while it waited.
    func filterAgain(_ account: Account.ID) {
        Task {
            await filterSweep?.value
            sweptFilters.remove(account)
            startFilterSweep()
        }
    }

    /// Network.
    private func sweepFilters() async {
        for account in accounts.map(\.id) where !sweptFilters.contains(account) {
            guard let changed = await engine(for: account, work: { try $0.sweepFilters(accountId: account) }) else { continue }
            sweptFilters.insert(account)
            if changed > 0 { await relist(account) }
        }
    }

    /// Lists the account's inbox again after a check that found changes, when it has filters:
    /// they ran in the check, after the inbox was listed. In front only. Network.
    func relistFiltered(_ account: Account.ID) async {
        guard isInFront else { return }
        if filters[account] == nil { await loadFilters(account) }
        if filters[account]?.isEmpty == false { await relist(account) }
    }

    /// Lists again what is shown of the account's mail, with its counts and the badge.
    private func relist(_ account: Account.ID) async {
        guard accounts.contains(where: { $0.id == account }) else { return }
        let shown = [inboxKey, lastShown].compactMap(\.self).filter { $0.isEveryAccount || $0.account == account }
        var seen = Set<ListingKey>()
        for key in shown + [shownInbox(of: account)].compactMap(\.self) where seen.insert(key).inserted {
            await refreshListing(key)
        }
        await updateBadge()
    }
}

nonisolated extension MailFilter: @retroactive Identifiable {}

nonisolated private extension FilterProblem {
    /// It is what the filter looks for that cannot be used, not what it does.
    var isAboutMatch: Bool {
        switch self {
        case .notASearch, .onlyGmailKnows, .matchesEverything, .badPattern, .tooLong: true
        case .noAction, .tooMany: false
        }
    }
}
