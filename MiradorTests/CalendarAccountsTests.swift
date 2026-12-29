import Foundation
import MiradorCore
import Testing
@testable import Mirador

/// The calendars' accounts: one changed, Google's by an app password, and those that come with
/// the mail of theirs. And the pages of days side by side.
@MainActor
struct CalendarAccountsTests {
    private let today = Day(year: 2026, month: 12, day: 9)
    private let nobody: WebAuthenticator = { _, _ in nil }
    /// Microsoft's page, answered.
    private let answered: WebAuthenticator = { _, scheme in URL(string: "\(scheme)://auth?code=ok") }
    private let page = "msauth.dev.metalcated.mirador://auth"
    private let edit = AddWay.edit(source: "account", server: "https://dav.example.org", user: "ana@example.org")
    private let offer = CalendarMailLogin(accountId: "o1", email: "ana@outlook.com", provider: .microsoft)

    /// Signed in, the calendar in front.
    private func shown(
        oauth: OAuthConfig = Fixture.oauth, _ setUp: (inout FakeEngine.CalendarFake) -> Void = { _ in }
    ) async -> (AppModel, FakeEngine) {
        let engine = FakeEngine(accounts: [Fixture.imap, Fixture.microsoft])
        engine.state.withLock { state in
            state.calendar.keeper = SampleCalendar(today: today)
            state.calendar.providers = [.microsoft]
            setUp(&state.calendar)
        }
        let app = Fixture.app(engine, oauth: oauth)
        app.clock = TestClock(now: DayTime(today, minutes: 620).date()).clock
        await app.start()
        await app.calendarShown()
        forget(engine)
        return (app, engine)
    }

    /// With a calendar that uses the sign-in of the mail account signed in again ("added", as
    /// the engine here calls whoever signed in).
    private static let withMail: (inout FakeEngine.CalendarFake) -> Void = { fake in
        fake.keeper = SampleCalendar(
            today: Day(year: 2026, month: 12, day: 9),
            sources: SampleCalendar.sampleSources + [CalendarSource(
                id: "graph", origin: .microsoft(user: "ana@outlook.com", mailAccountId: "added"), name: "ana@outlook.com",
                sendsInvitations: true, oneReminder: true, oneCalendar: false, problem: nil
            )],
            calendars: SampleCalendar.sampleCalendars + [EventCalendar(id: "graph-1", sourceId: "graph", name: "Calendar", color: 0x2F9BFF, writable: true, shown: true)]
        )
    }

    private func forget(_ engine: FakeEngine) { engine.state.withLock { $0.calls = [] } }

    private func bring(_ engine: FakeEngine, added: [String] = [], offers: [CalendarMailLogin] = []) {
        engine.state.withLock { $0.calendar.brought = MailCalendars(added: added, offers: offers) }
    }

    /// The calendar's calls so far, and those of a sign-in at Microsoft.
    private func calls(_ engine: FakeEngine) -> [String] {
        engine.calls.filter { $0.contains("Calendar") || $0.contains("Microsoft") || $0.hasPrefix("cancel ") }
    }

    // MARK: An account changed

    @Test func anAccountMovedToAnotherServerSyncsThere() async {
        let (app, engine) = await shown()
        app.startAdding(edit)
        await app.changeCalendarAccount("account", server: " https://new.example.org ", user: "ana@example.org ", password: "")
        #expect(calls(engine) == ["changeCalendarAccount account https://new.example.org ana@example.org ", "syncCalendars account"])
        #expect(app.calendar.adding == nil)
    }

    @Test(arguments: [
        (CalendarProblem.needsPassword, "Enter the password for that server."),
        (.changesWait, "Some changes have not reached this server yet. Sync first, then change the server."),
        (.alreadyHere, "That account is here already."),
    ])
    func aChangeThatCannotBeMadeSaysWhyAndStays(_ problem: CalendarProblem, _ words: String) async {
        let (app, engine) = await shown()
        app.startAdding(edit)
        engine.fail("changeCalendarAccount", with: .Calendar(problem: problem))
        await app.changeCalendarAccount("account", server: "https://new.example.org", user: "ana@example.org", password: "")
        #expect(app.calendar.adding == AddingCalendar(way: edit, refusal: words))
        #expect(!engine.calls.contains { $0.hasPrefix("syncCalendars") })
        #expect(app.alert == nil)
    }

