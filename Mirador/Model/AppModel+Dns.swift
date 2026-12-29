import Foundation
import MiradorCore

/// What Settings › Privacy & Security › Profile Pictures shows beyond the preferences: the
/// server a person is picking, and whether the one in use answers.
nonisolated struct DnsState: Equatable, Sendable {
    /// A server asked whether it answers, and what came of it; nil while it is being asked.
    struct Asked: Equatable, Sendable {
        let address: String
        var answer: DnsServerCheck?
    }

    /// Custom was picked with no address saved yet: the server before is still asked.
    var isChoosing = false
    /// Why the address typed was not saved.
    var refusal: DnsAddressError?
    var asked: Asked?
}

/// A server in the list: a public one, or the person's own.
nonisolated struct DnsOption: Identifiable, Hashable, Sendable {
    /// `Preferences.dnsServer`.
    let id: String
    let name: String
    /// The IP address people know it by; empty for one of their own.
    let knownAs: String

    static let own = DnsOption(id: "custom", name: String(localized: "Custom", comment: "A DNS server of the person's own, in a list of companies."), knownAs: "")
}

/// Which server answers the lookups behind senders' pictures. A pick is in use at once, then
/// asked whether it answers from here, because while it does not no new picture is found.
extension AppModel {
    /// The public servers, then one of the person's own.
    nonisolated static let dnsOptions = MiradorCore.dnsServers().map { DnsOption(id: $0.id, name: $0.name, knownAs: $0.knownAs) } + [DnsOption.own]

    /// The one shown as picked.
    var dnsOption: DnsOption {
        dns.isChoosing ? .own : Self.dnsOptions.first { $0.id == preferences.dnsServer } ?? Self.dnsOptions[0]
    }

    /// Where the server in use is asked.
    private var dnsAddress: String {
        preferences.dnsServer == DnsOption.own.id ? preferences.dnsCustom : MiradorCore.dnsServers().first { $0.id == preferences.dnsServer }?.address ?? ""
    }

    /// What the server in use is called: its name, or its host alone, as the rest of an address
    /// may be someone's id there.
    var dnsServerName: String {
        guard preferences.dnsServer == DnsOption.own.id else {
            return Self.dnsOptions.first { $0.id == preferences.dnsServer }?.name ?? Self.dnsOptions[0].name
        }
        return URL(string: preferences.dnsCustom)?.host(percentEncoded: false) ?? preferences.dnsCustom
    }

    /// Its address is one of DNS over HTTPS.
    var dnsServerIsHTTPS: Bool { dnsAddress.hasPrefix("https:") }

    /// A server picked in the list. The person's own is asked at once when an address was saved
    /// before, and otherwise once one is.
    func pickDnsServer(_ option: DnsOption) async {
        dns.refusal = nil
        dns.isChoosing = option == .own && preferences.dnsCustom.isEmpty
        guard !dns.isChoosing else { return }
        await setPreference(\.dnsServer, option.id)
        if preferences.dnsServer == option.id { await checkDnsServer() }
    }

    /// The address typed is asked from now on, or why it cannot be.
    func saveDnsAddress(_ typed: String) async {
        let address: String
        do {
            address = try MiradorCore.dnsServerAddress(typed: typed)
        } catch {
            dns.refusal = error as? DnsAddressError ?? .Invalid
            return
        }
        dns.refusal = nil
        await setPreference(\.dnsCustom, address)
        await setPreference(\.dnsServer, DnsOption.own.id)
        // Not kept: the alert says why, and what was typed stays.
        guard preferences.dnsServer == DnsOption.own.id, preferences.dnsCustom == address else { return }
        dns.isChoosing = false
        await checkDnsServer()
    }

    /// Asks the server now in use whether it answers.
    private func checkDnsServer() async {
        let address = dnsAddress
        dns.asked = DnsState.Asked(address: address)
        let answer = await engine { $0.checkDnsServer(address: address) } ?? nil
        // Another was picked meanwhile: its own answer is on the way.
        guard dns.asked?.address == address else { return }
        dns.asked = answer.map { DnsState.Asked(address: address, answer: $0) }
        // Pictures the server before could not find are looked for again.
        if answer == .answers { pictures.sourcesChanged(avatarSources) }
    }
}
