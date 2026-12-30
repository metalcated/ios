import Foundation
import MiradorCore
import Synchronization
import Testing
@testable import Mirador

/// Set up a computer: a code seen, the number shown, what is switched on sent, and every way it
/// comes to nothing, on the fake engine and a computer made here.
@MainActor
struct ComputerHandoverTests {
    private static let key = String(repeating: "A", count: 43)
    private static let code = "mirador-setup:4:\(key):9:192.168.1.20"
    private static let office = AskingComputer(name: "Office PC", number: "482 913")

    private static func item(
        _ id: String, calendar: Bool = false, there: Bool = false, again: Bool = false, with account: String? = nil
    ) -> ForComputer {
        ForComputer(id: id, name: "\(id)@example.org", calendar: calendar, there: there, signsInAgain: again, withAccount: account)
    }

    private func app(_ engine: FakeEngine) async -> AppModel {
        let app = Fixture.app(engine)
        await app.start()
        return app
    }

    private func engine(_ offered: [ForComputer], given: Result<Bool, PhoneSetupError> = .success(true)) -> FakeEngine {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { state in
            state.forComputer = offered
            state.given = given
        }
        return engine
    }

    private func handover(_ computer: FakeAskingComputer) -> ComputerHandover {
        ComputerHandover(look: .milliseconds(5)) { computer }
    }

