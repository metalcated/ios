import Foundation
import MiradorCore
import Synchronization
import Testing
@testable import Mirador

struct MailErrorTests {
    @Test(arguments: [
        (MiradorError.SignedOut(accountId: "a1"), MailError.signedOut(accountID: "a1")),
        (MiradorError.SignedOut(accountId: nil), MailError.signedOut(accountID: nil)),
        (.NeedsAppPassword(accountId: "a1", provider: .google), .needsAppPassword(accountID: "a1", provider: .google)),
        (.NeedsAppPassword(accountId: nil, provider: .yahoo), .needsAppPassword(accountID: nil, provider: .yahoo)),
        (.NeedsAppPassword(accountId: nil, provider: .aol), .needsAppPassword(accountID: nil, provider: .aol)),
        (.Offline, .offline),
        (.NotFound, .notFound),
        (.HistoryExpired, .historyExpired),
        (.NeedsFullAccess, .needsFullAccess),
        (.Busy, .busy),
        (.Keychain(message: "item locked"), .keychain),
        (.Invalid(message: "That is not an email address."), .invalid("That is not an email address.")),
        (.Failed(message: "The server closed the connection."), .failed("The server closed the connection.")),
    ])
    func mapsTheEnginesErrors(engine: MiradorError, app: MailError) {
        #expect(MailError(engine) == app)
    }

    @Test func keepsItsOwnAndHidesTheRest() {
        #expect(MailError(MailError.notConfigured(.microsoft)) == .notConfigured(.microsoft))
        guard case .failed = MailError(CocoaError(.fileNoSuchFile)) else {
            Issue.record("an unknown error is a plain failure")
            return
        }
    }

    @Test func theKeychainsWordsAreNeverShown() {
        #expect(!MailError(MiradorError.Keychain(message: "secret detail")).message.contains("secret detail"))
    }
}

struct EngineHostTests {
    @Test func waitsOutABusyServiceThenTellsWhatItSaid() async {
        let engine = FakeEngine(accounts: [Fixture.imap])
        engine.fail("readThread", with: .Busy, times: 99)
        let waited = Mutex<[Duration]>([])
        let host = EngineHost(engine: engine, oauth: Fixture.oauth, sleep: { wait in waited.withLock { $0.append(wait) } })
        await #expect(throws: MailError.busy) {
            try await host.call { try $0.readThread(accountId: "i1", threadId: "t1") }
        }
        #expect(waited.withLock { $0 } == EngineHost.busyWaits)
        #expect(engine.calls.count == EngineHost.busyWaits.count + 1)
    }

    @Test func aCallThatGetsThroughAfterABusyAnswerSucceeds() async throws {
        let engine = FakeEngine(accounts: [Fixture.imap])
        engine.fail("readThread", with: .Busy, times: 2)
        let host = EngineHost(engine: engine, oauth: Fixture.oauth, sleep: { _ in })
        let thread = try await host.call { try $0.readThread(accountId: "i1", threadId: "t1") }
        #expect(thread.messages.count == 1)
        #expect(engine.calls == ["read t1", "read t1", "read t1"])
    }

    @Test func otherFailuresAreNotTriedAgain() async {
        let engine = FakeEngine(accounts: [Fixture.imap])
        engine.fail("readThread", with: .Offline)
        let host = EngineHost(engine: engine, oauth: Fixture.oauth, sleep: { _ in Issue.record("no wait when offline") })
        await #expect(throws: MailError.offline) {
            try await host.call { try $0.readThread(accountId: "i1", threadId: "t1") }
        }
        #expect(engine.calls == ["read t1"])
    }
}

struct OAuthConfigTests {
    @Test func takesWellFormedIdsAndMakesTheRedirects() {
        let config = Fixture.oauth
        #expect(config.redirect(for: .google) == OAuthRedirect(
            scheme: "com.googleusercontent.apps.1234-abc",
            uri: "com.googleusercontent.apps.1234-abc:/oauth2redirect"
        ))
        #expect(config.redirect(for: .microsoft) == OAuthRedirect(scheme: "msauth.dev.metalcated.mirador", uri: "msauth.dev.metalcated.mirador://auth"))
        #expect(config.engineConfig.googleClientSecret == nil)
        #expect(config.engineConfig.push)
    }

    /// A build under one's own bundle id: Microsoft's redirect follows it, and without a push
    /// server a sign-in asks for nothing push needs.
    @Test func anotherBundleIdHasItsOwnRedirectAndNoPush() {
        let config = OAuthConfig(
            googleClientID: nil, microsoftClientID: "6731de76-14a6-49ae-97bc-6eba6914391e", bundleID: "com.example.mirador", canPush: false
        )
        #expect(config.redirect(for: .microsoft) == OAuthRedirect(scheme: "msauth.com.example.mirador", uri: "msauth.com.example.mirador://auth"))
        #expect(!config.engineConfig.push)
    }

    @Test(arguments: ["", "   ", "abc", "1234.apps.googleusercontent.com.evil", "$(GOOGLE_IOS_CLIENT_ID)", "a b.apps.googleusercontent.com"])
    func leavesGoogleOffForABadId(id: String) {
        let config = OAuthConfig(googleClientID: id, microsoftClientID: nil, bundleID: "dev.metalcated.mirador")
        #expect(config.googleClientID == nil)
        #expect(config.redirect(for: .google) == nil)
    }

    @Test func leavesMicrosoftOffForAnIdThatIsNotAGUID() {
        let config = OAuthConfig(googleClientID: nil, microsoftClientID: "not-a-guid", bundleID: "dev.metalcated.mirador")
        #expect(config.redirect(for: .microsoft) == nil)
        #expect(config.engineConfig.microsoftClientId == nil)
    }
}

