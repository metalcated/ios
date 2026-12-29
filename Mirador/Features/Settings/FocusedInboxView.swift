import MiradorCore
import SwiftUI

/// 08 · Settings · Appearance · Focused inbox: the one place for it, as on the Mac. The switch
/// for every account and each one's own, how strict Focused is, what goes to Other, and the
/// senders put in one of the two for good, to move or remove.
struct FocusedInboxView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        SettingsScreen(title: Text("Focused inbox")) {
            GroupCard {
                SettingsToggleRow(title: Text("Focused and Other tabs"), icon: .inbox, divider: false, isOn: app.focusedInboxSwitch)
                if app.focusedInbox, app.accounts.count > 1 {
                    ForEach(app.accounts) { account in
                        // Its full address without a nickname: two accounts can share a domain.
                        SettingsToggleRow(
                            title: Text(verbatim: account.nickname.isEmpty ? account.email : account.nickname), icon: .mail,
                            isOn: app.focusedInboxSwitch(for: account.id)
                        )
                    }
                }
            }
            GroupFootnote("Splits the inbox in two: Focused for people and mail about you, Other for newsletters, offers and mailing lists.")
            if app.focusedInbox, let sorting = app.inboxSorting {
                strength(sorting)
                kinds
                senders
            }
        }
        .animation(.smooth(duration: 0.25), value: app.focusedInbox)
        .task { await app.loadInboxSorting() }
        // Senders are listed only of accounts that are Focused and Other.
        .onChange(of: app.focusedAccounts.map(\.id)) { Task { await app.loadChosenSenders() } }
    }

    @ViewBuilder private func strength(_ sorting: InboxSorting) -> some View {
        SectionHeader("HOW STRICT FOCUSED IS")
        SegmentedControl(options: SortingStrength.allCases, selection: app.sortingStrength) { Text($0.label) }
            .accessibilityLabel(Text("How strict Focused is"))
        GroupFootnote(Text(sorting.strength.does))
    }

    @ViewBuilder private var kinds: some View {
        SectionHeader("WHAT GOES TO OTHER")
        GroupCard {
            ForEach(SortedKind.allCases) { kind in
                SettingsToggleRow(title: Text(kind.label), icon: kind.icon, divider: kind != .newsletters, isOn: app.goesToOther(kind))
            }
        }
        GroupFootnote("Mailing lists are group discussions, and what services send about a project. A receipt that needs you, such as a failed payment, stays in Focused.")
        if app.focusedAccounts.contains(where: { $0.kind == .gmail }) {
            GroupFootnote("In Gmail accounts, Gmail’s own categories decide what goes to Other. These choices are for your other accounts.")
        }
    }

    @ViewBuilder private var senders: some View {
        SectionHeader("SENDERS YOU CHOSE")
        if app.chosenSenders.isEmpty {
            GroupCard {
                ListRow(Text("No senders yet"), titleColor: .textTertiary, divider: false)
            }
            GroupFootnote("To add one, touch and hold a message in the list and choose Always show in Focused or Always show in Other.")
        } else {
            GroupCard {
                ForEach(app.chosenSenders) { sender in
                    ChosenSenderRow(
                        sender: sender, account: app.focusedAccounts.count > 1 ? app.account(sender.accountId)?.name : nil,
                        divider: sender.id != app.chosenSenders.first?.id
                    ) { inOther in
                        Task { await app.keep(sender, inOther: inOther) }
                    }
                }
            }
            GroupFootnote("Their mail always shows in the tab you chose, whatever the choices above say. Remove one and its mail is sorted like any other.")
        }
    }
}

/// A sender and the tab their mail always shows in, which opens a menu: the other tab, or
/// sorted like any other again.
private struct ChosenSenderRow: View {
    let sender: ChosenSender
    /// The account it was chosen for, where there are several.
    let account: String?
    let divider: Bool
    let keep: (_ inOther: Bool?) -> Void

    var body: some View {
        Menu {
            Picker(selection: Binding { sender.inOther } set: { keep($0) }) {
                Text("Always in Focused").tag(false)
                Text("Always in Other").tag(true)
            } label: {
                Text(verbatim: sender.shownName)
            }
            Button("Remove", role: .destructive) { keep(nil) }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: sender.shownName)
                        .miradorText(.body)
                        .foregroundStyle(Color.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if !details.isEmpty {
                        Text(verbatim: details)
                            .miradorText(.footnote)
                            .foregroundStyle(Color.textTertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                ListRowValue(sender.inOther ? Text("Other") : Text("Focused"))
                Icon(.updown, size: 16).foregroundStyle(Color.textFaint)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 50)
            .contentShape(.rect)
            .overlay(alignment: .top) {
                if divider { Divider().overlay(Color.borderSubtle) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    /// Their address, when the row starts with a name, and the account.
    private var details: String {
        [sender.name.isEmpty ? nil : sender.address, account].compactMap(\.self).joined(separator: " · ")
    }
}

private extension SortedKind {
    var icon: MiradorIcon {
        switch self {
        case .newsletters: .news
        case .promotions: .tag
        case .lists: .users
        case .receipts: .fileText
        }
    }
}

#Preview {
    NavigationStack { FocusedInboxView() }
        .environment(AppModel.sample())
}
