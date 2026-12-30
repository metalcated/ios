import MiradorCore
import SwiftUI

/// 08 · Settings · About: the app and engine versions, its website, privacy, terms and
/// source code, who makes it, and the app it is made from.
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
                link(Text("Visit website"), icon: .link, to: "https://metalcated.dev/mirador", value: "metalcated.dev", divider: false)
                link(Text("Privacy"), icon: .lock, to: "https://github.com/metalcated/mirador-desktop/blob/main/docs/privacy.md")
                link(Text("Terms"), icon: .file, to: "https://github.com/metalcated/mirador-desktop/blob/main/LICENSE")
                link(Text("Source code"), icon: .code, to: "https://github.com/metalcated/mirador-ios", value: "GitHub")
            }
            VStack(spacing: 0) {
                credit
                GroupFootnote("Based on Nimbra, © 2026 Luan Gjokaj.")
            }
        }
    }

    /// Who makes Mirador, the same in every language; as tall as a finger needs, its words
    /// right above the next line's.
    private var credit: some View {
        Link(destination: URL(string: "https://metalcated.dev")!) {
            GroupFootnote(Text(verbatim: "© 2026 metalcated.dev"))
                .frame(minHeight: 44, alignment: .bottom)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isLink)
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
