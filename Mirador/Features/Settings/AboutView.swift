import MiradorCore
import SwiftUI

/// 08 · Settings · About: the app and engine versions, the website, privacy and terms.
struct AboutView: View {
    var body: some View {
        SettingsScreen(title: Text("About")) {
            VStack(spacing: 8) {
                Image(.appIconPreview)
                    .resizable()
                    .frame(width: 88, height: 88)
                    .clipShape(.rect(cornerRadius: 19.766))
                    .padding(.bottom, 4)
                    .accessibilityHidden(true)
                Text(verbatim: "Mirador")
                    .miradorText(.title)
                    .foregroundStyle(Color.textPrimary)
                Text("Version \(Bundle.main.version) · Engine \(coreVersion())")
                    .miradorText(.footnote)
                    .foregroundStyle(Color.textTertiary)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 8)
            .padding(.bottom, 16)
            .accessibilityElement(children: .combine)

            GroupCard {
                link(Text("Visit website"), icon: .link, to: "https://github.com/metalcated/mirador-desktop", value: "github.com/metalcated/mirador-desktop", divider: false)
                link(Text("Privacy"), icon: .lock, to: "https://github.com/metalcated/mirador-desktop/blob/main/docs/privacy.md")
                link(Text("Terms"), icon: .file, to: "https://github.com/metalcated/mirador-desktop/blob/main/LICENSE")
            }
        }
    }

    private func link(_ title: Text, icon: MiradorIcon, to address: String, value: String? = nil, divider: Bool = true) -> some View {
        Link(destination: URL(string: address)!) {
            ListRow(title, icon: icon, divider: divider) {
                if let value { ListRowValue(Text(verbatim: value)) }
                ListRowChevron()
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isLink)
    }
}
