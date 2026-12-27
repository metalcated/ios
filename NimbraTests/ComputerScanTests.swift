import Foundation
import NimbraCore
import Synchronization
import Testing
@testable import Nimbra

/// Scan code from computer: a code seen, the number shown, what came added, and what still
/// needs signing in to, on the fake engine and a computer made here.
@MainActor
struct ComputerScanTests {
    private static let code = "nimbra-setup:2:\(String(repeating: "A", count: 43)):9:127.0.0.1"

    private func app(_ engine: FakeEngine) async -> AppModel {
        let app = Fixture.app(engine)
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
        await scan.saw("https://nimbra.me", for: app)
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
        #expect(!engine.calls.contains("importSettingsBackup"))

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
        let calls = engine.calls.filter { ["importSettingsBackup", "keepPhoneSignIns"].contains($0) }
        #expect(calls == ["importSettingsBackup", "keepPhoneSignIns"])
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
        engine.fail("importSettingsBackup", with: .Invalid(message: "Not now."))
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

    init() { super.init(noHandle: NoHandle()) }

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
    override func calendars() -> [PhoneCalendar] {
        [PhoneCalendar(name: "Family", signedIn: true), PhoneCalendar(name: "ben@gmail.com", signedIn: false)]
    }
    override func cancel() { state.withLock { $0.isCancelled = true } }
}
