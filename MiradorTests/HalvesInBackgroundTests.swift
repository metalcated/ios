import Foundation
import MiradorCore
import Testing
@testable import Mirador

/// Focused and Other kept up to date as the whole inbox is: by a background refresh, by each
/// account's own, and from the device, not only once one of them is shown.
@MainActor
struct HalvesInBackgroundTests {
    private static let focused = ListingKey.every(.priority)
    private static let other = ListingKey.every(.other)

    // MARK: Every account's

    @Test func aBackgroundCheckUpdatesFocusedAndOtherOfEveryAccount() async {
        let (app, engine) = await started()
        (app.notifier as! FakeNotifier).status = .allowed
        #expect(app.inboxKey == Self.focused)
        arrive(engine, [Self.row("person"), Self.row("offer", other: true)], notify: ["person"])
        let before = engine.calls.count
        #expect(await app.runBackgroundRefresh(budget: .seconds(5)))
        #expect(ids(app, Self.focused) == ["person"])
        #expect(ids(app, Self.other) == ["offer"])
        // From the accounts' own inboxes, not from a listing of every account's halves.
        #expect(!engine.calls.dropFirst(before).contains { $0.hasPrefix("everyMailbox") })
        // Other is there as it is shown, before any server answers.
        engine.fail("everyMailbox", with: .Offline, times: 50)
        await app.selectSplit(.other)
        #expect(app.inboxThreads.map(\.id.thread) == ["offer"])
    }

    /// Mail that notifies nobody (Other, with only important mail notified; notifications off)
    /// is in the lists all the same.
    @Test func whatDoesNotNotifyIsListedInTheBackgroundToo() async {
        let (app, engine) = await started()
        arrive(engine, [Self.row("offer", other: true)], notify: [])
        let before = engine.calls.count
        #expect(await app.runBackgroundRefresh(budget: .seconds(5)))
        #expect((app.notifier as! FakeNotifier).shown.isEmpty)
        #expect(ids(app, Self.other) == ["offer"])
        #expect(ids(app, Self.focused) == [])
        // Only the account the check found changes in, and once.
        #expect(engine.calls.dropFirst(before).count { $0 == "refresh i1" } == 1)
        #expect(!engine.calls.dropFirst(before).contains("refresh g1"))
        engine.state.withLock { $0.changes = [:] }
        let after = engine.calls.count
        #expect(await app.runBackgroundRefresh(budget: .seconds(5)))
        #expect(!engine.calls.dropFirst(after).contains { $0.hasPrefix("refresh ") })
    }

    @Test func aSlowListingOfEveryAccountDoesNotHoldFocusedBack() async {
        let (app, engine) = await started()
        let gate = DispatchSemaphore(value: 0)
        arrive(engine, [Self.row("person"), Self.row("offer", other: true)], notify: [])
        engine.state.withLock { state in
            state.every[.priority] = [Self.row("person")]
            state.everyGate = gate
        }
        let refreshing = Task { await app.refreshAll() }
        #expect(await eventually { app.listings[Self.focused]?.isRefreshing == true })
        #expect(ids(app, Self.focused) == ["person"])
        #expect(ids(app, Self.other) == ["offer"])
        engine.state.withLock { $0.everyGate = nil }
        gate.signal()
        await refreshing.value
        #expect(ids(app, Self.focused) == ["person"])
    }

    @Test func anOlderListingCannotOverwriteWhatAnAccountBrought() async {
        let (app, engine) = await started()
        let gate = DispatchSemaphore(value: 0)
        engine.state.withLock { state in
            state.every[.priority] = [Self.row("stale")]
            state.everyGate = gate
        }
        let merging = Task { await app.refreshEvery(.priority) }
        #expect(await eventually { app.listings[Self.focused]?.isRefreshing == true })
        arrive(engine, [Self.row("person")], notify: [])
        await app.refresh(Self.inbox)
        #expect(ids(app, Self.focused) == ["person"])
        engine.state.withLock { $0.everyGate = nil }
        gate.signal()
        await merging.value
        #expect(ids(app, Self.focused) == ["person"])
        // The next one is newer, and says what there is.
        engine.state.withLock { $0.every[.priority] = [Self.row("newest"), Self.row("person")] }
        await app.refreshEvery(.priority)
        #expect(Set(ids(app, Self.focused) ?? []) == ["newest", "person"])
    }

    /// The inbox was read down to its oldest row: what a half had since then and the inbox
    /// does not is gone, what is older stays, and the half offers no page it may not have.
    @Test func aHalfKeepsOnlyWhatIsOlderThanTheInboxRead() async {
        let (app, engine) = await started()
        engine.state.withLock { state in
            state.every[.priority] = [Self.row("gone", at: 6), Self.row("older", at: 4), Self.row("another", at: 3, account: "g1")]
        }
        await app.refreshEvery(.priority)
        #expect(ids(app, Self.focused) == ["gone", "older", "another"])
        arrive(engine, [Self.row("new", at: 10), Self.row("offer", at: 5, other: true)], more: "next", notify: [])
        await app.refresh(Self.inbox)
        #expect(ids(app, Self.focused) == ["new", "older", "another"])
        #expect(ids(app, Self.other) == ["offer"])
        #expect(app.listings[Self.focused]?.nextPage == nil && app.listings[Self.other]?.nextPage == nil)
    }

