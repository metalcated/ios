import Foundation
import Testing
import UIKit
@testable import Mirador

/// The app's icon (Settings › Appearance › App icon, `AppIcon`): the choices the app is built
/// with, and iOS following the one kept.
@MainActor
struct AppIconTests {
    /// iOS's part: shows what it is told, or refuses.
    private final class Host: AppIconHost {
        var supportsAlternateIcons = true
        var alternateIconName: String?
        var refuses = false
        var asked: [String?] = []
        /// Runs while a change is under way.
        var meanwhile: (() async -> Void)?

        func setAlternateIconName(_ name: String?) async throws {
            asked.append(name)
            let during = meanwhile
            meanwhile = nil
            await during?()
            if refuses { throw CocoaError(.featureUnsupported) }
            alternateIconName = name
        }
    }

    private let host = Host()
    private let defaults: UserDefaults

    init() {
        let name = "app-icon-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
    }

    private var icons: AppIconSwitch { AppIconSwitch(host: host, defaults: defaults) }

    private func pick(_ icon: AppIcon) { defaults.set(icon.rawValue, forKey: AppIcon.key) }

    // MARK: What the app is built with

    @Test func theAppHasEveryIconItOffers() throws {
        let icons = try #require(Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any])
        let alternates = try #require(icons["CFBundleAlternateIcons"] as? [String: Any])
        #expect(Set(alternates.keys) == Set(AppIcon.allCases.compactMap(\.alternateName)))
    }

    @Test(arguments: AppIcon.allCases) func everyIconHasAPicture(_ icon: AppIcon) {
        #expect(UIImage(named: icon.picture)?.size == CGSize(width: 64, height: 64))
    }

    @Test func aNameLeadsBackToItsIcon() {
        for icon in AppIcon.allCases { #expect(AppIcon(alternateName: icon.alternateName) == icon) }
        #expect(AppIcon.automatic.alternateName == nil)
        #expect(AppIcon(alternateName: "AppIcon-gone") == .automatic)
    }

    // MARK: Following the choice

    @Test func nothingIsAskedOfAnAppNobodyChanged() async {
        await icons.follow()
        #expect(host.asked.isEmpty)
    }

    @Test func aPickIsShownOnce() async {
        pick(.rose)
        let icons = self.icons
        await icons.follow()
        await icons.follow()
        #expect(host.asked == ["AppIcon-rose"])
        pick(.automatic)
        await icons.follow()
        #expect(host.asked == ["AppIcon-rose", nil])
        #expect(host.alternateIconName == nil)
    }

    @Test func anIconThatIsGoneIsTheAppsOwnAgain() async {
        host.alternateIconName = "AppIcon-gone"
        defaults.set("gone", forKey: AppIcon.key)
        await icons.follow()
        #expect(host.asked == [nil])
    }

    @Test func aRefusedPickGoesBackToTheIconShown() async {
        host.alternateIconName = AppIcon.ink.alternateName
        host.refuses = true
        pick(.rose)
        await icons.follow()
        #expect(AppIcon.kept(in: defaults) == .ink)
        #expect(host.asked == ["AppIcon-rose"])
    }

    @Test func aDeviceWithoutOtherIconsKeepsTheAppsOwn() async {
        host.supportsAlternateIcons = false
        pick(.rose)
        await icons.follow()
        #expect(host.asked.isEmpty)
    }

    /// Two windows ask for the same change, and another icon is picked while iOS makes it.
    @Test func oneChangeAtATimeAndTheLastPickWins() async {
        let icons = self.icons
        pick(.rose)
        host.meanwhile = {
            await icons.follow()
            pick(.coast)
        }
        await icons.follow()
        #expect(host.asked == ["AppIcon-rose", "AppIcon-coast"])
        #expect(host.alternateIconName == "AppIcon-coast")
    }
}
