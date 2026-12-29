import Foundation

/// The push server's address in this build, from Info.plist's `MiradorPushServer`
/// (`Config/Push.xcconfig`), in the app and its Notification Service Extension. Mirador's
/// server can only push to Mirador's own bundle id, so a build under another one has none
/// (`Config/Local.xcconfig`): nothing is registered, sign-ins ask for nothing push needs, and
/// new mail comes with the background refresh.
nonisolated enum PushAddress {
    static let bundled = checked(Bundle.main.object(forInfoDictionaryKey: "MiradorPushServer") as? String)

    /// The address when it is one the device may register at: https, with a host.
    static func checked(_ value: String?) -> String? {
        guard let value, let url = URL(string: value), url.scheme == "https", url.host()?.isEmpty == false else { return nil }
        return value
    }
}
