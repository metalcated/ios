import MiradorCore
import SwiftUI

/// Settings › Paired computers: the computers whose code this device scanned, which can send it
/// accounts added there later. Check now asks them at once; Remove ends the pairing.
struct PairedComputersView: View {
    @Environment(AppModel.self) private var app
    @State private var removing: PhoneComputer?
    /// How the last check went.
    @State private var outcome: String?

    var body: some View {
        SettingsScreen(title: Text("Paired computers")) {
            GroupCard {
                if app.pairedComputers.isEmpty {
                    ListRow(Text("No computers"), titleColor: .textTertiary, divider: false)
                }
                ForEach(Array(app.pairedComputers.enumerated()), id: \.element.id) { index, computer in
                    row(computer, divider: index > 0)
                }
            }
            if app.pairedComputers.isEmpty {
                GroupFootnote("Scan the code Mirador shows on a computer, in Settings › Accounts, and that computer is paired with this device.")
            } else {
                GroupFootnote("Add an account in Mirador on one of these, and it asks whether this device should have it too. It comes here while Mirador is open, on the same network.")
                GroupCard {
                    Button(action: check) {
                        ListRow(app.isAskingComputers ? Text("Checking…") : Text("Check now"), icon: .reload, divider: false)
                    }
                    .buttonStyle(.plain)
                    .disabled(app.isAskingComputers)
                }
                if let outcome { GroupFootnote(Text(verbatim: outcome)) }
            }
        }
        .task { await app.loadComputers() }
        .confirmationDialog(removeTitle, isPresented: isRemoving, titleVisibility: .visible, presenting: removing) { computer in
            Button("Remove", role: .destructive) { Task { await app.forgetComputer(computer) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("It can’t send accounts here any more. The ones you have stay. Scan its code to pair again.")
        }
    }

    private func row(_ computer: PhoneComputer, divider: Bool) -> some View {
        HStack(spacing: 12) {
            Icon(.qr).foregroundStyle(Color.accent)
            Text(verbatim: Self.name(computer))
                .miradorText(.body)
                .foregroundStyle(Color.textPrimary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            PillButton(title: Text("Remove")) { removing = computer }
                .accessibilityLabel(Text("Remove \(Self.name(computer))"))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .frame(minHeight: 50)
        .overlay(alignment: .top) {
            if divider { Divider().overlay(Color.borderSubtle) }
        }
    }

    /// On a row of its own.
    private static func name(_ computer: PhoneComputer) -> String {
        computer.name.isEmpty ? String(localized: "Computer", comment: "A paired computer without a name.") : computer.name
    }

    private var removeTitle: Text {
        Text("Remove \(removing.map(Self.name) ?? "")?")
    }

    private var isRemoving: Binding<Bool> {
        Binding { removing != nil } set: { if !$0 { removing = nil } }
    }

    private func check() {
        outcome = nil
        Task { outcome = await app.askComputers() ?? String(localized: "Nothing new. A computer has to be on, with Mirador open, on this network.") }
    }
}

#Preview {
    NavigationStack { PairedComputersView() }
        .environment(AppModel.sample())
}
