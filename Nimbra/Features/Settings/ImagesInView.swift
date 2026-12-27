import SwiftUI

/// 08 · Settings · Appearance · Always load images in: a switch for each account, whose mail
/// loads its remote images although Load remote images is off, as on the Mac. Shown with that
/// on too, as the list of senders is (`ImagesFromView`).
struct ImagesInView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        SettingsScreen(title: Text("Always load images in")) {
            GroupCard {
                ForEach(Array(app.allAccounts.enumerated()), id: \.element.id) { index, account in
                    // Its full address without a nickname: two accounts can share a domain.
                    SettingsToggleRow(
                        title: Text(verbatim: account.nickname.isEmpty ? account.email : account.nickname), icon: .mail, divider: index > 0,
                        isOn: Binding { app.imagesIn.contains(account.id) } set: { on in app.setLoadsImages(on, for: account.id) }
                    )
                }
            }
            GroupFootnote("Remote images in these accounts’ mail load even with Load remote images off, except in Spam and Trash.")
        }
    }
}

#Preview {
    NavigationStack { ImagesInView() }
        .environment(AppModel.sample())
}
