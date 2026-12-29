import Foundation
import MiradorCore
import Testing
@testable import Mirador

/// Settings › Privacy & Security › Profile Pictures: which server answers the lookups.
@MainActor
struct DnsSettingsTests {
    private func opened(_ setUp: (inout Preferences) -> Void = { _ in }) async -> (AppModel, FakeEngine) {
        let engine = FakeEngine(accounts: [Fixture.imap])
        engine.state.withLock { setUp(&$0.preferences) }
        let app = Fixture.app(engine)
        await app.start()
        await app.loadPreferences()
        engine.state.withLock { $0.calls = [] }
        return (app, engine)
    }

    private func option(_ id: String) throws -> DnsOption { try #require(AppModel.dnsOptions.first { $0.id == id }) }
    private func checks(_ engine: FakeEngine) -> [String] { engine.calls.filter { $0.hasPrefix("checkDns") } }
    private func kept(_ engine: FakeEngine) -> (String, String) { engine.state.withLock { ($0.preferences.dnsServer, $0.preferences.dnsCustom) } }

    @Test func thePublicServersThenOnesOwn() async {
        #expect(AppModel.dnsOptions.first == DnsOption(id: "cloudflare", name: "Cloudflare", knownAs: "1.1.1.1"))
        #expect(AppModel.dnsOptions.last == .own)
        #expect(Set(AppModel.dnsOptions.map(\.id)).count == AppModel.dnsOptions.count)
        let (app, engine) = await opened()
        #expect(app.dnsOption.id == "cloudflare")
        #expect(app.dnsServerName == "Cloudflare")
        // Looking at the page asks nothing.
        #expect(checks(engine).isEmpty)
        #expect(app.dns == DnsState())
    }

    @Test func aServerPickedIsKeptAndAskedOnce() async throws {
        let (app, engine) = await opened()
        await app.pickDnsServer(try option("quad9"))
        #expect(kept(engine) == ("quad9", ""))
        #expect(app.dnsOption.name == "Quad9")
        #expect(checks(engine).count == 1)
        #expect(app.dns.asked?.answer == .answers)
    }

    @Test func oneThatDoesNotAnswerStaysPicked() async throws {
        let (app, engine) = await opened()
        engine.state.withLock { $0.dnsCheck = .unreachable }
        await app.pickDnsServer(try option("quad9"))
        #expect(app.dns.asked?.answer == .unreachable)
        #expect(kept(engine).0 == "quad9")
    }

    @Test func onesOwnWithoutAnAddressKeepsTheOneBefore() async throws {
        let (app, engine) = await opened()
        await app.pickDnsServer(try option("quad9"))
        engine.state.withLock { $0.calls = [] }
        await app.pickDnsServer(.own)
        #expect(app.dns.isChoosing)
        #expect(app.dnsOption == .own)
        #expect(app.dnsServerName == "Quad9")
        #expect(kept(engine) == ("quad9", ""))
        #expect(engine.calls.isEmpty)
        // Another picked after all.
        await app.pickDnsServer(try option("google"))
        #expect(!app.dns.isChoosing)
        #expect(app.dnsServerName == "Google")
    }

    @Test func anAddressSavedIsAskedFromThenOn() async throws {
        let (app, engine) = await opened()
        await app.pickDnsServer(.own)
        await app.saveDnsAddress("  dns.example.com/q ")
        #expect(kept(engine) == ("custom", "https://dns.example.com/q"))
        #expect(!app.dns.isChoosing)
        #expect(app.dnsServerName == "dns.example.com")
        #expect(app.dnsServerIsHTTPS)
        #expect(checks(engine) == ["checkDns https://dns.example.com/q"])

        // Kept while another is picked, and asked at once when picked again.
        await app.pickDnsServer(try option("quad9"))
        #expect(kept(engine) == ("quad9", "https://dns.example.com/q"))
        engine.state.withLock { $0.calls = [] }
        await app.pickDnsServer(.own)
        #expect(!app.dns.isChoosing)
        #expect(kept(engine).0 == "custom")
        #expect(checks(engine) == ["checkDns https://dns.example.com/q"])
    }

    @Test(arguments: [
        ("", DnsAddressError.Empty), ("http://dns.example.com", .NotEncrypted), ("quic://dns.example.com", .NotSupported), ("https://", .Invalid),
    ])
    func anAddressThatCannotBeUsedIsNotSaved(_ typed: String, _ why: DnsAddressError) async {
        let (app, engine) = await opened()
        await app.pickDnsServer(.own)
        await app.saveDnsAddress(typed)
        #expect(app.dns.refusal == why)
        #expect(app.dns.isChoosing)
        #expect(kept(engine) == ("cloudflare", ""))
        #expect(checks(engine).isEmpty)
        #expect(app.alert == nil)
    }

    @Test func aChangeTheEngineRefusesIsPutBack() async throws {
        let (app, engine) = await opened()
        engine.fail("setPreferences", with: .Failed(message: "Disk full"))
        await app.pickDnsServer(try option("quad9"))
        #expect(app.preferences.dnsServer == "cloudflare")
        #expect(app.alert != nil)
        #expect(checks(engine).isEmpty)
    }
}
