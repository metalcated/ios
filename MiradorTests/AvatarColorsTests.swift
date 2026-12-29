import Foundation
import MiradorCore
import Testing
@testable import Mirador

/// The colours picked behind people's initials.
@MainActor
struct AvatarColorsTests {
    @Test func aColourIsReadOnceForAnAddressInAnyCase() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.avatarColors["ana@x.test"] = "#4a86e8" }
        let app = Fixture.app(engine)
        await app.start()
        app.avatarColors.show("Ana@x.test")
        app.avatarColors.show("ana@x.test ")
        app.avatarColors.show("no address")
        await app.avatarColors.settled()
        #expect(engine.state.withLock { $0.avatarColorsAsked } == ["ana@x.test"])
        #expect(app.avatarColors.of("ANA@x.test") == "#4a86e8")
        // A backup brought other colours: read again.
        engine.state.withLock { $0.avatarColors = [:] }
        app.avatarColors.readAgain()
        await app.avatarColors.settled()
        #expect(app.avatarColors.of("ana@x.test") == nil)
    }

    @Test func aColourPickedShowsAtOnceAndGoesBackWhenRefused() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = Fixture.app(engine)
        await app.start()
        await app.setAvatarColor("ana@x.test", "#4a86e8")
        #expect(app.avatarColors.of("ana@x.test") == "#4a86e8")
        #expect(engine.state.withLock { $0.avatarColors } == ["ana@x.test": "#4a86e8"])
        engine.fail("setAvatarColor", with: .Invalid(message: "No."))
        await app.setAvatarColor("ana@x.test", nil)
        #expect(app.avatarColors.of("ana@x.test") == "#4a86e8")
        #expect(app.alert == .invalid("No."))
    }

    @Test func theUsersAliasesWearTheirAccountsColourOnlyOnVouchedMail() {
        let own = [["ana@gmail.com", "hello@ana.test"], ["ana@example.org"]]
        #expect(AvatarColors.address("Hello@ana.test", vouched: true, own: own) == "ana@gmail.com")
        #expect(AvatarColors.address("Hello@ana.test", vouched: false, own: own) == "Hello@ana.test")
        #expect(AvatarColors.address("ben@x.test", vouched: true, own: own) == "ben@x.test")
    }
}
