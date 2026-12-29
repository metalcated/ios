import Foundation
import MiradorCore
import Testing
@testable import Mirador

/// Remote images are held back unless asked for: the engine starts with Load remote images
/// on, which counts only once someone turned it on here, and each account has a switch of
/// its own. Both are in the backup.
@MainActor
struct ImageChoicesTests {
    private static let review = BackupReview(accounts: ["ana@gmail.com", "ana@outlook.com"], added: [], missing: [])

    /// An engine as one is before anyone chose: its Load remote images is on.
    private func engine(accounts: [MiradorCore.Account] = [Fixture.gmail, Fixture.microsoft]) -> FakeEngine {
        let engine = FakeEngine(accounts: accounts)
        engine.state.withLock {
            $0.preferences.loadImages = true
            $0.backup = Data(#"{"mirador":"settings"}"#.utf8)
            $0.backupReview = Self.review
        }
        return engine
    }

    private func started(_ engine: FakeEngine, keeping defaults: UserDefaults? = nil) async -> AppModel {
        let app = Fixture.app(engine)
        if let defaults { app.deviceDefaults = defaults }
        await app.start()
        await app.loadReadingOptions()
        return app
    }

    private func message(_ id: String = "m", authenticity: Authenticity = .pass, ownCopy: Bool = false, bin: MessageBin? = nil) -> Message {
        var message = Message(
            id: id, from: Person(name: "Mira", email: "mira@example.com"), to: [], date: .now, body: "", html: "<img src=https://a/x>",
            authenticity: authenticity, ownCopy: ownCopy
        )
        message.bin = bin
        return message
    }

    private func thread(_ account: Mirador.Account.ID) -> Mirador.MailThread.ID { MailThread.ID(account: account, thread: "t1") }

    private func importing(_ json: String, engineSays loadImages: Bool, _ engine: FakeEngine, into app: AppModel) async {
        // The engine takes the file's preferences: the fake is told what they are.
        engine.state.withLock { $0.preferences.loadImages = loadImages }
        await app.importSettingsBackup(PendingBackupImport(name: "Mirador Settings.json", bytes: Data(json.utf8), review: Self.review))
    }

    // MARK: Load remote images

    @Test func imagesNobodyAskedForAreTurnedOffOnce() async {
        let engine = engine()
        let app = await started(engine)
        #expect(!app.preferences.loadImages)
        #expect(!app.readingOptions.loadImages)
        #expect(!app.loadsImages(message(), in: thread("g1")))
        // The engine's own settings too, for a backup made of them.
        #expect(!engine.state.withLock { $0.preferences.loadImages })
    }

    @Test func settingsThatCouldNotBeReadLoadNothingAndAreLeftAlone() async {
        // The engine then starts over: no accounts, and Load remote images on.
        let engine = engine(accounts: [])
        let app = await started(engine)
        #expect(!app.preferences.loadImages)
        #expect(!app.readingOptions.loadImages)
        #expect(!engine.calls.contains("setPreferences"))
    }

    @Test func turnedOnItStaysOnUntilTurnedOff() async {
        let engine = engine()
        let app = await started(engine)
        await app.setPreference(\.loadImages, true)
        // An open conversation follows at once.
        #expect(app.loadsImages(message(), in: thread("g1")))

        let next = await started(engine, keeping: app.deviceDefaults)
        #expect(next.preferences.loadImages)
        #expect(next.loadsImages(message(), in: thread("g1")))
        await next.setPreference(\.loadImages, false)
        #expect(!next.loadsImages(message(), in: thread("g1")))

        // Off, an engine that starts over does not turn it on again.
        engine.state.withLock { $0.preferences.loadImages = true }
        let last = await started(engine, keeping: app.deviceDefaults)
        #expect(!last.preferences.loadImages)
        #expect(!last.readingOptions.loadImages)
    }

    @Test func turnedOnButRefusedItStaysOff() async {
        let engine = engine()
        let app = await started(engine)
        engine.fail("setPreferences", with: .Failed(message: "Disk full"))
        await app.setPreference(\.loadImages, true)
        #expect(app.alert != nil)
        #expect(!app.preferences.loadImages)
        #expect(!ImageChoices.isAsked(in: app.deviceDefaults))
        #expect(!app.loadsImages(message(), in: thread("g1")))
    }

    // MARK: Always load images in

    @Test func anAccountsOwnSwitchLoadsItsMailAlone() async {
        let engine = engine()
        let app = await started(engine)
        app.setLoadsImages(true, for: "g1")
        #expect(app.loadsImages(message(), in: thread("g1")))
        #expect(app.loadsImages(message(authenticity: .fail), in: thread("g1")))
        #expect(app.loadsImages(message(ownCopy: true), in: thread("g1")))
        #expect(!app.loadsImages(message(), in: thread("o1")))
        #expect(!app.preferences.loadImages)

        // Kept for the next launch, and turned off again.
        let next = await started(engine, keeping: app.deviceDefaults)
        #expect(next.imagesIn == ["g1"])
        #expect(next.loadsImages(message(), in: thread("g1")))
        next.setLoadsImages(false, for: "g1")
        #expect(!next.loadsImages(message(), in: thread("g1")))
        #expect(ImageChoices.accounts(in: next.deviceDefaults).isEmpty)
    }

    @Test func spamTrashAndSmimeWaitWhateverTheAccountsSwitchSays() async {
        let app = await started(engine())
        app.setLoadsImages(true, for: "g1")
        #expect(!app.loadsImages(message(bin: .spam), in: thread("g1")))
        #expect(!app.loadsImages(message(bin: .trash), in: thread("g1")))
        var sealed = message()
        sealed.security = SecurityFixture.security(nil, .decrypted, scheme: .smime)
        #expect(!app.loadsImages(sealed, in: thread("g1")))
    }

    @Test func removingAnAccountForgetsItsSwitch() async {
        let app = await started(engine())
        app.setLoadsImages(true, for: "g1")
        app.setLoadsImages(true, for: "o1")
        await app.removeAccount("g1")
        #expect(app.imagesIn == ["o1"])
        #expect(ImageChoices.accounts(in: app.deviceDefaults) == ["o1"])
    }

    // MARK: Backup

    @Test func theSwitchesGoOutByAddressAndComeBack() async throws {
        let from = await started(engine())
        from.setLoadsImages(true, for: "o1")
        let backup = try #require(await from.makeSettingsBackup())
        let file = try #require(try JSONSerialization.jsonObject(with: backup.bytes) as? [String: Any])
        let part = try #require((file["app"] as? [String: Any])?["images"] as? [String: Any])
        // As the Mac writes it: neither may change it alone.
        #expect(part["accounts"] as? [String: Bool] == ["ana@gmail.com": false, "ana@outlook.com": true])

        let engine = engine()
        let to = await started(engine)
        to.setLoadsImages(true, for: "g1")
        await importing(String(decoding: backup.bytes, as: UTF8.self), engineSays: false, engine, into: to)
        #expect(to.imagesIn == ["o1"])
        #expect(ImageChoices.accounts(in: to.deviceDefaults) == ["o1"])
    }

    @Test func aFileSetsOnlyTheAccountsItNames() async {
        let engine = engine()
        let app = await started(engine)
        app.setLoadsImages(true, for: "o1")
        await importing(
            #"{"app":{"images":{"accounts":{" ANA@gmail.com":true,"someone@example.com":true,"ana@outlook.com":"no"}}}}"#,
            engineSays: false, engine, into: app
        )
        #expect(app.imagesIn == ["g1", "o1"])
    }

    @Test func aFileFromBeforeNeverTurnsImagesOn() async {
        let engine = engine()
        let app = await started(engine)
        let old = #"{"preferences":{"load_images":true}}"#
        await importing(old, engineSays: true, engine, into: app)
        #expect(!app.preferences.loadImages)
        #expect(!app.readingOptions.loadImages)
        #expect(!engine.state.withLock { $0.preferences.loadImages })

        // On here already, it stays on; a file that says off turns it off.
        await app.setPreference(\.loadImages, true)
        await importing(old, engineSays: true, engine, into: app)
        #expect(app.preferences.loadImages)
        await importing(#"{"preferences":{"load_images":false}}"#, engineSays: false, engine, into: app)
        #expect(!app.preferences.loadImages)
        #expect(!ImageChoices.isAsked(in: app.deviceDefaults))
    }

    @Test func aFileFromSinceTurnsImagesOnWhenItSaysSo() async {
        let engine = engine()
        let app = await started(engine)
        await importing(#"{"preferences":{"load_images":true},"app":{"images":{"accounts":{}}}}"#, engineSays: true, engine, into: app)
        #expect(app.preferences.loadImages)
        #expect(app.readingOptions.loadImages)
        #expect(ImageChoices.isAsked(in: app.deviceDefaults))
    }
}
