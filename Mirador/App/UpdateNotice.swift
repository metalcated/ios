import SwiftUI

/// "Mirador 1.2 is available" with Update, as a toast over the mail: once for each version,
/// for ten seconds, once nothing else is in its place (`AppModel.canTellOfUpdate`). Settings
/// and About go on offering it.
private struct UpdateNotice: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        let updates = UpdateCheck.app
        let news = updates.isNews && scenePhase == .active && app.canTellOfUpdate ? updates.found : nil
        content.onChange(of: news, initial: true) { _, version in
            guard let version else { return }
            updates.told()
            app.show(Toast(
                icon: .download, text: String(localized: "Mirador \(version) is available."), action: .update, duration: .seconds(10)
            ))
        }
    }
}

extension View {
    /// Says once that a newer Mirador is there (`UpdateNotice`).
    func tellsOfUpdate() -> some View { modifier(UpdateNotice()) }
}
