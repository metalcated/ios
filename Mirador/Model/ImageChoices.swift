import Foundation

/// Remote images, held back unless asked for, as on the Mac: Settings › Appearance › Load
/// remote images is off until someone turns it on here, and the accounts whose mail loads
/// them although it is off. Kept on this iPhone, and in the backup.
///
/// The switch itself is the engine's (`Preferences.loadImages`), which starts with it on, and
/// its settings say so whether anyone chose it or not. So its on counts only once someone
/// turned it on here (`isAsked`), also when its settings could not be read and are back to
/// how they start.
nonisolated enum ImageChoices {
    /// Someone turned Load remote images on, and not off since.
    static let askedKey = "Images.LoadAsked"
    /// The ids of the accounts whose mail loads its remote images with the switch off.
    static let accountsKey = "Images.Accounts"

    static func isAsked(in defaults: UserDefaults) -> Bool {
        defaults.bool(forKey: askedKey)
    }

    static func setAsked(_ asked: Bool, in defaults: UserDefaults) {
        if asked { defaults.set(true, forKey: askedKey) } else { defaults.removeObject(forKey: askedKey) }
    }

    static func accounts(in defaults: UserDefaults) -> Set<Account.ID> {
        Set(defaults.stringArray(forKey: accountsKey) ?? [])
    }

    static func setAccounts(_ accounts: Set<Account.ID>, in defaults: UserDefaults) {
        if accounts.isEmpty { defaults.removeObject(forKey: accountsKey) } else { defaults.set(accounts.sorted(), forKey: accountsKey) }
    }

    // MARK: In the backup

    /// The name of its part under the backup's `app`, the same on every device: a Mac's file
    /// sets an iPhone's switches, and the other way round. Never change it, nor what is in it:
    /// `{"accounts": {"ana@example.com": true}}`, by address, as ids are each device's own.
    static let appKey = "images"
    private static let appAccountsKey = "accounts"

    /// The part as a file has it: the switch of each of `accounts`.
    static func part(accounts: [Account], on: Set<Account.ID>) -> [String: Any] {
        [appAccountsKey: Dictionary(accounts.map { (address($0.email), on.contains($0.id)) }, uniquingKeysWith: { $0 || $1 })]
    }

    /// What a backup file's bytes say of remote images, or nil for a file from before they
    /// were held back: its Load remote images is on whether anyone chose it or not.
    static func backup(_ bytes: Data) -> Backup? {
        guard let file = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              let app = file["app"] as? [String: Any], let part = app[appKey] as? [String: Any] else { return nil }
        let switches = part[appAccountsKey] as? [String: Any] ?? [:]
        return Backup(
            loadsAll: (file["preferences"] as? [String: Any]).flatMap { DevicePreferences.bool($0["load_images"]) },
            accounts: Dictionary(
                switches.compactMap { email, on in DevicePreferences.bool(on).map { (address(email), $0) } },
                uniquingKeysWith: { $0 || $1 }
            )
        )
    }

    nonisolated struct Backup: Equatable, Sendable {
        /// Load remote images, as the file has it; nil when it does not say.
        var loadsAll: Bool?
        /// The accounts' switches, by address in lower case.
        var accounts: [String: Bool]

        /// `on` with the switches of `here` that the file has in place of theirs.
        func applied(to on: Set<Account.ID>, accounts here: [Account]) -> Set<Account.ID> {
            var on = on
            for account in here {
                guard let loads = accounts[ImageChoices.address(account.email)] else { continue }
                if loads { on.insert(account.id) } else { on.remove(account.id) }
            }
            return on
        }
    }

    private static func address(_ email: String) -> String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