struct KeychainSecretStoreTests {
    /// Items of their own, apart from the app's.
    private let store = KeychainSecretStore(service: "dev.metalcated.mirador.tests.\(UUID().uuidString)")

    @Test func keepsReplacesAndDeletesASecret() throws {
        let first = Data("first".utf8)
        try store.set(service: "mirador", account: "a1", secret: first)
        #expect(try store.get(service: "mirador", account: "a1") == first)
        let second = Data("second".utf8)
        try store.set(service: "mirador", account: "a1", secret: second)
        #expect(try store.get(service: "mirador", account: "a1") == second)
        try store.delete(service: "mirador", account: "a1")
        #expect(throws: SecretError.NotFound) { try store.get(service: "mirador", account: "a1") }
    }

    @Test func tellsAMissingItemFromAFailure() throws {
        #expect(throws: SecretError.NotFound) { try store.get(service: "mirador", account: "nobody") }
        #expect(throws: SecretError.NotFound) { try store.delete(service: "mirador", account: "nobody") }
    }

    @Test func keepsTheEnginesServicesApart() throws {
        try store.set(service: "mirador", account: "a1", secret: Data("one".utf8))
        try store.set(service: "other", account: "a1", secret: Data("two".utf8))
        #expect(try store.get(service: "mirador", account: "a1") == Data("one".utf8))
        #expect(try store.get(service: "other", account: "a1") == Data("two".utf8))
        try store.delete(service: "mirador", account: "a1")
        try store.delete(service: "other", account: "a1")
    }
}

struct DNSResolverTests {
    private func parse(_ bytes: [UInt8]) -> MxRecord? {
        MXRecordData.parse(bytes)
    }

    @Test func joinsATXTRecordsStrings() {
        let long = String(repeating: "a", count: 255)
        let bytes: [UInt8] = [UInt8(long.utf8.count)] + Array(long.utf8) + [5] + Array("; l=x".utf8)
        #expect(TXTRecordData.parse(bytes) == long + "; l=x")
        #expect(TXTRecordData.parse([0]) == "")
        // A length past the end is not a record.
        #expect(TXTRecordData.parse([9] + Array("v=BIMI1".utf8)) == nil)
    }

    @Test func readsAnMXRecord() {
        let bytes: [UInt8] = [0, 10, 2] + Array("mx".utf8) + [7] + Array("example".utf8) + [3] + Array("com".utf8) + [0]
        #expect(parse(bytes) == MxRecord(preference: 10, host: "mx.example.com"))
    }

    @Test func refusesWhatItCannotRead() {
        #expect(parse([0, 10]) == nil)
        // The null MX (no mail here) has no host.
        #expect(parse([0, 0, 0]) == nil)
        // A compression pointer, and a label running past the end.
        #expect(parse([0, 10, 0xC0, 0x0C]) == nil)
        #expect(parse([0, 10, 9, 0x6D, 0x78]) == nil)
    }
}

struct EngineFoldersTests {
    @Test func makesBothFoldersAndKeepsMailOutOfBackups() throws {
        let root = URL.temporaryDirectory.appending(path: "mirador-folders-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let folders = EngineFolders(data: root.appending(path: "data"), cache: root.appending(path: "cache"))
        try folders.prepare()
        let values = try folders.data.resourceValues(forKeys: [.isExcludedFromBackupKey, .isDirectoryKey])
        #expect(values.isDirectory == true)
        #expect(values.isExcludedFromBackup == true)
        #if !targetEnvironment(simulator)
        // The simulator has no Data Protection: checked on a device only.
        let attributes = try FileManager.default.attributesOfItem(atPath: folders.data.path(percentEncoded: false))
        #expect(attributes[.protectionKey] as? FileProtectionType == .completeUntilFirstUserAuthentication)
        #endif
        #expect(FileManager.default.fileExists(atPath: folders.cache.path(percentEncoded: false)))
    }
}
