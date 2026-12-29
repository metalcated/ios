import Foundation
import MiradorCore

extension AppPasswordProvider {
    /// The help page's section on making an app password with this provider.
    nonisolated var helpURL: URL {
        let section = switch self {
        case .google: "gmail"
        case .yahoo: "yahoo"
        case .aol: "aol"
        case .apple: "icloud"
        }
        return URL(string: "https://github.com/metalcated/mirador-desktop/blob/main/docs/app-passwords.md#\(section)")!
    }
}