    @Test func whatMovedToTheOtherHalfLeavesTheFirst() async {
        let (app, engine) = await started()
        arrive(engine, [Self.row("t")], notify: [])
        await app.refresh(Self.inbox)
        #expect(ids(app, Self.focused) == ["t"] && ids(app, Self.other) == [])
        arrive(engine, [Self.row("t", other: true)], notify: [])
        await app.refresh(Self.inbox)
        #expect(ids(app, Self.focused) == [] && ids(app, Self.other) == ["t"])
    }

    /// Archived here and not yet by the server: it does not come back with the next refresh.
    @Test func whatLeftAHalfStaysOut() async {
        let (app, engine) = await started()
        arrive(engine, [Self.row("t"), Self.row("u")], notify: [])
        await app.refresh(Self.inbox)
        app.noteLeft(MailThread.ID(account: "i1", thread: "t"), from: [Self.focused])
        await app.refresh(Self.inbox)
        #expect(ids(app, Self.focused) == ["u"])
    }

    /// An account set apart has no halves: its mail is in neither list.
    @Test func anAccountThatIsNotDividedIsInNeitherHalf() async {
        let (app, engine) = await started { $0.categories["i1"] = FakeEngine.categories(.off) }
        app.listings[Self.focused] = Listing()
        app.listings[Self.other] = Listing()
        arrive(engine, [Self.row("t"), Self.row("offer", other: true)], notify: [])
        await app.refresh(Self.inbox)
        #expect(ids(app, Self.focused) == [] && ids(app, Self.other) == [])
    }

    // MARK: An account's

    @Test func anAccountsOtherHalfComesWithTheOneShown() async {
        let (app, engine) = await started(merged: false)
        await app.selectAccount("i1")
        await app.selectSplit(.other)
        await app.selectSplit(.important)
        #expect(app.inboxKey == ListingKey(account: "i1", mailbox: .priority))
        arrive(engine, [Self.row("person"), Self.row("offer", other: true)], notify: [])
        engine.state.withLock { $0.fresh[ListingKey(account: "i1", mailbox: .priority)] = ThreadPage(threads: [Self.row("person")], nextPage: nil) }
        await app.refreshInbox()
        #expect(app.inboxThreads.map(\.id.thread) == ["person"])
        #expect(ids(app, ListingKey(account: "i1", mailbox: .other)) == ["offer"])
    }

    /// The half's own listing takes its time: what the inbox brought is shown meanwhile.
    @Test func theHalfShownDoesNotWaitForItsOwnListing() async {
        let (app, engine) = await started(merged: false)
        await app.selectAccount("i1")
        arrive(engine, [Self.row("person")], notify: [])
        let key = ListingKey(account: "i1", mailbox: .priority)
        let (gate, started) = (DispatchSemaphore(value: 0), AsyncStream<String>.makeStream())
        engine.state.withLock { state in
            state.refreshGate = gate
            state.refreshStarted = started.continuation
        }
        let refreshing = Task { await app.refresh(key) }
        var starts = started.stream.makeAsyncIterator()
        _ = await starts.next()
        gate.signal()
        // The inbox is through, and the half's own is on its way.
        _ = await starts.next()
        #expect(ids(app, key) == ["person"])
        engine.state.withLock { $0.refreshGate = nil }
        gate.signal()
        await refreshing.value
    }

    // MARK: From the device

    /// A half listed by itself some time ago, and the inbox since: opened offline, it shows
    /// what the inbox has.
    @Test(arguments: [false, true])
    func aHalfIsReadFromTheInboxKept(_ isMerged: Bool) async {
        let (app, engine) = await started(merged: isMerged)
        await app.selectAccount("i1")
        let inbox = [Self.row("new", at: 10), Self.row("offer", at: 9, other: true), Self.row("seen", at: 5)]
        let half = [Self.row("archived", at: 8), Self.row("seen", at: 5), Self.row("older", at: 2)]
        engine.state.withLock { state in
            state.cached[Self.inbox] = inbox
            state.allInboxes = inbox
            state.cached[ListingKey(account: "i1", mailbox: .priority)] = half
            state.every[.priority] = half
        }
        engine.fail("refreshMailbox", with: .Offline, times: 50)
        engine.fail("everyMailbox", with: .Offline, times: 50)
        app.listings = [:]
        await app.showInbox()
        #expect(app.inboxThreads.map(\.id.thread) == ["new", "seen", "older"])
    }

    // MARK: Messages one by one