    @Test func aNewServerElsewhereIsAskedAbout() async {
        let (app, engine) = await shown()
        app.startAdding(edit)
        engine.fail("changeCalendarAccount", with: .Calendar(problem: .elsewhere(url: "https://dav.example.net")))
        await app.changeCalendarAccount("account", server: "example.net", user: "ana@example.org", password: "secret")
        #expect(app.calendar.adding == AddingCalendar(way: edit, elsewhere: "https://dav.example.net"))
        await app.changeCalendarAccount("account", server: "https://dav.example.net", user: "ana@example.org", password: "secret")
        #expect(Array(calls(engine).dropFirst()) == ["changeCalendarAccount account https://dav.example.net ana@example.org secret", "syncCalendars account"])
        #expect(app.calendar.adding == nil)
    }

    @Test func anAccountOfOneCalendarShowsAllOfThem() async {
        let (app, engine) = await shown()
        // Its page stays with the reason when they cannot be looked for.
        engine.fail("showWholeCalendarAccount", with: .Calendar(problem: .offline))
        await app.showWholeCalendarAccount("account", on: edit)
        #expect(app.calendar.adding == AddingCalendar(way: edit, refusal: MailError.calendarMessage(.offline)))
        forget(engine)
        await app.showWholeCalendarAccount("account", on: edit)
        #expect(calls(engine) == ["showWholeCalendarAccount account", "syncCalendars account"])
        #expect(app.calendar.adding == nil)
    }

    // MARK: The calendars of a Google account, by an app password

    private let gmail = CalendarMailLogin(accountId: "i1", email: "ana@work.example", provider: nil)
    private nonisolated static let refused = "Google did not take that app password. Make a new one for this account and try again."
    private nonisolated static let closed = "Google did not open this account’s calendars to Mirador. You can still add one by its secret link."

    /// The IMAP account here is one at Google that signs in with an app password.
    private func atGoogle(_ app: AppModel) { app.appPasswords["i1"] = .google }

    @Test(arguments: [
        (CalendarProblem.signIn, Self.refused),
        (.refused(said: "403"), Self.closed),
        (.noCalendars, Self.closed),
        (.offline, MailError.calendarMessage(.offline)),
        (.alreadyHere, "That account is here already."),
    ])
    func whatGoogleRefusesIsSaidOnItsPageAndTheNextTryAddsThem(_ problem: CalendarProblem, _ words: String) async {
        let (app, engine) = await shown()
        app.startAdding(.google())
        engine.fail("addCalendarAccount", with: .Calendar(problem: problem))
        await app.addGoogleCalendars(user: "ana@work.example", appPassword: "abcd efgh ijkl mnop")
        // What was typed stays: its page is the same one.
        #expect(app.calendar.adding == AddingCalendar(way: .google(), refusal: words))
        forget(engine)
        await app.addGoogleCalendars(user: " ana@work.example ", appPassword: "abcd efgh ijkl mnop")
        #expect(calls(engine) == ["addCalendarAccount google.com ana@work.example abcd efgh ijkl mnop", "syncCalendars account"])
        #expect(app.calendar.adding == nil)
        #expect(app.alert == nil)
    }

    @Test func aGoogleAccountOfTheMailOpensWithItsPasswordOrAsksForAnother() async {
        let (app, engine) = await shown()
        atGoogle(app)
        let way = AddWay.mailAccount(id: "i1", email: "ana@work.example")
        await app.addCalendars(of: gmail)
        // Its page looks for them at once.
        #expect(app.calendar.adding == AddingCalendar(way: way))
        engine.fail("addMailAccountCalendars", with: .Calendar(problem: .offline))
        await app.addMailAccountCalendars("i1")
        #expect(app.calendar.adding == AddingCalendar(way: way, refusal: MailError.calendarMessage(.offline)))
        engine.fail("addMailAccountCalendars", with: .Calendar(problem: .signIn))
        await app.addMailAccountCalendars("i1")
        #expect(app.calendar.adding == AddingCalendar(way: .google(user: "ana@work.example"), refusal: Self.refused))

        // Any other account of the mail keeps its page.
        app.appPasswords = [:]
        app.startAdding(way)
        engine.fail("addMailAccountCalendars", with: .Calendar(problem: .signIn))
        await app.addMailAccountCalendars("i1")
        #expect(app.calendar.adding == AddingCalendar(way: way, refusal: MailError.calendarMessage(.signIn)))
    }

