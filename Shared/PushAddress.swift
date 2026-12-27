import Foundation

/// The push server's address in this build, from Info.plist's `NimbraPushServer`
/// (`Config/Push.xcconfig`), in the app and its Notification Service Extension. Nimbra's
/// server can only push to Nimbra's own bundle id, so a build under another one has none
/// (`Config/Local.xcconfig`): nothing is registered, sign-ins ask for nothing push needs, and
/// new mail comes with the background refresh.
nonisolated enum PushAddress {
    static let bundled = checked(Bundle.main.object(forInfoDictionaryKey: "NimbraPushServer") as? String)

    /// The address when it is one the device may register at: https, with a host.
    static func checked(_ value: String?) -> String? {
        guard let value, let url = URL(string: value), url.scheme == "https", url.host()?.isEmpty == false else { return nil }
        return value
    }
}
