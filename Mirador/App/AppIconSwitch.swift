import SwiftUI
import UIKit

/// What shows the app's icon: iOS, or a test's stand-in for it.
protocol AppIconHost: AnyObject {
    var supportsAlternateIcons: Bool { get }
    /// The icon shown now (`AppIcon.alternateName`).
    var alternateIconName: String? { get }
    func setAlternateIconName(_ name: String?) async throws
}

extension UIApplication: AppIconHost {}

/// Has iOS show the icon picked in Settings (`AppIcon`), which a settings backup or an update
/// may change too. iOS tells the person of each change itself, so it is asked only for one.
final class AppIconSwitch {
    static let shared = AppIconSwitch(host: UIApplication.shared, defaults: .standard)

    private let host: any AppIconHost
    private let defaults: UserDefaults
    /// iOS takes one change at a time, and every window asks.
    private var isChanging = false

    init(host: any AppIconHost, defaults: UserDefaults) {
        self.host = host
        self.defaults = defaults
    }

    /// Brings the icon to the one kept. Where iOS refuses, the choice goes back to the icon it
    /// still shows, so Settings never rings another.
    func follow() async {
        guard host.supportsAlternateIcons, !isChanging else { return }
        isChanging = true
        defer { isChanging = false }
        // Again after each change: another may have been picked meanwhile.
        while true {
            let wanted = AppIcon.kept(in: defaults).alternateName
            guard wanted != host.alternateIconName else { return }
            do {
                try await host.setAlternateIconName(wanted)
            } catch {
                defaults.set(AppIcon(alternateName: host.alternateIconName).rawValue, forKey: AppIcon.key)
                return
            }
        }
    }
}

extension View {
    /// Keeps the Home Screen's icon as picked in Settings. iOS changes it only for an app in
    /// front.
    func appliesAppIcon() -> some View {
        modifier(AppIconModifier())
    }
}

private struct AppIconModifier: ViewModifier {
    @AppStorage(AppIcon.key) private var icon = AppIcon.byDefault
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .onChange(of: icon, initial: true, follow)
            .onChange(of: scenePhase, follow)
    }

    private func follow() {
        guard scenePhase == .active else { return }
        Task { await AppIconSwitch.shared.follow() }
    }
}