    @Test func aGoogleAccountsCalendarsAreOfferedWithoutMicrosoftsSignIn() async {
        let (app, engine) = await shown(oauth: OAuthConfig(googleClientID: "", microsoftClientID: "", bundleID: "x")) {
            $0.brought = MailCalendars(added: [], offers: [
                CalendarMailLogin(accountId: "o1", email: "ana@outlook.com", provider: .microsoft),
                CalendarMailLogin(accountId: "i1", email: "ana@work.example", provider: nil),
            ])
        }
        #expect(app.calendar.offers == [gmail])
        await app.addOfferedCalendars(gmail, authenticate: nobody)
        #expect(app.calendar.sheet == .calendars)
        #expect(app.calendar.adding == AddingCalendar(way: .mailAccount(id: "i1", email: "ana@work.example")))
        bring(engine)
        await app.addMailAccountCalendars("i1")
        #expect(calls(engine) == ["addMailAccountCalendars i1 ", "syncCalendars account"])
        #expect(app.calendar.offers.isEmpty)
        #expect(app.calendar.adding == nil)
    }

    @Test func aGoogleAccountsCalendarsComeOnceItTookAnAppPassword() async {
        let (app, engine) = await shown()
        bring(engine, added: ["ana@work.example"])
        #expect(await app.updateImapPassword("i1", password: "abcd efgh ijkl mnop") == nil)
        #expect(await eventually { app.toast?.text == "The calendars of ana@work.example are in Calendar." })
        #expect(await eventually { calls(engine) == ["syncCalendars -"] && !app.calendar.isSyncing })
    }

    @Test func aPasswordRefusedAtGoogleIsSaidInTheAccountsOwnPageToo() async {
        let (app, engine) = await shown()
        let server = "https://www.google.com/calendar/dav/ana@work.example/user"
        let way = AddWay.edit(source: "account", server: server, user: "ana@work.example")
        app.startAdding(way)
        engine.fail("changeCalendarAccount", with: .Calendar(problem: .signIn))
        await app.changeCalendarAccount("account", server: server, user: "ana@work.example", password: "wrong")
        #expect(app.calendar.adding == AddingCalendar(way: way, refusal: Self.refused))
    }

    @Test(arguments: [
        ("google.com", true), ("gmail.com", true), (" https://www.google.com/calendar/dav/a@b.example/user", true), ("HTTPS://Calendar.Google.com:443", true),
        ("", false), ("https://dav.example.org/google.com", false), ("notgoogle.com", false), ("https://google.com.example.org", false),
    ])
    func onlyGooglesOwnServersAreTakenForGoogles(_ server: String, _ isGoogles: Bool) {
        #expect(AppModel.isGoogles(server) == isGoogles)
    }

    // MARK: The calendars of a Microsoft account

    @Test func theCalendarsOfANewMicrosoftAccountComeWithItsMail() async {
        let (app, engine) = await shown()
        bring(engine, added: ["ana@outlook.com"])
        #expect(await app.signIn(with: .microsoft, authenticate: answered))
        #expect(await eventually { app.toast?.text == "The calendars of ana@outlook.com are in Calendar." })
        #expect(await eventually { calls(engine).last == "syncCalendars -" && !app.calendar.isSyncing })
        #expect(calls(engine) == ["beginMicrosoftWithCalendars \(page)", "finishMicrosoft request-3", "syncCalendars -"])
        #expect(!app.offersMailAlone)
    }

