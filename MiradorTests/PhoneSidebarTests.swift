import Foundation
import MiradorCore
import Testing
@testable import Mirador

/// The phone's sidebar: how far it slides, how wide it is, where Settings offers it, and what
/// the Inbox lists as something is picked in it.
@MainActor
struct PhoneSidebarTests {
    // MARK: The panel

    @Test(arguments: [(0.2, 0.0, false), (0.6, 0.0, true), (0.2, 3.0, true), (0.9, -3.0, false), (0.6, -0.5, true)])
    func letGoItGoesTheWayItWasThrownElseTheNearer(_ progress: CGFloat, _ velocity: CGFloat, _ out: Bool) {
        #expect(PhoneSidebar.settlesOut(at: progress, velocity: velocity) == out)
    }

    @Test func aFingerMovesItNoFurtherThanItsEnds() {
        let sidebar = PhoneSidebar()
        sidebar.distance = 300
        sidebar.drag(by: 150)
        #expect(sidebar.isPresented)
        #expect(sidebar.progress == 0.5)
        sidebar.drag(by: 900)
        #expect(sidebar.progress == 1)
        sidebar.drag(by: -50)
        #expect(sidebar.progress == 0)
        #expect(!sidebar.isOut)
        sidebar.drag(by: 200)
        sidebar.drop(velocity: 0)
        #expect(sidebar.isOut)
    }

    @Test func aFingerThatNeverHeldItChangesNothing() {
        let sidebar = PhoneSidebar()
        sidebar.drop(velocity: 5000)
        #expect(!sidebar.isOut)
        #expect(!sidebar.isPresented)
    }

    @Test func thePageStillShowsBesideIt() {
        // An iPhone 17 Pro's, beside the slim sidebar and alone.
        #expect(PhoneSidebarPanel.width(screen: 402, start: SlimSidebar.width) == 298)
        #expect(PhoneSidebarPanel.width(screen: 402, start: 0) == RegularColumnWidths.sidebarWidth)
        // The narrowest iPhone, and before the window is measured.
        #expect(PhoneSidebarPanel.width(screen: 375, start: SlimSidebar.width) == 271)
        #expect(PhoneSidebarPanel.width(screen: 0, start: SlimSidebar.width) == 0)
    }

    // MARK: Settings

    @Test func everyIPhoneHasTheChoiceAndAnIPadOnlyInANarrowWindow() {
        #expect(PhoneNavigation.isOffered(window: CGSize(width: 402, height: 874), isPhone: true))
        // The Duo open: its cover follows it.
        #expect(PhoneNavigation.isOffered(window: CGSize(width: 951, height: 669), isPhone: true))
        #expect(PhoneNavigation.isOffered(window: CGSize(width: 375, height: 834), isPhone: false))
        #expect(!PhoneNavigation.isOffered(window: CGSize(width: 744, height: 1133), isPhone: false))
    }

    // MARK: What the Inbox lists

    private func app(_ accounts: [MiradorCore.Account]) async -> AppModel {
        let app = Fixture.app(FakeEngine(accounts: accounts))
        await app.start()
        return app
    }

    @Test func theFirstTimeItOpensOnAllInboxes() async {
        let app = await app([Fixture.gmail, Fixture.imap])
        #expect(!app.showsEveryAccount)
        app.openPhoneSidebar()
        #expect(app.showsEveryAccount)
        #expect(app.isInboxMerged)
        // Later, where it was left.
        await app.pickInSidebar("i1")
        app.openPhoneSidebar()
        #expect(!app.showsEveryAccount)
        #expect(!app.isInboxMerged)
    }

    @Test func withOneAccountThereAreNoAllInboxes() async {
        let app = await app([Fixture.gmail])
        app.openPhoneSidebar()
        #expect(!app.showsEveryAccount)
        #expect(!app.isInboxMerged)
        // With a second one there are, and it opens on them.
        let next = await self.app([Fixture.gmail, Fixture.imap])
        next.deviceDefaults = app.deviceDefaults
        next.openPhoneSidebar()
        #expect(next.isInboxMerged)
    }

    @Test func pickingAnAccountListsItsInboxAlone() async {
        let app = await app([Fixture.gmail, Fixture.imap])
        app.openPhoneSidebar()
        await app.pickInSidebar("i1")
        #expect(app.accountID == "i1")
        #expect(app.inboxKey == ListingKey(account: "i1", mailbox: .inbox))
        await app.pickInSidebar(nil)
        #expect(app.showsEveryAccount)
        #expect(app.isInboxMerged)
        // The account under All inboxes is still the one picked.
        #expect(app.accountID == "i1")
    }

    @Test func turnedOnItOpensOnWhatTheTabsListed() async {
        let app = await app([Fixture.gmail, Fixture.imap])
        app.inboxMergesAccounts = true
        app.openPhoneSidebarFromTabs()
        #expect(app.showsEveryAccount)
        await app.pickInSidebar("g1")
        app.openPhoneSidebar()
        #expect(!app.showsEveryAccount)
    }
}