    /// Waits for what a hand-over does in the background.
    private func until(_ what: () -> Bool) async {
        for _ in 0..<500 where !what() { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(what())
    }

    private func isAsking(_ handover: ComputerHandover) -> Bool {
        if case .asking = handover.step { true } else { false }
    }

    private func failure(_ handover: ComputerHandover) -> PhoneSetupError? {
        if case .failed(let error) = handover.step { error } else { nil }
    }

    @Test func whatIsSwitchedOnGoesOnceTheNumberWasCompared() async throws {
        let engine = engine([
            Self.item("ana"), Self.item("ben"), Self.item("here", there: true),
            Self.item("family", calendar: true),
        ])
        let app = await app(engine)
        let computer = FakeAskingComputer(Self.office)
        let handover = handover(computer)

        // Any other code is passed over.
        await handover.saw("https://mirador.example", for: app)
        guard case .looking = handover.step else {
            Issue.record("it left the camera")
            return
        }

        let asking = Task { await handover.saw(Self.code, for: app) }
        await until { isAsking(handover) }
        guard case .asking(let shown) = handover.step else { return }
        #expect(shown == Self.office)
        #expect(computer.code == Self.code)
        // All that is not there yet is switched on, and nothing went.
        #expect(handover.going.map(\.id) == ["ana", "ben", "family"])
        #expect(!engine.calls.contains { $0.hasPrefix("giveToComputer") })

        handover.pick(handover.offered[1], false)
        await handover.send(from: app)
        guard case .sent(Self.office, hasThem: true) = handover.step else {
            Issue.record("\(handover.step)")
            return
        }
        #expect(engine.calls.contains("giveToComputer ana family"))
        await asking.value
        // Leaving the page afterwards changes nothing.
        handover.end()
        guard case .sent = handover.step else {
            Issue.record("\(handover.step)")
            return
        }
    }

    @Test func aCalendarGoesOnlyWithTheMailAccountItSignsInWith() async {
        let engine = engine([
            Self.item("ana"), Self.item("here", there: true),
            Self.item("ana-calendar", calendar: true, with: "ana"), Self.item("here-calendar", calendar: true, with: "here"),
        ])
        let app = await app(engine)
        let handover = handover(FakeAskingComputer(Self.office))
        let asking = Task { await handover.saw(Self.code, for: app) }
        await until { isAsking(handover) }
        #expect(handover.going.map(\.id) == ["ana", "ana-calendar", "here-calendar"])
        handover.pick(handover.offered[0], false)
        #expect(!handover.canGo(handover.offered[2]))
        #expect(handover.going.map(\.id) == ["here-calendar"])
        // Switched on again, its calendar is as it was.
        handover.pick(handover.offered[0], true)
        #expect(handover.going.map(\.id) == ["ana", "ana-calendar", "here-calendar"])
        handover.end()
        await asking.value
    }

    @Test func withNothingSwitchedOnNothingIsSent() async {
        let engine = engine([Self.item("here", there: true)])
        let app = await app(engine)
        let computer = FakeAskingComputer(Self.office)
        let handover = handover(computer)
        let asking = Task { await handover.saw(Self.code, for: app) }
        await until { isAsking(handover) }
        #expect(handover.hasNothingNew)
        await handover.send(from: app)
        #expect(isAsking(handover))
        #expect(!engine.calls.contains { $0.hasPrefix("giveToComputer") })
        handover.end()
        #expect(computer.isCancelled)
        await asking.value
    }

    @Test func aComputerThatStopsWaitingAsksNoMore() async {
        let app = await app(engine([Self.item("ana")]))
        let computer = FakeAskingComputer(Self.office)
        let handover = handover(computer)
        let asking = Task { await handover.saw(Self.code, for: app) }
        await until { isAsking(handover) }
        computer.close()
        await asking.value
        #expect(failure(handover) == .Interrupted)
        // Back to the camera, for a new code.
        handover.again()
        guard case .looking = handover.step else {
            Issue.record("\(handover.step)")
            return
        }
    }

    @Test func eachWayToFailSaysSo() async {
        for error in [PhoneSetupError.NotACode, .Newer, .NotFound, .Interrupted] {
            let app = await app(engine([Self.item("ana")]))
            let handover = handover(FakeAskingComputer(Self.office, fails: error))
            await handover.saw(Self.code, for: app)
            #expect(failure(handover) == error)
            #expect(!error.helpGiving.isEmpty)
        }
    }

    @Test func aLostConnectionWhileSendingIsTold() async {
        // It went, and the computer said nothing back.
        for (given, hasThem) in [(Result<Bool, PhoneSetupError>.success(false), false as Bool?), (.failure(.Interrupted), nil)] {
            let app = await app(engine([Self.item("ana")], given: given))
            let handover = handover(FakeAskingComputer(Self.office))
            let asking = Task { await handover.saw(Self.code, for: app) }
            await until { isAsking(handover) }
            await handover.send(from: app)
            if case .sent(_, let has) = handover.step { #expect(has == hasThem) } else { #expect(hasThem == nil) }
            if hasThem == nil { #expect(failure(handover) == .Interrupted) }
            await asking.value
        }
    }

    @Test func aPageThatWentAwayMeanwhileShowsNothing() async {
        let engine = engine([Self.item("ana")])
        let app = await app(engine)
        let computer = FakeAskingComputer(Self.office, waits: true)
        let handover = handover(computer)
        let asking = Task { await handover.saw(Self.code, for: app) }
        await until { computer.code != nil }
        handover.end()
        #expect(computer.isCancelled)
        await asking.value
        #expect(!isAsking(handover))
        #expect(!engine.calls.contains("offeredToComputer"))
    }
}

/// A computer that shows a code and waits for accounts, until the test closes it.
private nonisolated final class FakeAskingComputer: ComputerSetup, @unchecked Sendable {
    private struct State {
        var code: String?
        var isOpen = true
        var isCancelled = false
    }

    private let state = Mutex(State())
    private let computer: AskingComputer
    private let error: PhoneSetupError?
    /// `connect` goes on until `cancel`.
    private let waits: Bool
    private let cancelled = DispatchSemaphore(value: 0)

    init(_ computer: AskingComputer, fails error: PhoneSetupError? = nil, waits: Bool = false) {
        self.computer = computer
        self.error = error
        self.waits = waits
        super.init(noHandle: NoHandle())
    }

    required init(unsafeFromHandle handle: UInt64) { fatalError("made without the engine") }

    var code: String? { state.withLock { $0.code } }
    var isCancelled: Bool { state.withLock { $0.isCancelled } }

    /// Its code ran out, or its page was left.
    func close() { state.withLock { $0.isOpen = false } }

    override func connect(code: String, deviceName: String) throws -> AskingComputer {
        state.withLock { $0.code = code }
        if waits { cancelled.wait() }
        if let error { throw error }
        return computer
    }

    override func isOpen() -> Bool { state.withLock { $0.isOpen && !$0.isCancelled } }

    override func cancel() {
        state.withLock { $0.isCancelled = true }
        cancelled.signal()
    }
}
