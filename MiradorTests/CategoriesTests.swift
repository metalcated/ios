import Foundation
import MiradorCore
import Testing
@testable import Mirador

/// Inbox categories: nothing changes until the person chooses, each account has its own, and
/// what is said of Gmail is only what is known.
@MainActor
struct CategoriesTests {
    // MARK: Before anything is chosen

    @Test func nothingChangesUntilAStyleIsChosen() async {
        let (app, engine) = await started()
        // Gmail too, whatever its own tabs are.
        #expect(app.splits("g1").isEmpty)
        #expect(app.splits("i1").isEmpty)
        #expect(app.categories["g1"]?.style == .off)
        #expect(app.inboxMailbox == .inbox)
        #expect(!app.sortsSender(id("g1", "t1")))
        #expect(!engine.calls.contains { call in
            ["setCategoryStyle", "setSortOnGmail", "setImportantOnly", "choose"].contains { call.hasPrefix($0) }
        })
    }

    // MARK: A style

    @Test func aStyleIsThatAccountsAlone() async {
        let (app, _) = await started()
        await app.setCategoryStyle(.importantOther, for: "i1")
        #expect(app.splits("i1") == [.important, .other])
        #expect(app.splits("g1").isEmpty)
        #expect(names(app, "i1") == ["Focused", "Other"])
    }

    @Test(arguments: ["g1", "i1"])
    func categoriesHaveTheSameNamesOnEveryAccount(_ account: String) async {
        let (app, _) = await started()
        await app.setCategoryStyle(.categories, for: account)
        #expect(app.splits(account) == [.primary, .updates, .promotions])
        #expect(names(app, account) == ["People", "Notifications", "Newsletters"])
    }

    @Test func theDemoHasCategoriesChosenOnItsGmailAccounts() throws {
        let engine = SampleEngine()
        for account in engine.accounts() {
            let style = try engine.inboxCategories(accountId: account.id).style
            #expect(style == (account.kind == .gmail ? .categories : .off))
        }
    }

    @Test func offIsOneListAndTheCategoryShownGivesWay() async {
        let (app, _) = await started(Self.divided)
        app.split = .updates
        #expect(app.shownSplit == .updates)
        await app.setCategoryStyle(.off, for: "g1")
        #expect(app.splits("g1").isEmpty)
        #expect(app.shownSplit == nil)
        #expect(app.inboxMailbox == .inbox)
    }

    @Test func aStyleThatCouldNotBeSetIsNotShown() async {
        let (app, engine) = await started(Self.divided)
        engine.fail("setCategoryStyle", with: .Failed(message: "no"), times: 5)
        await app.setCategoryStyle(.off, for: "g1")
        #expect(app.splits("g1").count == 3)
    }

    @Test func aCategorysCountIsItsLabelsTogether() async {
        let (app, engine) = await started(Self.divided)
        engine.state.withLock { state in
            state.counts["g1"] = [
                LabelCount(labelId: "CATEGORY_UPDATES", unread: 2, total: 2), LabelCount(labelId: "CATEGORY_FORUMS", unread: 1, total: 1),
                LabelCount(labelId: "CATEGORY_SOCIAL", unread: 4, total: 4),
            ]
        }
        await app.refreshInbox()
        #expect(app.count(SplitCategory.updates.mailbox, in: "g1") == 7)
    }

    // MARK: Sort on Gmail

    @Test func aStyleNeverTurnsOnSortingInGmail() async {
        let (app, engine) = await started()
        for style in [CategoryStyle.importantOther, .categories, .off] { await app.setCategoryStyle(style, for: "g1") }
        #expect(!engine.calls.contains { $0.hasPrefix("setSortOnGmail") })
        #expect(app.categories["g1"]?.sortOnGmail == false)
        await app.setSortsOnGmail(true, for: "g1")
        #expect(app.categories["g1"]?.sortOnGmail == true)
        // No other account has it.
        await app.setSortsOnGmail(true, for: "i1")
        #expect(!engine.calls.contains { $0.hasPrefix("setSortOnGmail i1") })
    }

    @Test func whatIsSaidOfGmailIsOnlyWhatIsKnown() {
        let ana = SenderSorting(account: "g1", name: "Ana", address: "ana@example.com", chosen: nil, choices: [.people, .newsletters], style: .categories)
        // Gmail's answer is not known: it is asked, never "moved".
        #expect(AppModel.sorted(ana, in: .newsletters, onGmail: true) == "Mirador will ask Gmail to keep mail from Ana in Newsletters.")
        #expect(AppModel.sorted(ana, in: .newsletters, onGmail: false) == "Mail from Ana now goes to Newsletters.")
        #expect(AppModel.sorted(ana, in: nil, onGmail: true) == "Mirador sorts mail from Ana by itself again.")
    }

    // MARK: Always show in…

    @Test func alwaysShowInIsOnlyWhereMiradorSorts() async {
        let (app, engine) = await started { $0.categories["i1"] = Self.sorted }
        #expect(app.sortsSender(id("i1", "t2")))
        #expect(!app.sortsSender(id("g1", "t1")))
        let sender = await app.senderSorting(id("i1", "t2"))
        #expect(sender?.address == "ben@example.com")
        #expect(sender?.chosen == nil)
        #expect(sender?.choices == [.people, .forums, .newsletters])
        guard let sender else { return }
        await app.alwaysShow(sender, in: .newsletters)
        #expect(engine.calls.contains("choose ben@example.com newsletters"))
        #expect(await app.senderSorting(id("i1", "t2"))?.chosen == .newsletters)
        await app.alwaysShow(sender, in: nil)
        #expect(engine.calls.contains("choose ben@example.com automatic"))
    }

    @Test func aChoiceThatCannotBeReadIsNotShownAsAutomatic() async {
        let (app, engine) = await started { $0.categories["i1"] = Self.sorted }
        engine.fail("senderCategory", with: .Failed(message: "no"), times: 5)
        #expect(await app.senderSorting(id("i1", "t2")) == nil)
    }

    @Test func aChoiceThatFailedSaysNothingWasDone() async throws {
        let (app, engine) = await started { $0.categories["i1"] = Self.sorted }
        let sender = try #require(await app.senderSorting(id("i1", "t2")))
        engine.fail("chooseSenderCategory", with: .Failed(message: "no"), times: 5)
        app.toast = nil
        await app.alwaysShow(sender, in: .people)
        #expect(app.toast == nil)
    }

    // MARK: Only important mail

    @Test func importantOnlyCountsOnlyWhileTheInboxIsDivided() async {
        let (app, _) = await started { $0.categories["o1"] = FakeEngine.categories(.importantOther) }
        #expect(!app.pushTellsTooMuch("o1"))
        await app.setImportantOnly(true, for: "o1")
        #expect(app.notifiesImportantOnly("o1"))
        // Its push is filled in by the extension, which cannot tell: the app's own check tells.
        #expect(app.pushTellsTooMuch("o1"))
        await app.setCategoryStyle(.off, for: "o1")
        #expect(!app.notifiesImportantOnly("o1"))
        #expect(!app.pushTellsTooMuch("o1"))
        // Gmail's push only wakes the app, and the engine leaves the rest out.
        await app.setCategoryStyle(.categories, for: "g1")
        await app.setImportantOnly(true, for: "g1")
        #expect(app.notifiesImportantOnly("g1"))
        #expect(!app.pushTellsTooMuch("g1"))
    }

    // MARK: Focused and Other

    @Test func oneSwitchDividesEveryInboxAndItOpensOnFocused() async {
        let (app, _) = await started()
        #expect(!app.isInboxHalved)
        await app.setFocusedInbox(true)
        #expect(app.focusedInbox && app.isInboxHalved)
        for account in ["g1", "i1", "o1"] { #expect(app.splits(account) == SplitCategory.halves) }
        #expect(app.shownSplit == .important)
        #expect(app.inboxListing?.isFresh == true)
        // The sidebar's Inbox comes back to it, and another account opens on it too.
        await app.selectSplit(.other)
        #expect(app.inboxMailbox == .other)
        await app.selectSplit(nil)
        #expect(app.inboxMailbox == .priority)
        await app.selectSplit(.other)
        await app.selectAccount("i1")
        #expect(app.shownSplit == .important)
        await app.setFocusedInbox(false)
        #expect(!app.focusedInbox && !app.isInboxHalved)
        #expect(app.inboxMailbox == .inbox)
        #expect(app.inboxListing?.isListed == true)
    }

    @Test func aSwitchThatWasRefusedGoesBack() async {
        let (app, engine) = await started()
        engine.fail("setFocusedInbox", with: .Failed(message: "no"), times: 5)
        await app.setFocusedInbox(true)
        #expect(!app.focusedInbox)
        #expect(app.alert != nil)
        #expect(app.inboxMailbox == .inbox)
    }

    @Test func oneAccountSetApartGivesTheWholeInboxBackToThemAll() async {
        let (app, _) = await started { $0.halved = true }
        app.inboxMergesAccounts = true
        #expect(app.inboxKey == .every(.priority))
        await app.setFocusedInbox(false, for: "i1")
        #expect(!app.isInboxHalved && app.focusedInbox)
        #expect(app.inboxKey == .allInboxes)
        // The others' halves are still there to pick.
        #expect(app.inboxSplits == SplitCategory.halves)
    }

    @Test func theSwitchForAllIsOffWithTheLastAccounts() async {
        let (app, engine) = await started()
        // One account alone: the switch for all shows on.
        await app.setFocusedInbox(true, for: "i1")
        #expect(app.focusedInbox && app.isFocused("i1") && !app.isFocused("g1"))
        #expect(app.focusedAccounts.map(\.id) == ["i1"])
        await app.setFocusedInbox(false, for: "i1")
        #expect(!app.focusedInbox && app.focusedAccounts.isEmpty)
        // As it is already: nothing is asked.
        await app.setFocusedInbox(false, for: "i1")
        #expect(engine.calls.count { $0.hasPrefix("setAccountFocused") } == 2)
        engine.fail("setAccountFocused", with: .Failed(message: "no"), times: 5)
        await app.setFocusedInbox(true, for: "i1")
        #expect(!app.focusedInbox && !app.isFocused("i1"))
    }

    /// A half never listed on this device is still loading, not Inbox zero: the inbox was just
    /// divided, and the server may take its time.
    @Test(arguments: [false, true])
    func aHalfNeverListedIsNotEmpty(_ merged: Bool) async throws {
        let (app, engine) = await started { $0.halved = true }
        app.inboxMergesAccounts = merged
        for account in ["g1", "i1", "o1"] { await app.refresh(ListingKey(account: account, mailbox: .inbox)) }
        await app.showInbox()
        let key = try #require(app.inboxKey)
        // Listed before, and nothing in it: known to be empty before the server answers.
        engine.fail("refreshMailbox", with: .Offline, times: 50)
        engine.fail("everyMailbox", with: .Offline, times: 50)
        app.listings = [:]
        await app.showInbox()
        #expect(app.listings[key]?.isListed == true)
        engine.state.withLock { $0.neverListed = [ListingKey(account: "g1", mailbox: .priority)] }
        app.listings = [:]
        await app.showInbox()
        #expect(app.listings[key]?.isListed == false)
    }

    // MARK: What goes to Other

    @Test func theStrengthAndTheKindsMoveTheKeptMailAtOnce() async {
        let (app, engine) = await started(Self.halves)
        await app.selectAccount("i1")
        await app.loadInboxSorting()
        #expect(app.inboxSorting == InboxSorting(strength: .balanced, newsletters: true, promotions: true, lists: true, receipts: false))
        #expect(app.inboxThreads.map(\.id.thread) == ["t2"])
        // The server is out of reach: what is kept here moves all the same.
        engine.fail("refreshMailbox", with: .Offline, times: 50)
        engine.state.withLock { $0.sortedAgain = Self.sortedAgain("t9") }
        await app.setSortingStrength(.strict)
        #expect(app.inboxSorting?.strength == .strict && app.inboxSorting?.receipts == true)
        #expect(app.inboxThreads.map(\.id.thread) == ["t9"])
        engine.state.withLock { $0.sortedAgain = Self.sortedAgain("t8") }
        await app.setGoesToOther(.lists, false)
        #expect(app.inboxSorting?.lists == false && app.inboxSorting?.newsletters == true)
        #expect(app.inboxThreads.map(\.id.thread) == ["t8"])
        // One set apart stays as it is when the strength changes; the rest follow it.
        await app.setSortingStrength(.balanced)
        #expect(app.inboxSorting == InboxSorting(strength: .balanced, newsletters: true, promotions: true, lists: false, receipts: false))
        // Every account that is Focused and Other was sorted again, each time.
        #expect(engine.calls.count { $0 == "sortInboxAgain i1" } == 3)
        #expect(engine.calls.count { $0 == "sortInboxAgain g1" } == 3)
    }

    @Test func aChoiceThatWasRefusedGoesBack() async {
        let (app, engine) = await started(Self.halves)
        await app.loadInboxSorting()
        engine.fail("setSortingStrength", with: .Failed(message: "no"), times: 5)
        engine.fail("setGoesToOther", with: .Failed(message: "no"), times: 5)
        await app.setSortingStrength(.strict)
        #expect(app.inboxSorting?.strength == .balanced && app.alert != nil)
        await app.setGoesToOther(.receipts, true)
        #expect(app.inboxSorting?.receipts == false)
        #expect(!engine.calls.contains { $0.hasPrefix("sortInboxAgain") })
    }

    @Test func aSenderChosenIsListedMovedAndSortedLikeAnyOther() async throws {
        let (app, engine) = await started(Self.halves)
        await app.selectAccount("i1")
        await app.alwaysShow(id("i1", "t2"), in: .other)
        await app.setFocusedInbox(false, for: "g1")
        await app.setFocusedInbox(false, for: "o1")
        await app.loadInboxSorting()
        let ben = try #require(app.chosenSenders.first)
        #expect(app.chosenSenders.count == 1 && ben.address == "ben@example.com" && ben.inOther)
        await app.keep(ben, inOther: false)
        #expect(engine.calls.contains("choose ben@example.com updates"))
        #expect(app.chosenSenders.map(\.inOther) == [false])
        // Picked again as it is: nothing is asked.
        let now = try #require(app.chosenSenders.first)
        await app.keep(now, inOther: false)
        #expect(engine.calls.count { $0.hasPrefix("choose") } == 2)
        await app.keep(now, inOther: nil)
        #expect(engine.calls.contains("choose ben@example.com automatic"))
        #expect(app.chosenSenders.isEmpty)
    }

    @Test func theSampleKeepsItsRulesAsTheEngineDoes() throws {
        let engine = SampleEngine()
        try engine.setFocusedInbox(on: true)
        #expect(try engine.setSortingStrength(strength: .strict).receipts)
        #expect(try !engine.setGoesToOther(kind: .receipts, on: false).receipts)
        #expect(try !engine.setSortingStrength(strength: .strict).receipts)
        // As Balanced has it by itself: from then on it follows the strength.
        #expect(try !engine.setSortingStrength(strength: .balanced).receipts)
        #expect(try engine.setSortingStrength(strength: .strict).receipts)
        let account = SampleData.personal.id
        let address = try #require(try engine.cachedThreads(accountId: account, mailbox: .priority).first?.senderAddress)
        try engine.chooseSenderCategory(accountId: account, address: address, category: .forums)
        #expect(engine.chosenSenders().map(\.inOther) == [true])
        #expect(try engine.cachedThreads(accountId: account, mailbox: .other).allSatisfy { $0.senderAddress == address })
        for id in engine.accounts().map(\.id) { try engine.setAccountFocused(accountId: id, on: false) }
        #expect(!engine.focusedInbox() && engine.chosenSenders().isEmpty)
    }

    @Test func focusedCountsWhatIsInNoCategory() async {
        let (app, _) = await started { state in
            state.halved = true
            state.counts["g1"] = [
                LabelCount(labelId: "INBOX", unread: 9, total: 20), LabelCount(labelId: "CATEGORY_PERSONAL", unread: 2, total: 3),
                LabelCount(labelId: "CATEGORY_PROMOTIONS", unread: 4, total: 8),
            ]
        }
        #expect(app.unreadCount(.important) == 5)
        #expect(app.unreadCount(.other) == 4)
    }

    @Test func theWholeInboxIsKeptUpToDateBehindFocused() async {
        let (app, engine) = await started { $0.halved = true }
        app.inboxCurrentSince = [:]
        let before = engine.calls.count { $0 == "refresh g1" }
        await app.refresh(ListingKey(account: "g1", mailbox: .priority))
        // Focused's, and all of the inbox: notifications and the copies in Sent go by it.
        #expect(engine.calls.count { $0 == "refresh g1" } == before + 2)
        #expect(app.inboxCurrentSince["g1"] != nil)
    }

    @Test func aSenderGoesToTheOtherHalfAndLeavesTheListAtOnce() async {
        let (app, engine) = await started(Self.halves)
        await app.selectAccount("i1")
        #expect(app.inboxThreads.map(\.id.thread) == ["t2"])
        #expect(app.movesSender(id("i1", "t2"), from: .important))
        #expect(!app.movesSender(id("i1", "t2"), from: .primary))
        engine.state.withLock { $0.cached[ListingKey(account: "i1", mailbox: .priority)] = [] }
        await app.alwaysShow(id("i1", "t2"), in: .other)
        #expect(engine.calls.contains("choose ben@example.com forums"))
        #expect(app.inboxThreads.isEmpty)
        #expect(app.toast?.text == "Mail from Ben now goes to Other.")
    }

    @Test func aConversationOfSeveralIsNotMovedForOneOfThem() async {
        let (app, _) = await started { state in
            Self.halves(&state)
            var row = Fixture.row("t2", from: "ben@example.com")
            row.senders = [MiradorCore.Person(name: "Ben", address: "ben@example.com"), MiradorCore.Person(name: "Jo", address: "jo@example.com")]
            for mailbox in [MiradorCore.Mailbox.inbox, .priority] { state.cached[ListingKey(account: "i1", mailbox: mailbox)] = [row] }
        }
        await app.selectAccount("i1")
        #expect(!app.movesSender(id("i1", "t2"), from: .important))
        #expect(app.sortsSender(id("i1", "t2")))
    }

    @Test func theSampleDividesEveryInboxAndBack() throws {
        let engine = SampleEngine()
        try engine.setFocusedInbox(on: true)
        for account in engine.accounts() { #expect(try engine.splits(account.id) == SplitCategory.halves) }
        try engine.setFocusedInbox(on: false)
        for account in engine.accounts() { #expect(try engine.splits(account.id).isEmpty) }
    }

    // MARK: Fixtures

    /// Focused and Other everywhere, Ben's mail in the IMAP account's Focused.
    private static func halves(_ state: inout FakeEngine.State) {
        state.halved = true
        state.categories["i1"] = FakeEngine.categories(.importantOther, choices: [.updates, .forums])
        state.cached[ListingKey(account: "i1", mailbox: .priority)] = [Fixture.row("t2", from: "ben@example.com")]
    }

    /// The IMAP account's Focused is `id` alone once sorted again, as the engine sorts it: the
    /// kept inbox with its halves.
    private static func sortedAgain(_ id: String) -> [ListingKey: [MiradorCore.ThreadRow]] {
        let rows = [Fixture.row(id, from: "ana@example.com")]
        return [ListingKey(account: "i1", mailbox: .inbox): rows, ListingKey(account: "i1", mailbox: .priority): rows]
    }

    private static let sorted = FakeEngine.categories(.categories, choices: [.people, .forums, .newsletters])

    /// The Gmail account's inbox divided in categories.
    private static func divided(_ state: inout FakeEngine.State) {
        state.categories["g1"] = FakeEngine.categories(.categories)
    }

    private func started(_ setUp: (inout FakeEngine.State) -> Void = { _ in }) async -> (AppModel, FakeEngine) {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap, Fixture.microsoft])
        engine.state.withLock { state in
            state.cached[ListingKey(account: "g1", mailbox: .inbox)] = [Fixture.row("t1", from: "ben@example.com")]
            state.cached[ListingKey(account: "i1", mailbox: .inbox)] = [Fixture.row("t2", from: "ben@example.com")]
            setUp(&state)
        }
        let app = Fixture.app(engine)
        await app.start()
        await app.refresh(ListingKey(account: "i1", mailbox: .inbox))
        return (app, engine)
    }

    private func id(_ account: String, _ thread: String) -> Mirador.MailThread.ID {
        Mirador.MailThread.ID(account: account, thread: thread)
    }

    private func names(_ app: AppModel, _ account: String) -> [String] {
        app.splits(account).map { String(localized: $0.title) }
    }
}