    @Test func messagesOfTheHalfNotShownAreFetchedToo() async {
        let (app, engine) = await started()
        engine.state.withLock { $0.preferences.conversations = false }
        await app.loadPreferences()
        await app.rowsChanged()
        #expect(app.listsMessages(.inbox) && app.inboxKey == Self.focused)
        engine.state.withLock { state in
            state.messagePages[ListingKey(account: "i1", mailbox: .priority)] = ThreadPage(threads: [Self.row("m:person")], nextPage: nil)
            state.messagePages[ListingKey(account: "i1", mailbox: .other)] = ThreadPage(threads: [Self.row("m:offer", other: true)], nextPage: nil)
        }
        await app.refreshAll()
        #expect(ids(app, Self.focused) == ["m:person"])
        #expect(ids(app, Self.other) == ["m:offer"])
    }

    // MARK: Which half

    /// As the engine's `View::holds`.
    @Test(arguments: [
        (["INBOX"], true, false),
        (["INBOX", "CATEGORY_PERSONAL"], true, false),
        (["INBOX", "CATEGORY_UPDATES"], true, false),
        (["INBOX", "CATEGORY_PROMOTIONS"], false, true),
        (["INBOX", "CATEGORY_FORUMS"], false, true),
        (["INBOX", "CATEGORY_SOCIAL"], false, true),
        (["INBOX", "CATEGORY_PROMOTIONS", "CATEGORY_UPDATES"], true, false),
        (["INBOX", "SHARED"], false, false),
        (["CATEGORY_PROMOTIONS"], false, false),
        (["SENT"], false, false),
    ])
    func aConversationIsInOneHalf(_ labels: [String], _ isFocused: Bool, _ isOther: Bool) {
        #expect(SplitCategory.important.holdsHalf(labels) == isFocused)
        #expect(SplitCategory.other.holdsHalf(labels) == isOther)
        #expect(!SplitCategory.primary.holdsHalf(labels))
    }

    /// The demo's rows say the half they are in as the engine's do, where a choice put them too.
    @Test func theSampleNamesTheHalfItsMailIsIn() throws {
        let engine = SampleEngine()
        try engine.setFocusedInbox(on: true)
        func check() throws {
            for account in engine.accounts().map(\.id) {
                let inbox = try engine.cachedThreads(accountId: account, mailbox: .inbox)
                for half in SplitCategory.halves {
                    let listed = try engine.cachedThreads(accountId: account, mailbox: half.mailbox)
                    #expect(inbox.filter { half.holdsHalf($0.labels) }.map(\.id) == listed.map(\.id))
                }
            }
        }
        try check()
        let account = SampleData.personal.id
        let address = try #require(try engine.cachedThreads(accountId: account, mailbox: .priority).first?.senderAddress)
        try engine.chooseSenderCategory(accountId: account, address: address, category: .forums)
        try check()
        for kind in [SortedKind.newsletters, .promotions] { _ = try engine.setGoesToOther(kind: kind, on: false) }
        try check()
    }

    // MARK: Fixtures

    private static let inbox = ListingKey(account: "i1", mailbox: .inbox)

    /// Every inbox in Focused and Other, merged as on an iPhone with more than one account, or
    /// one account's at a time; both were shown, and are empty.
    private func started(merged: Bool = true, _ setUp: (inout FakeEngine.State) -> Void = { _ in }) async -> (AppModel, FakeEngine) {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap])
        engine.state.withLock { state in
            state.halved = true
            setUp(&state)
        }
        let app = Fixture.app(engine)
        app.inboxMergesAccounts = merged
        await app.start()
        await app.selectSplit(.other)
        await app.selectSplit(.important)
        // Notes where each account's mail is now.
        await app.checkForNewMail(canAsk: false)
        return (app, engine)
    }

    /// The IMAP account's inbox has `rows` now.
    private func arrive(_ engine: FakeEngine, _ rows: [MiradorCore.ThreadRow], more: String? = nil, notify: Set<String>) {
        let named = rows.filter { notify.contains($0.id) }
        engine.state.withLock { state in
            state.fresh[Self.inbox] = ThreadPage(threads: rows, nextPage: more)
            state.remote["i1"] = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
            state.changes["i1"] = SyncResult(
                cursor: "next", changedThreads: rows.map(\.id), newUnreadInbox: named.map(\.id), named: named, moreNew: 0,
                notify: true, expired: false
            )
        }
    }

    private static func row(_ id: String, at seconds: Int64 = 20, account: String = "i1", other: Bool = false) -> MiradorCore.ThreadRow {
        var row = Fixture.row(id, unread: true, at: 1_800_000_000 + seconds, labels: other ? ["INBOX", "CATEGORY_PROMOTIONS"] : ["INBOX"])
        row.accountId = account
        return row
    }

    private func ids(_ app: AppModel, _ key: ListingKey) -> [String]? {
        app.listings[key]?.threads.map(\.id.thread)
    }
}