    @Test func anOrganizationThatAllowsOnlyTheMailIsOfferedItAlone() async {
        let (app, engine) = await shown()
        app.addingAccount = .providers
        // Left without an answer, as at "Need admin approval".
        #expect(await !app.signIn(with: .microsoft, authenticate: nobody))
        #expect(app.offersMailAlone)
        #expect(app.alert == nil)
        #expect(app.addingAccount == .providers)

        forget(engine)
        // Its calendars are offered in the calendar.
        bring(engine, offers: [offer])
        #expect(await app.signIn(with: .microsoft, mailAlone: true, authenticate: answered))
        #expect(!app.offersMailAlone)
        #expect(await eventually { app.calendar.offers == [offer] })
        #expect(calls(engine) == ["beginMicrosoft \(page)", "finishMicrosoft request-2"])
        #expect(app.toast == nil)
    }

    @Test func aRefusedSignInOffersTheMailAloneAndAnotherStartForgetsIt() async {
        let (app, engine) = await shown()
        app.addingAccount = .providers
        engine.fail("finishMicrosoftSignIn", with: .Offline)
        #expect(await !app.signIn(with: .microsoft, authenticate: answered))
        #expect(app.offersMailAlone)
        #expect(!app.isSigningIn)
        app.addingAccount = nil
        app.addingAccount = .providers
        #expect(!app.offersMailAlone)
    }

    @Test func googlesSignInHasNoOffer() async {
        let (app, _) = await shown()
        #expect(await !app.signIn(with: .google, authenticate: nobody))
        #expect(!app.offersMailAlone)
    }

    @Test func signingInAgainAsksForTheCalendarsOnlyWhereTheyUseIt() async {
        // None here uses its sign-in: they are not asked for.
        let (alone, aloneEngine) = await shown()
        await alone.signIn(with: .microsoft, again: "added", authenticate: nobody)
        #expect(calls(aloneEngine) == ["beginMicrosoft \(page) again added", "cancel request-2"])

        let (app, engine) = await shown(Self.withMail)
        await app.signIn(with: .microsoft, again: "added", authenticate: nobody)
        #expect(calls(engine) == ["beginMicrosoftWithCalendars \(page) again added", "cancel request-3"])
        // It did not come back: the mail is not lost over them the next time.
        #expect(!app.offersMailAlone)
        forget(engine)
        await app.signIn(with: .microsoft, again: "added", authenticate: nobody)
        #expect(calls(engine) == ["beginMicrosoft \(page) again added", "cancel request-2"])
    }

    @Test func signedInAgainItsCalendarsSync() async {
        let (app, engine) = await shown(Self.withMail)
        #expect(await app.signIn(with: .microsoft, again: "added", authenticate: answered))
        #expect(await eventually { calls(engine).last == "syncCalendars -" && !app.calendar.isSyncing })
        #expect(calls(engine) == ["beginMicrosoftWithCalendars \(page) again added", "finishMicrosoft request-3", "syncCalendars -"])
    }

    @Test func anOfferIsTakenOnMicrosoftsPage() async {
        let (app, engine) = await shown { $0.brought = MailCalendars(added: [], offers: [CalendarMailLogin(accountId: "o1", email: "ana@outlook.com", provider: .microsoft)]) }
        #expect(app.calendar.offers == [offer])
        // Closed without an answer: the offer stays, and nothing opens over the calendar.
        await app.addOfferedCalendars(offer, authenticate: nobody)
        #expect(app.calendar.offers == [offer])
        #expect(app.calendar.sheet == nil)
        #expect(app.calendar.adding == nil)

        // It did not work: its page says why.
        engine.fail("finishCalendarSignIn", with: .Calendar(problem: .offline))
        await app.addOfferedCalendars(offer, authenticate: answered)
        #expect(app.calendar.sheet == .calendars)
        #expect(app.calendar.adding == AddingCalendar(way: .provider(.microsoft, hint: "ana@outlook.com"), refusal: MailError.calendarMessage(.offline)))

        app.calendar.sheet = nil
        app.calendarSheetClosed()
        forget(engine)
        bring(engine)
        await app.addOfferedCalendars(offer, authenticate: answered)
        #expect(calls(engine) == ["beginCalendarSignIn microsoft - ana@outlook.com", "finishCalendarSignIn r1", "syncCalendars account"])
        #expect(app.calendar.offers.isEmpty)
        #expect(app.calendar.adding == nil)
    }

