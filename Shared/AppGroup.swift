import Foundation

/// The App Group the app and its Notification Service Extension share
/// (`com.apple.security.application-groups` in both targets' entitlements). It holds no
/// mail: the notification ledger (account and thread ids with a time), the lock the
/// extension takes while it reads new mail, and the engine's store of senders' pictures
/// (encrypted, its key in the shared Keychain), which the extension reads for a push's
/// notification (`PushPictures`).
nonisolated enum AppGroup {
    /// `group.<bundle id>`, from Info.plist's `MiradorAppGroup` (`Config/Shared.xcconfig`), as
    /// both entitlements have it; Mirador's own where the key is missing.
    static let id = named(Bundle.main.object(forInfoDictionaryKey: "MiradorAppGroup") as? String)

    static func named(_ value: String?) -> String {
        guard let value, value.hasPrefix("group."), !value.contains("$(") else { return "group.dev.metalcated.mirador" }
        return value
    }

    /// The group's defaults; the process's own when the group is not there (a build
    /// without the entitlement), so nothing crashes.
    static var defaults: UserDefaults {
        UserDefaults(suiteName: id) ?? .standard
    }

    /// The group's folder, nil without the entitlement.
    static var container: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)
    }

    /// Where the engine keeps the stores no account owns (senders' pictures, brand logos):
    /// the app makes it (`EngineFolders.prepareShared`), the extension only reads it.
    static var engineFolder: URL? {
        container?.appending(path: "Mirador", directoryHint: .isDirectory)
    }
}
