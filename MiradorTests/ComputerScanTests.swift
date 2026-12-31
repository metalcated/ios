import Foundation
import MiradorCore
import Synchronization
import Testing
@testable import Mirador

/// Scan code from computer: a code seen, the number shown, what came added, and what still
/// needs signing in to, on the fake engine and a computer made here.
@MainActor
struct ComputerScanTests {
    private static let code = "mirador-setup:2:\(String(repeating: "A", count: 43)):9:127.0.0.1"

    fileprivate nonisolated static let mac = PhoneComputer(id: "mac", name: "Ana’s Mac")

    private func app(_ engine: FakeEngine) async -> AppModel {
        let app = Fixture.app(engine)
        // The computer listens again at once.
        app.clock = AppClock(now: { .now }, sleep: { _ in try await Task.sleep(for: .milliseconds(1)) })
        await app.start()
        return app
    }

    /// Waits for what a scan does in the background.
    private func until(_ what: () -> Bool) async {
        for _ in 0..<500 where !what() { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(what())
    }

    private func number(_ scan: ComputerScan) -> String? {
        if case .asking(let number) = scan.step { number } else { nil }
    }

    private func offer(_ scan: ComputerScan) -> ComputerOffer? {
        if case .review(let offer) = scan.step { offer } else { nil }
    }

    private func added(_ scan: ComputerScan) -> ComputerAccounts? {
        if case .added(let added) = scan.step { added } else { nil }
    }

    private func failure(_ scan: ComputerScan) -> PhoneSetupError? {
        if case .failed(let error) = scan.step { error } else { nil }
    }

    @Test func aScannedComputersAccountsAreReviewedThenAddedSignedIn() async throws {
        let engine = FakeEngine(accounts: [])
        engine.state.withLock { state in
            state.backupReview = BackupReview(accounts: [], added: ["ana@example.org", "ben@gmail.com"], missing: ["old@outlook.com"])
            state.backupKind = .imap
            state.appPasswords = ["added-ben@gmail.com": .google]
            state.signedOut = ["added-ben@gmail.com"]
            state.phoneSignIns = { id in
                PhoneSignIns(accounts: [id("ana@example.org")].compactMap(\.self), calendars: ["c1"], calendarsToSignIn: [], calendarsLeftOut: ["ben@gmail.com"])
            }
        }
        let app = await app(engine)
        #expect(app.phase == .welcome)
        let computer = FakeComputer()
        let scan = ComputerScan { computer }

        // Any other code is passed over.
        await scan.saw("https://mirador.example", for: app)
        if case .looking = scan.step {} else { Issue.record("it left the camera") }

        let scanning = Task { await scan.saw(Self.code, for: app) }
        await until { number(scan) == "482 913" }
        #expect(computer.code == Self.code)
        computer.answer(.success(Data("settings".utf8)))
        await scanning.value
        let offer = try #require(offer(scan))
        #expect(offer.isSignedIn("Ana@Example.org"))
        #expect(!offer.isSignedIn("ben@gmail.com"))
        #expect(offer.calendars == [PhoneCalendar(name: "Family", signedIn: true), PhoneCalendar(name: "ben@gmail.com", signedIn: false)])
        // Nothing is here before Add.
        #expect(app.accounts.isEmpty)
        #expect(!engine.calls.contains("importComputerSettings"))
        // The computer heard first what is here, and this device will be paired with it.
        #expect(engine.calls.contains("tellPhoneSetup"))
        #expect(offer.computer == Self.mac)
        #expect(!offer.isInUse)

        await scan.add(to: app)
        let added = try #require(added(scan))
        #expect(engine.state.withLock { $0.backupRead } == Data("settings".utf8))
        #expect(app.phase == .signedIn)
        #expect(added.accounts == ["added-ana@example.org", "added-ben@gmail.com"])
        #expect(added.missing == ["old@outlook.com"])
        #expect(added.calendarsLeftOut == ["ben@gmail.com"])
        // Google's account waits for its app password.
        #expect(app.signedOut == ["added-ben@gmail.com"])
        #expect(app.appPasswords == ["added-ben@gmail.com": .google])
        // The sign-ins go in once their accounts are there.
        let calls = engine.calls.filter { ["importComputerSettings", "keepPhoneSignIns", "newFromComputers"].contains($0) }
        // Then the computer hears what is here now.
        #expect(calls == ["importComputerSettings", "keepPhoneSignIns", "newFromComputers"])
        #expect(added.computer == Self.mac)
        #expect(app.pairedComputers == [Self.mac])
    }

    @Test func aDeviceInUseGetsOnlyWhatIsNewAndKeepsItsPlace() async throws {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { state in
            state.backupReview = BackupReview(accounts: ["ana@gmail.com"], added: ["ana@example.org"], missing: [])
            state.backupKind = .imap
            state.phoneSignIns = { id in
                PhoneSignIns(accounts: [id("ana@example.org")].compactMap(\.self), calendars: [], calendarsToSignIn: [], calendarsLeftOut: [])
            }
        }
        let app = await app(engine)
        let images = app.imagesIn
        let computer = FakeComputer()
        computer.answer(.success(Data(#"{"accounts":[{"email":"ana@gmail.com","loadImages":true}]}"#.utf8)))
        let scan = ComputerScan { computer }
        await scan.saw(Self.code, for: app)
        let offer = try #require(offer(scan))
        #expect(offer.isInUse)
        #expect(!offer.hasNothingNew)

        await scan.add(to: app)
        let added = try #require(added(scan))
        // The one that was here is not among what came, and nothing about it changed.
        #expect(added.accounts == ["added-ana@example.org"])
        #expect(app.allAccounts.map(\.id) == ["g1", "added-ana@example.org"])
        #expect(app.accountID == "g1")
        #expect(app.signedOut.isEmpty)
        #expect(app.imagesIn == images)
    }

    @Test func withNothingNewTheScanOnlyPairs() async throws {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.backupReview = BackupReview(accounts: [], added: [], missing: []) }
        let app = await app(engine)
        let computer = FakeComputer(calendars: [])
        computer.answer(.success(Data()))
        let scan = ComputerScan { computer }
        await scan.saw(Self.code, for: app)
        // No Add to tap: there is nothing to add.
        let added = try #require(added(scan))
        #expect(added.accounts.isEmpty)
        #expect(added.wasInUse)
        #expect(added.computer == Self.mac)
        #expect(app.pairedComputers == [Self.mac])
        #expect(app.accounts.map(\.id) == ["g1"])
    }

    @Test func anOlderComputerDoesNotPair() async throws {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.backupReview = BackupReview(accounts: ["ana@gmail.com"], added: [], missing: []) }
        let app = await app(engine)
        let computer = FakeComputer(calendars: [], pairsWith: nil)
        computer.answer(.success(Data()))
        let scan = ComputerScan { computer }
        await scan.saw(Self.code, for: app)
        #expect(offer(scan) != nil)
        await scan.add(to: app)
        #expect(added(scan)?.computer == nil)
        #expect(app.pairedComputers.isEmpty)
        #expect(!engine.calls.contains("newFromComputers"))
    }

    @Test func theCodeOfAComputerWithoutAccountsIsNotAskedForAny() async {
        let app = await app(FakeEngine(accounts: []))
        let computer = FakeComputer()
        let scan = ComputerScan { computer }
        await scan.saw("mirador-setup:4:\(String(repeating: "A", count: 43)):9:192.168.1.20", for: app)
        guard case .asksForAccounts = scan.step else {
            Issue.record("\(scan.step)")
            return
        }
        #expect(computer.code == nil)
        scan.again()
        guard case .looking = scan.step else {
            Issue.record("\(scan.step)")
            return
        }
    }

    // MARK: What a paired computer sends later

    @Test func anAccountSentLaterComesSignedInAndIsTold() async throws {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { state in
            state.computers = [Self.mac]
            state.backupKind = .imap
            state.addedLater = ["ana@example.org", "ben@example.org"]
            state.signedOut = ["added-ben@example.org"]
            state.fromComputers = { id in
                [FromComputer(
                    computer: Self.mac, added: ["ana@example.org", "ben@example.org"], missing: [],
                    signIns: PhoneSignIns(accounts: [id("ana@example.org")].compactMap(\.self), calendars: [], calendarsToSignIn: [], calendarsLeftOut: [])
                )]
            }
        }
        let app = await app(engine)
        let shown = app.accountID
        let news = try #require(await app.askComputers())
        #expect(news.contains("Mac"))
        #expect(news.contains("ana@example.org") && news.contains("ben@example.org"))
        #expect(app.allAccounts.map(\.id) == ["g1", "added-ana@example.org", "added-ben@example.org"])
        #expect(app.signedOut == ["added-ben@example.org"])
        #expect(app.accountID == shown)
        // Nothing the next time, which is the usual answer.
        #expect(await app.askComputers() == nil)
        #expect(app.alert == nil)
    }

    @Test func googlesCalendarsLeftThereAreToldApartFromAccountsThatStay() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { state in
            state.computers = [Self.mac]
            state.fromComputers = { _ in
                [FromComputer(
                    computer: Self.mac, added: [], missing: ["old@outlook.com"],
                    signIns: PhoneSignIns(accounts: [], calendars: [], calendarsToSignIn: [], calendarsLeftOut: ["ben@gmail.com"])
                )]
            }
        }
        #expect(await app(engine).askComputers() == """
        Google’s calendars need an app password here. Add those of ben@gmail.com in Calendar, under Calendars. \
        This version of Mirador has no way to sign in to old@outlook.com, so it stayed on the computer.
        """)
    }

    @Test func theComputersAreAskedWhileTheAppIsInFrontAndOnlyWhenThereAreAny() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = await app(engine)
        let clock = TestClock()
        app.clock = clock.clock
        let asked = { engine.calls.count { $0 == "newFromComputers" } }
        let following = Task { await app.followComputers() }
        await until { clock.sleeping > 0 }
        #expect(asked() == 0)

        engine.state.withLock { $0.computers = [Self.mac] }
        await app.loadComputers()
        clock.advance(by: AppModel.computerWait)
        await until { asked() == 1 }
        await until { clock.sleeping > 0 }
        clock.advance(by: AppModel.computerWait)
        await until { asked() == 2 }
        following.cancel()
        await following.value
    }

    @Test func whatAComputerSentIsSaidOverSettingsToo() async throws {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { state in
            state.computers = [Self.mac]
            state.backupKind = .imap
            state.addedLater = ["ben@example.org"]
            state.fromComputers = { _ in
                [FromComputer(
                    computer: Self.mac, added: ["ben@example.org"], missing: [],
                    signIns: PhoneSignIns(accounts: [], calendars: [], calendarsToSignIn: [], calendarsLeftOut: [])
                )]
            }
        }
        let app = await app(engine)
        app.clock = TestClock().clock
        app.showsSettings = true
        let following = Task { await app.followComputers() }
        await until { app.toast != nil }
        #expect(app.settingsToast?.text.contains("ben@example.org") == true)
        // Never twice.
        #expect(app.windowToast == nil)
        app.showsSettings = false
        #expect(app.windowToast?.text.contains("ben@example.org") == true)
        following.cancel()
        await following.value
    }

    @Test func aRemovedComputerIsAskedNoMoreAndItsAccountsStay() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.computers = [Self.mac] }
        let app = await app(engine)
        await app.loadComputers()
        await app.forgetComputer(Self.mac)
        #expect(engine.calls.contains("forgetComputer mac"))
        #expect(app.pairedComputers.isEmpty)
        #expect(app.accounts.count == 1)
    }

    @Test func aComputerThatSaysNoLeavesNothingAndTheNextCodeIsAnotherScan() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = await app(engine)
        let first = FakeComputer(), second = FakeComputer()
        let computers = Mutex([first, second])
        let scan = ComputerScan { computers.withLock { $0.removeFirst() } }

        first.answer(.failure(.Interrupted))
        await scan.saw(Self.code, for: app)
        #expect(failure(scan) == .Interrupted)
        #expect(app.accounts.count == 1)
        #expect(app.alert == nil)
        // A code still in view is not taken again until asked.
        await scan.saw(Self.code, for: app)
        #expect(second.code == nil)

        scan.again()
        second.answer(.failure(.NotFound))
        await scan.saw(Self.code, for: app)
        #expect(failure(scan) == .NotFound)
    }

    @Test func leavingThePageTellsTheComputerAndTakesNothingAfter() async {
        let engine = FakeEngine(accounts: [])
        engine.state.withLock { $0.backupReview = BackupReview(accounts: [], added: ["ana@example.org"], missing: []) }
        let app = await app(engine)
        let computer = FakeComputer()
        let scan = ComputerScan { computer }
        let scanning = Task { await scan.saw(Self.code, for: app) }
        await until { number(scan) != nil }
        scan.end()
        #expect(computer.isCancelled)
        computer.answer(.success(Data()))
        await scanning.value
        #expect(offer(scan) == nil)
        #expect(app.accounts.isEmpty)
    }

    @Test func settingsThatAreRefusedKeepTheReviewUp() async {
        let engine = FakeEngine(accounts: [])
        engine.state.withLock { $0.backupReview = BackupReview(accounts: [], added: ["ana@example.org"], missing: []) }
        let app = await app(engine)
        let computer = FakeComputer()
        computer.answer(.success(Data()))
        let scan = ComputerScan { computer }
        await scan.saw(Self.code, for: app)
        engine.fail("importComputerSettings", with: .Invalid(message: "Not now."))
        await scan.add(to: app)
        #expect(offer(scan) != nil)
        #expect(app.alert == .invalid("Not now."))
        #expect(!engine.calls.contains("keepPhoneSignIns"))
    }
}

/// A computer that shows a code: it asks its user, with a number, until the test answers.
private nonisolated final class FakeComputer: PhoneSetup, @unchecked Sendable {
    private struct State {
        var code: String?
        var isAsking = false
        var isCancelled = false
        var answer: Result<Data, PhoneSetupError>?
    }

    private let state = Mutex(State())
    private let answered = DispatchSemaphore(value: 0)

    private let gives: [PhoneCalendar]
    private let pairsWith: PhoneComputer?

    init(
        calendars: [PhoneCalendar] = [PhoneCalendar(name: "Family", signedIn: true), PhoneCalendar(name: "ben@gmail.com", signedIn: false)],
        pairsWith: PhoneComputer? = ComputerScanTests.mac
    ) {
        gives = calendars
        self.pairsWith = pairsWith
        super.init(noHandle: NoHandle())
    }

    required init(unsafeFromHandle handle: UInt64) { fatalError("made without the engine") }

    var code: String? { state.withLock { $0.code } }
    var isCancelled: Bool { state.withLock { $0.isCancelled } }

    func answer(_ answer: Result<Data, PhoneSetupError>) {
        state.withLock { $0.answer = answer }
        answered.signal()
    }

    override func receive(code: String, deviceName: String) throws -> Data {
        state.withLock { state in
            state.code = code
            state.isAsking = true
        }
        answered.wait()
        return try state.withLock { state in
            state.isAsking = false
            return state.answer ?? .failure(.Cancelled)
        }.get()
    }

    override func number() -> String? { state.withLock { $0.isAsking ? "482 913" : nil } }
    override func signedIn() -> [String] { ["ana@example.org"] }
    override func calendars() -> [PhoneCalendar] { gives }
    override func computer() -> PhoneComputer? { pairsWith }
    override func cancel() { state.withLock { $0.isCancelled = true } }
}
