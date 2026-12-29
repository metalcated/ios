import MiradorCore
import SwiftUI

/// Settings › Privacy & Security › Profile Pictures, as on the Mac: whether the lookups behind
/// senders' pictures go to a server over an encrypted connection, and which one: a public one,
/// or the person's own at an address they type. What is known of the one in use is under it.
struct EncryptedDnsSettings: View {
    @Environment(AppModel.self) private var app
    @State private var address = ""
    @FocusState private var isTyping: Bool

    private var isOwn: Bool { app.dnsOption == .own }

    var body: some View {
        SectionHeader("PROFILE PICTURES")
        GroupCard {
            SettingsToggleRow(title: Text("Encrypted DNS"), icon: .lock, divider: false, isOn: app.preference(\.secureDns))
            if app.preferences.secureDns {
                SettingsMenuRow(
                    title: Text("DNS server"), icon: .link, value: { Text(verbatim: $0.name) }, options: AppModel.dnsOptions,
                    selection: Binding { app.dnsOption } set: { option in Task { await app.pickDnsServer(option) } }
                ) { option in
                    Text(verbatim: option.knownAs.isEmpty ? option.name : "\(option.name) (\(option.knownAs))")
                }
                if isOwn { addressRows }
                status
            }
        }
        .onAppear { address = app.preferences.dnsCustom }
        .onChange(of: app.preferences.dnsCustom) { _, kept in address = kept }
        .onChange(of: app.dns.isChoosing) { _, isChoosing in isTyping = isChoosing }
        // The next time it opens, it says only what it asks then.
        .onDisappear { app.dns = DnsState() }
        GroupFootnote(footnote)
    }

    private var footnote: Text {
        let why = Text("Keeps your network from seeing whose pictures are looked up.")
        guard app.preferences.secureDns else { return why }
        let more = isOwn
            ? Text("Use an address that starts with https:// for DNS over HTTPS, or tls:// for DNS over TLS.")
            : Text("The DNS server answers these lookups in place of your network’s.")
        return Text("\(why) \(more)")
    }

    // MARK: The person's own server

    @ViewBuilder
    private var addressRows: some View {
        FieldRow("Address", divider: true, stacked: true) {
            TextField("Address", text: $address, prompt: Text.fieldPrompt(verbatim: "https://dns.example.com"))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .submitLabel(.done)
                .focused($isTyping)
                .onSubmit(save)
        } accessory: {
            if canSave {
                Button(action: save) {
                    Text("Save").miradorText(.bodyMedium).foregroundStyle(Color.accent).frame(minWidth: 44, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(.vertical, -12)
            }
        }
        // Why the last one was refused is no longer so.
        .onChange(of: address) { _, _ in app.dns.refusal = nil }
        if let refusal = app.dns.refusal {
            NoticeRow(icon: .alert, iconColor: .accentRose, text: Text(verbatim: Self.words(refusal)), divider: true)
        }
    }

    /// There is something to save: another address than the one in use.
    private var canSave: Bool { app.dns.isChoosing || address != app.preferences.dnsCustom }

    private func save() {
        isTyping = false
        Task { await app.saveDnsAddress(address) }
    }

    private static func words(_ refusal: DnsAddressError) -> String {
        switch refusal {
        case .Empty: String(localized: "Enter the server’s address.")
        case .NotEncrypted: String(localized: "That address isn’t encrypted. Use https:// or tls://.")
        case .NotSupported: String(localized: "Only https:// and tls:// addresses work here.")
        case .Invalid: String(localized: "That isn’t a server’s address.")
        }
    }

    // MARK: What is known of it

    @ViewBuilder
    private var status: some View {
        let name = app.dnsServerName
        if app.dns.isChoosing {
            NoticeRow(icon: .info, iconColor: .textTertiary, text: Text("\(name) is asked until you save an address."), divider: true)
        } else if let asked = app.dns.asked {
            switch asked.answer {
            case nil:
                NoticeRow(icon: .loader, iconColor: .accent, text: Text("Checking \(name)…"), divider: true, spins: true)
            case .answers?:
                NoticeRow(icon: .check, iconColor: .accentMint, text: Text("\(name) answers."), divider: true)
            case .unreachable?:
                problem(Text("\(name) can’t be reached. Until it can, new pictures don’t load."))
            case .badCertificate?:
                problem(Text("\(name) has no valid certificate, so nothing is asked there. New pictures don’t load."))
            case .notDns? where app.dnsServerIsHTTPS && isOwn:
                problem(Text("\(name) gave no DNS answer. Check the address, or try tls:// in case it takes only HTTP/2."))
            case .notDns?:
                problem(Text("\(name) gave no DNS answer. Until it does, new pictures don’t load."))
            }
        }
    }

    private func problem(_ text: Text) -> some View {
        NoticeRow(icon: .alert, iconColor: .accentAmber, text: text, divider: true)
    }
}
