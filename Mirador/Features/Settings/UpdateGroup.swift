import SwiftUI

/// About's Check for updates, as in the Mac's Settings › About: looks now, and says under it
/// what it found. With a newer version there, it is Update, which opens the App Store.
struct UpdateGroup: View {
    var body: some View {
        let updates = UpdateCheck.app
        GroupCard {
            if updates.found != nil {
                Link(destination: UpdateCheck.page) {
                    ListRow(Text("Update"), icon: .download, titleColor: .accent, divider: false) { ListRowChevron() }
                }
                .buttonStyle(.plain)
            } else {
                Button { Task { await updates.check() } } label: {
                    ListRow(Text("Check for updates"), icon: .reload, divider: false)
                }
                .buttonStyle(.plain)
            }
        }
        if let said = Self.said(of: updates) {
            GroupFootnote(Text(said))
                .onChange(of: said) { _, said in AccessibilityNotification.Announcement(String(localized: said)).post() }
        }
    }

    private static func said(of updates: UpdateCheck) -> LocalizedStringResource? {
        if updates.isChecking { return "Checking…" }
        if let version = updates.found { return "Mirador \(version) is available." }
        return switch updates.last {
        case .current: "Mirador is up to date."
        case .failed: "Couldn’t check for updates."
        case .newer, nil: nil
        }
    }
}