    @Test func anOfferTurnedDownIsNotMadeAgain() async {
        let (app, engine) = await shown { $0.brought = MailCalendars(added: [], offers: [CalendarMailLogin(accountId: "o1", email: "ana@outlook.com", provider: .microsoft)]) }
        await app.declineMailCalendars(offer)
        #expect(calls(engine) == ["declineMailCalendars o1"])
        #expect(app.calendar.offers.isEmpty)
        await app.calendarShown()
        #expect(app.calendar.offers.isEmpty)
    }

    @Test func aBuildWithoutMicrosoftsSignInOffersNothing() async {
        let (app, _) = await shown(oauth: OAuthConfig(googleClientID: "", microsoftClientID: "", bundleID: "x")) {
            $0.brought = MailCalendars(added: [], offers: [CalendarMailLogin(accountId: "o1", email: "ana@outlook.com", provider: .microsoft)])
        }
        #expect(app.calendar.offers.isEmpty)
    }

    @Test func aMicrosoftMailAccountIsTriedWithItsOwnSignInFirst() async {
        let (app, engine) = await shown()
        await app.addCalendars(of: offer)
        #expect(calls(engine) == ["addMailAccountCalendars o1 ", "syncCalendars account"])
        #expect(app.calendar.adding == nil)

        // Given for the mail alone: its page is next, once it is asked for.
        forget(engine)
        engine.fail("addMailAccountCalendars", with: .Calendar(problem: .signIn))
        await app.addCalendars(of: offer)
        #expect(calls(engine) == ["addMailAccountCalendars o1 "])
        #expect(app.calendar.adding == AddingCalendar(way: .provider(.microsoft, hint: "ana@outlook.com")))

        engine.fail("addMailAccountCalendars", with: .Calendar(problem: .offline))
        await app.addCalendars(of: offer)
        #expect(app.calendar.adding?.refusal == MailError.calendarMessage(.offline))
    }

    @Test func theCalendarsOfARemovedAccountGoWithIt() async {
        let (app, engine) = await shown { fake in
            Self.withMail(&fake)
            fake.brought = MailCalendars(added: [], offers: [CalendarMailLogin(accountId: "o1", email: "ana@outlook.com", provider: .microsoft)])
        }
        #expect(app.calendar.calendar("graph-1") != nil)
        engine.state.withLock { $0.calendar.keeper.removeSource("graph") }
        await app.removeAccount("o1")
        #expect(app.calendar.calendar("graph-1") == nil)
        #expect(app.calendar.offers.isEmpty)
    }

    // MARK: Notifications

    @Test func newMailAsksInItsOwnWords() async {
        let (app, _) = await shown()
        app.afterCalendarSheet = .notifications
        app.calendarSheetClosed()
        #expect(app.isAskingForNotifications && app.asksToRemind)
    }

    // MARK: Days side by side

    @Test func threeDaysStartWhereTodayIsAndAWeekWhereTheDevicesDoes() {
        let three = CalendarLayout.DayPages(count: 3, today: Day(year: 2026, month: 12, day: 27), firstWeekday: 7)
        // New Year's Day is on the page of 30 December.
        #expect(three.first(with: Day(year: 2027, month: 1, day: 1)) == Day(year: 2026, month: 12, day: 30))
        #expect(three.first(with: Day(year: 2026, month: 12, day: 26)) == Day(year: 2026, month: 12, day: 24))
        #expect(three.days(of: 0).map(\.ofMonth) == [27, 28, 29])
        let week = CalendarLayout.DayPages(count: 7, today: Day(year: 2026, month: 12, day: 30), firstWeekday: 7)
        #expect(week.first(with: Day(year: 2027, month: 1, day: 1)) == Day(year: 2026, month: 12, day: 27))
        #expect(week.page(of: Day(year: 2026, month: 12, day: 26)) == -1)
    }
}
