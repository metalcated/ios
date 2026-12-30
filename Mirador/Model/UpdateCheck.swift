import Foundation
import Observation

/// Looks for a newer Mirador in the App Store, where every iPhone and iPad gets it: each time
/// Mirador comes to the front, at most every six hours, as on the computers. It has no switch
/// and only says that a version is there; the App Store (or TestFlight) installs it.
///
/// The question is Mirador's own number in the store. It names no person, device or version,
/// and the answer goes nowhere but the screen.
@Observable
final class UpdateCheck {
    /// Mirador Mail's number in the App Store.
    nonisolated static let appID = "6853952145"
    /// Its page there, which a newer version is taken from.
    nonisolated static let page = URL(string: "https://apps.apple.com/app/id\(appID)")!
    nonisolated static let every: TimeInterval = 6 * 60 * 60

    nonisolated enum Outcome: Equatable, Sendable {
        case current, newer, failed
    }

    /// The newer version that is there to take.
    private(set) var found: String?
    private(set) var isChecking = false
    /// How the last check ended; nil before the first.
    private(set) var last: Outcome?
    /// `found` has not been told over the mail yet (`UpdateNotice`).
    private(set) var isNews = false

    /// The app's own.
    static let app: UpdateCheck = {
        let system = ProcessInfo.processInfo.operatingSystemVersion
        return UpdateCheck(
            version: Bundle.main.version, system: "\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)",
            defaults: .standard
        )
    }()

    @ObservationIgnored private let version: String
    @ObservationIgnored private let system: String
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let answer: @Sendable (URLRequest) async throws -> Data

    init(
        version: String, system: String, defaults: UserDefaults, now: @escaping () -> Date = { Date() },
        answer: @escaping @Sendable (URLRequest) async throws -> Data = UpdateCheck.ask
    ) {
        self.version = version
        self.system = system
        self.defaults = defaults
        self.now = now
        self.answer = answer
    }

    /// When a check last got an answer, whether it was a newer version, and the last one told.
    private nonisolated enum Key {
        static let last = "updateLastAnswer"
        static let waiting = "updateWaiting"
        static let told = "updateTold"
    }

    /// Mirador came to the front: looks again when the last answer is six hours old.
    func cameToFront() async {
        // Never less than nothing: a clock set back must not stop the checks.
        let age = now().timeIntervalSince1970 - defaults.double(forKey: Key.last)
        let isRecent = (0..<Self.every).contains(age)
        // Started anew since a newer version was found: asked again, so Settings offers it.
        let isLost = found == nil && defaults.bool(forKey: Key.waiting)
        if !isRecent || isLost { await check() }
    }

    /// Looks now, as About's Check for updates does.
    func check() async {
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        do {
            let newest = try await Self.newest(in: answer(Self.request(at: now())), system: system)
            found = newest.flatMap { Self.isNewer($0, than: version) ? $0 : nil }
            last = found == nil ? .current : .newer
            isNews = found != nil && defaults.string(forKey: Key.told) != found
            defaults.set(now().timeIntervalSince1970, forKey: Key.last)
            defaults.set(found != nil, forKey: Key.waiting)
        } catch {
            // Offline, or no answer: asked again the next time Mirador comes to the front.
            last = .failed
        }
    }

    /// The newer version was told over the mail: once for each. Settings goes on offering it.
    func told() {
        guard let found else { return }
        defaults.set(found, forKey: Key.told)
        isNews = false
    }

    #if DEBUG
    /// Debug builds show a version that isn't there, for screenshots: `-UpdateFound 9.9`.
    func pretend(_ version: String) {
        found = version
        last = .newer
        isNews = true
    }
    #endif
}

// MARK: The App Store's answer

nonisolated extension UpdateCheck {
    struct NoAnswer: Error {}

    /// The App Store's lookup of Mirador, past every cache: Apple's servers keep answers by
    /// address, so the time is part of it. In place of the system's own words about the app
    /// and its version, what every browser says.
    static func request(at time: Date) -> URLRequest {
        var address = URLComponents(string: "https://itunes.apple.com/lookup")!
        address.queryItems = [
            URLQueryItem(name: "id", value: appID),
            URLQueryItem(name: "t", value: String(Int(time.timeIntervalSince1970))),
        ]
        var request = URLRequest(url: address.url!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        return request
    }

    @concurrent static func ask(_ request: URLRequest) async throws -> Data {
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw NoAnswer() }
        return data
    }

    /// The version in the store, or nil while Mirador isn't there yet or when this device's
    /// system (`system`) is too old for it.
    static func newest(in answer: Data, system: String) throws -> String? {
        guard let app = try JSONDecoder().decode(Lookup.self, from: answer).results.first else { return nil }
        if let needs = app.minimumOsVersion, isNewer(needs, than: system) { return nil }
        return app.version
    }

    /// Whether `a` is a newer version than `b`, number by number: 0.1.1201 is newer than 0.1.13.
    static func isNewer(_ a: String, than b: String) -> Bool {
        guard let a = numbers(a), let b = numbers(b) else { return false }
        for place in 0..<max(a.count, b.count) {
            let left = place < a.count ? a[place] : 0
            let right = place < b.count ? b[place] : 0
            if left != right { return left > right }
        }
        return false
    }

    private static func numbers(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        return parts.contains(nil) ? nil : parts.compactMap(\.self)
    }

    private nonisolated struct Lookup: Decodable {
        struct App: Decodable {
            let version: String
            let minimumOsVersion: String?
        }

        let results: [App]
    }
}
