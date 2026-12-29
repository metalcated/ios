import Foundation

/// The app's icon (Settings › Appearance › App icon): the Mac's choices, under its keys.
/// Automatic is the app's own icon, light or dark with the Home Screen; each of the others is
/// an icon of its own (`Resources/AppIcons/AppIcon-<key>.icon`) that keeps one look. Kept on
/// this device; a choice this version doesn't have reads as Automatic.
nonisolated enum AppIcon: String, CaseIterable, Identifiable, Sendable {
    case automatic = "nimbra"
    case sealedLight = "nimbra-light"
    case sealedDark = "nimbra-dark"
    case ink
    case coast
    case fern
    case cloud
    case rose
    case horizon
    case horizonNight = "horizon-night"
    case letter
    case letterDark = "letter-dark"
    case outline
    case outlineDark = "outline-dark"
    case swift
    case swiftDark = "swift-dark"

    var id: Self { self }

    /// The `@AppStorage` key.
    static let key = "AppIcon"
    static let byDefault = AppIcon.automatic

    /// The choice kept in `defaults`.
    static func kept(in defaults: UserDefaults) -> AppIcon {
        defaults.string(forKey: key).flatMap(AppIcon.init(rawValue:)) ?? byDefault
    }

    /// What iOS knows it by (project.yml lists them); nil is the app's own icon.
    var alternateName: String? { self == .automatic ? nil : "AppIcon-\(rawValue)" }

    /// The choice iOS shows under `alternateName`.
    init(alternateName: String?) {
        self = Self.allCases.first { $0.alternateName == alternateName } ?? .byDefault
    }

    /// Its picture in the asset catalog: iOS doesn't give an app its other icons to draw.
    var picture: String { "AppIcons/\(rawValue)" }

    /// Its name, as the Mac calls it.
    var name: LocalizedStringResource {
        switch self {
        case .automatic: "Automatic"
        case .sealedLight: "Sealed Light"
        case .sealedDark: "Sealed Dark"
        case .ink: "Ink"
        case .coast: "Coast"
        case .fern: "Fern"
        case .cloud: "Cloud"
        case .rose: "Rose"
        case .horizon: "Horizon"
        case .horizonNight: "Horizon Night"
        case .letter: LocalizedStringResource("app-icon-letter", defaultValue: "Letter", comment: "An app icon: an open envelope with a letter in it.")
        case .letterDark: "Letter Dark"
        case .outline: "Outline"
        case .outlineDark: "Outline Dark"
        case .swift: "Swift"
        case .swiftDark: "Swift Dark"
        }
    }
}
