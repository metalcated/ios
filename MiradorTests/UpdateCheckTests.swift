import Foundation
import Synchronization
import Testing
@testable import Mirador

/// The check for a newer Mirador in the App Store: by itself when Mirador comes to the front,
/// at most every six hours, saying nothing of who asks, and told once for each version.
@MainActor
struct UpdateCheckTests {
    /// The App Store, as the tests have it.
    private nonisolated final class Store: Sendable {
        private struct State { var answer: String?; var asked: [URLRequest] = [] }
        private let state: Mutex<State>
        init(_ answer: String?) { state = Mutex(State(answer: answer)) }
        var asked: [URLRequest] { state.withLock { $0.asked } }
        func answers(_ answer: String?) { state.withLock { $0.answer = answer } }
        func take(_ request: URLRequest) throws -> Data {
            try state.withLock {
                $0.asked.append(request)
                guard let answer = $0.answer else { throw URLError(.notConnectedToInternet) }
                return Data(answer.utf8)
            }
        }
    }

    private final class Clock {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        func passes(_ time: TimeInterval) { now = now.addingTimeInterval(time) }
    }

    private static func app(_ version: String, needs system: String = "26.0") -> String {
        #"{"resultCount":1,"results":[{"version":"\#(version)","minimumOsVersion":"\#(system)","trackId":6853952145}]}"#
    }

    private static let none = #"{"resultCount":0,"results":[]}"#

    private let clock = Clock()
    private let defaults = UserDefaults(suiteName: "updates-\(UUID().uuidString)")!

    private func check(_ store: Store, version: String = "1.0") -> UpdateCheck {
        let clock = clock
        return UpdateCheck(version: version, system: "26.1.0", defaults: defaults, now: { clock.now }, answer: { try store.take($0) })
    }

    @Test func aNewerVersionIsFoundAndToldOnce() async {
        let store = Store(Self.app("1.2"))
        let updates = check(store)
        await updates.cameToFront()
        #expect(updates.found == "1.2")
        #expect(updates.last == .newer)
        #expect(updates.isNews)
        #expect(!updates.isChecking)

        updates.told()
        #expect(!updates.isNews)
        #expect(updates.found == "1.2", "Settings goes on offering it")
        clock.passes(UpdateCheck.every)
        await updates.cameToFront()
        #expect(store.asked.count == 2)
        #expect(!updates.isNews, "the same version is not told again")

        store.answers(Self.app("1.3"))
        clock.passes(UpdateCheck.every)
        await updates.cameToFront()
        #expect(updates.found == "1.3")
        #expect(updates.isNews)
    }

    @Test func itLooksAgainAfterSixHoursAndNotBefore() async {
        let store = Store(Self.app("1.0"))
        let updates = check(store)
        await updates.cameToFront()
        #expect(updates.last == .current)
        clock.passes(UpdateCheck.every - 1)
        await updates.cameToFront()
        #expect(store.asked.count == 1)
        clock.passes(1)
        await updates.cameToFront()
        #expect(store.asked.count == 2)
        // The person's own check looks at once.
        await updates.check()
        #expect(store.asked.count == 3)
        // A clock set back does not stop the checks.
        clock.passes(-86_400)
        await updates.cameToFront()
        #expect(store.asked.count == 4)
    }

    @Test func withoutAnAnswerItAsksAgainTheNextTime() async {
        let store = Store(nil)
        let updates = check(store)
        await updates.cameToFront()
        #expect(updates.last == .failed)
        #expect(updates.found == nil)
        store.answers("<html>")
        await updates.cameToFront()
        #expect(updates.last == .failed)
        store.answers(Self.app("1.2"))
        await updates.cameToFront()
        #expect(store.asked.count == 3)
        #expect(updates.found == "1.2")
        // Offline later on: what was found is still there to take.
        store.answers(nil)
        await updates.check()
        #expect(updates.found == "1.2")
        #expect(updates.last == .failed)
    }

    @Test func startedAnewItFindsTheWaitingVersionAgain() async {
        let store = Store(Self.app("1.2"))
        let first = check(store)
        await first.cameToFront()
        first.told()
        let second = check(store)
        await second.cameToFront()
        #expect(second.found == "1.2")
        #expect(!second.isNews)
        // Updated since: nothing waits, and it doesn't ask again before its time.
        let updated = check(store, version: "1.2")
        await updated.cameToFront()
        #expect(updated.found == nil)
        await updated.cameToFront()
        #expect(store.asked.count == 3)
    }

    @Test func beforeItIsInTheStoreNothingIsNewer() async {
        let updates = check(Store(Self.none))
        await updates.cameToFront()
        #expect(updates.last == .current)
        #expect(updates.found == nil)
    }

    @Test func aVersionThisSystemIsTooOldForIsNotOffered() throws {
        #expect(try UpdateCheck.newest(in: Data(Self.app("2.0", needs: "27.0").utf8), system: "26.1.0") == nil)
        #expect(try UpdateCheck.newest(in: Data(Self.app("2.0", needs: "26.1").utf8), system: "26.1.0") == "2.0")
    }

    @Test func versionsCompareNumberByNumber() {
        #expect(UpdateCheck.isNewer("0.1.1201", than: "0.1.13"))
        #expect(UpdateCheck.isNewer("1.10", than: "1.9"))
        #expect(UpdateCheck.isNewer("1.0.1", than: "1.0"))
        #expect(!UpdateCheck.isNewer("1.0", than: "1.0.0"))
        #expect(!UpdateCheck.isNewer("1.0", than: "1.1"))
        #expect(!UpdateCheck.isNewer("1.x", than: "1.0"))
        #expect(!UpdateCheck.isNewer("", than: "1.0"))
    }

    @Test func theQuestionSaysNothingOfWhoAsks() async throws {
        let store = Store(Self.none)
        await check(store, version: "1.2.3").check()
        let request = try #require(store.asked.first)
        #expect(request.url?.absoluteString == "https://itunes.apple.com/lookup?id=6853952145&t=1800000000")
        #expect(request.httpMethod == "GET")
        #expect(request.httpBody == nil)
        #expect(request.cachePolicy == .reloadIgnoringLocalCacheData)
        #expect(request.allHTTPHeaderFields == ["User-Agent": "Mozilla/5.0", "Accept-Language": "en"])
    }

    @Test func theWindowTellsOfItOnlyWithNothingInItsPlace() {
        let app = AppModel.sample()
        #expect(app.canTellOfUpdate)
        app.showsSettings = true
        #expect(!app.canTellOfUpdate)
        app.showsSettings = false
        app.show(Toast(icon: .check, text: "Done"))
        #expect(!app.canTellOfUpdate)
        app.dismissToast()
        #expect(app.canTellOfUpdate)
    }
}
