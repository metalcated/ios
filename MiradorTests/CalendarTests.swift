import Foundation
import MiradorCore
import Testing
import UserNotifications
@testable import Mirador

/// The calendar: what it shows, events written, changed, deleted and answered, the calendars
/// themselves, syncing and reminders.
@MainActor
struct CalendarTests {
    private let today = Day(year: 2026, month: 12, day: 9)
    private let nobody: WebAuthenticator = { _, _ in nil }

    /// Signed in at 10:20 on 9 December, the calendar in front.
    private func shown(_ setUp: (inout FakeEngine.CalendarFake) -> Void = { _ in }) async -> (AppModel, FakeEngine, TestClock) {
        let (app, engine, clock) = await signedIn(setUp)
        await app.calendarShown()
        return (app, engine, clock)
    }

    private func signedIn(_ setUp: (inout FakeEngine.CalendarFake) -> Void = { _ in }) async -> (AppModel, FakeEngine, TestClock) {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap])
        engine.state.withLock { state in
            state.calendar.keeper = SampleCalendar(today: today)
            setUp(&state.calendar)
        }
        let clock = TestClock(now: at(today, 10, 20).date())
        let app = Fixture.app(engine)
        app.clock = clock.clock
        await app.start()
        forget(engine)
        return (app, engine, clock)
    }

    private func forget(_ engine: FakeEngine) { engine.state.withLock { $0.calls = [] } }

    /// The calendar's calls so far.
    private func calls(_ engine: FakeEngine) -> [String] {
        engine.calls.filter { $0.contains("Calendar") || $0.contains("Event") || $0.contains("Invitation") || $0.hasPrefix("cancel ") }
    }

    /// A change's sync goes on by itself.
    private func synced(_ app: AppModel, _ engine: FakeEngine) async -> Bool {
        await eventually { !app.calendar.isSyncing && engine.calls.contains { $0.hasPrefix("syncCalendars") } }
    }

    private static let none: (inout FakeEngine.CalendarFake) -> Void = { fake in
        fake.keeper = SampleCalendar(today: Day(year: 2026, month: 12, day: 9), sources: [], calendars: [], events: [])
    }

    private func at(_ day: Day, _ hour: Int, _ minute: Int = 0) -> DayTime { DayTime(day, minutes: hour * 60 + minute) }
    private func titles(_ app: AppModel, _ day: Day? = nil) -> [String] { app.calendar.on(day ?? today).map(\.title) }
    private func row(_ app: AppModel, _ title: String) throws -> EventRow { try #require(app.calendar.on(today).first { $0.title == title }) }

    private func opened(_ app: AppModel) throws -> (row: EventRow, details: EventDetails?) {
        guard case .event(let row, let details) = app.calendar.sheet else {
            Issue.record("No event is open")
            throw MailError.notFound
        }
        return (row, details)
    }

    private func form(_ app: AppModel) throws -> EventForm {
        guard case .edit(let form) = app.calendar.sheet else {
            Issue.record("No event is being written")
            throw MailError.notFound
        }
        return form
    }

    // MARK: Looking at it

    @Test func itShowsTodayAndSyncsAsItComesInFront() async {
        let (app, engine, clock) = await shown()
        #expect(app.calendar.day == today)
        #expect(titles(app) == ["Standup", "Design review", "Focus time", "Lunch with Ana", "Evening run"])
        #expect(calls(engine) == ["syncCalendars -"])
        #expect(!app.calendar.isSyncing)
        // In front again right after: not again.
        await app.calendarShown()
        #expect(calls(engine).count == 1)
        // A while later it is; and at once when a change waits.
        clock.advance(by: .seconds(61))
        await app.calendarShown()
        #expect(calls(engine).count == 2)
        engine.state.withLock { $0.calendar.waits = true }
        await app.calendarShown()
        #expect(calls(engine).count == 3)
    }

    @Test func aCalendarOnlyHereSyncsWithNothing() async {
        let (app, engine, _) = await shown(Self.none)
        #expect(app.calendar.isEmpty)
        #expect(calls(engine).isEmpty)
        app.startAdding(.device)
        await app.addDeviceCalendar(name: " Family ", color: 0x7C5CFF)
        #expect(app.calendar.calendars.map(\.name) == ["Family"])
        #expect(!app.calendar.isEmpty)
        #expect(!app.calendar.syncs)
        #expect(app.calendar.adding == nil)
    }

    @Test func anotherMonthIsReadAsItComesInFront() async {
        let (app, _, _) = await shown()
        // A Monday: the standup is every Monday, Wednesday and Friday.
        let later = Day(year: 2027, month: 5, day: 3)
        #expect(titles(app, later).isEmpty)
        app.showDay(later.firstOfMonth)
        #expect(await eventually { titles(app, later) == ["Standup"] })
        app.showToday()
        #expect(app.calendar.day == today)
    }

    @Test func theViewPickedIsTheOneShownNextTime() async throws {
        let (app, _, _) = await shown()
        #expect(app.calendar.span == .month)
        app.showDay(today, in: .agenda)
        #expect(app.deviceDefaults.string(forKey: CalendarSpan.key) == "agenda")
        let before = try #require(app.calendar.loaded).upperBound
        app.showLaterEvents()
        #expect(await eventually { app.calendar.loaded.map { $0.upperBound > before } == true })
        #expect(app.calendar.agendaDays == 2 * CalendarState.agendaStep)
    }

    @Test func aSearchFindsWhatIsToCome() async {
        let (app, _, _) = await shown()
        await app.searchCalendar("lisbon")
        #expect(Set(app.calendar.found?.map(\.title) ?? []) == ["Team offsite", "Flight to Lisbon"])
        await app.searchCalendar("nothing like it")
        #expect(app.calendar.found?.isEmpty == true)
        await app.searchCalendar("")
        #expect(app.calendar.found == nil)
    }

    @Test func midnightMovesTodayOn() async {
        let (app, _, clock) = await shown()
        let keeping = Task { await app.keepCalendarCurrent() }
        #expect(await eventually { clock.sleeping > 0 })
        clock.advance(by: .seconds(14 * 60 * 60))
        #expect(await eventually { app.calendar.today == today.adding(1) })
        keeping.cancel()
        await keeping.value
    }

    // MARK: Writing events

    @Test func aNewEventIsAddedShownAndSent() async throws {
        let (app, engine, _) = await shown()
        await app.startEvent()
        let form = try form(app)
        #expect(form.start == at(today, 11))
        #expect(form.end == at(today, 12))
        #expect(form.draft.reminders == [15])
        #expect(!form.isChanged)
        form.change { $0.title = "Call" }
        form.calendarID = SampleCalendar.personal
        forget(engine)
        await app.saveEvent(form, for: .all)
        #expect(app.calendar.sheet == nil)
        #expect(titles(app).contains("Call"))
        #expect(await synced(app, engine))
        #expect(calls(engine) == ["addEvent personal Call", "syncCalendars -"])
        #expect(app.toast?.text == "Event added")
        // The next one is offered the same calendar.
        #expect(app.calendarForEvents == SampleCalendar.personal)
        // A reminder needs iOS's leave to notify, asked once the editor is gone.
        #expect(!app.isAskingForNotifications)
        app.calendarSheetClosed()
        #expect(app.isAskingForNotifications)
        #expect(app.asksToRemind)
    }

    @Test func oneThatCannotBeSavedStaysOpenAndSaysWhy() async throws {
        let (app, engine, _) = await shown()
        await app.startEvent()
        let form = try form(app)
        form.change { $0.title = "Call" }
        engine.fail("addEvent", with: .Calendar(problem: .repeat))
        await app.saveEvent(form, for: .all)
        #expect(try self.form(app) === form)
        #expect(!form.isSaving)
        #expect(form.refusal == MailError.calendarMessage(.repeat))
        #expect(app.alert == nil)
        // Tried again, it goes.
        await app.saveEvent(form, for: .all)
        #expect(app.calendar.sheet == nil)
        #expect(titles(app).contains("Call"))
    }

    @Test func withNoCalendarToWriteInNewEventOffersToAddOne() async {
        let (app, _, _) = await shown(Self.none)
        await app.startEvent()
        guard case .calendars = app.calendar.sheet else { return #expect(Bool(false), "The calendars are not open") }
    }

    @Test func anEventAtAnHourPickedStartsThen() async throws {
        let (app, _, _) = await shown()
        await app.startEvent(at: at(today.adding(1), 16, 30))
        #expect(try form(app).start == at(today.adding(1), 16, 30))
        #expect(try form(app).end == at(today.adding(1), 17, 30))
        await app.startEvent(at: at(today, 0), allDay: true)
        #expect(try form(app).draft.allDay)
        #expect(try form(app).draft.reminders.isEmpty)
    }

    @Test func anEventOfASeriesIsChangedAsAsked() async throws {
        let (app, engine, _) = await shown()
        let row = try row(app, "Standup")
        await app.openEvent(row)
        #expect(try opened(app).details?.row.title == "Standup")
        await app.editEvent(row)
        let form = try form(app)
        #expect(form.start == at(today, 9, 30))
        form.change { $0.title = "Daily" }
        forget(engine)
        await app.saveEvent(form, for: .following)
        #expect(calls(engine).first == "changeEvent standup 2026-12-09 following")
        #expect(app.toast?.text == "Event saved")
        #expect(titles(app).contains("Daily"))
    }

    @Test func anotherCalendarMovesTheEventThere() async throws {
        let (app, engine, _) = await shown()
        await app.editEvent(try row(app, "Focus time"))
        let form = try form(app)
        form.calendarID = SampleCalendar.personal
        forget(engine)
        await app.saveEvent(form, for: .all)
        #expect(Array(calls(engine).prefix(2)) == ["changeEvent focus - all", "moveEvent focus personal"])
        #expect(try row(app, "Focus time").key.calendarId == SampleCalendar.personal)
    }

    @Test func aCopyLeavesTheGuestsOut() async throws {
        let (app, _, _) = await shown()
        await app.duplicateEvent(try row(app, "Design review"))
        let form = try form(app)
        #expect(form.isNew)
        #expect(form.draft.title == "Design review")
        #expect(form.draft.place == "Studio, second floor")
        #expect(form.draft.guests.isEmpty)
        #expect(form.calendarID == SampleCalendar.work)
    }

    @Test func aDeletedEventIsGoneAndItsPageCloses() async throws {
        let (app, engine, _) = await shown()
        let row = try row(app, "Evening run")
        await app.openEvent(row)
        forget(engine)
        await app.deleteEvent(row, for: .all)
        #expect(app.calendar.sheet == nil)
        #expect(!titles(app).contains("Evening run"))
        #expect(await synced(app, engine))
        #expect(calls(engine) == ["deleteEvent run - all", "syncCalendars -"])
    }

    @Test func anEventThatCannotBeDeletedStaysAndSaysWhy() async throws {
        let (app, engine, _) = await shown()
        let row = try row(app, "Evening run")
        await app.openEvent(row)
        engine.fail("deleteEvent", with: .Calendar(problem: .gone))
        await app.deleteEvent(row, for: .all)
        #expect(try opened(app).row.title == "Evening run")
        #expect(app.alert == .calendar(.gone))
        #expect(titles(app).contains("Evening run"))
    }

    @Test func anOpenEventDeletedElsewhereCloses() async throws {
        let (app, engine, _) = await shown()
        let row = try row(app, "Evening run")
        await app.openEvent(row)
        try engine.state.withLock { try $0.calendar.keeper.delete(row.key) }
        await app.readCalendar()
        #expect(app.calendar.sheet == nil)
        #expect(app.alert == nil)
    }

    // MARK: Answers

    @Test func anAnswerTheServerTellsNeedsNoEmail() async throws {
        let (app, engine, _) = await shown()
        let row = try row(app, "Design review")
        await app.openEvent(row)
        forget(engine)
        await app.answerEvent(row, .yes, all: true)
        #expect(calls(engine).first == "answerEvent review - yes")
        #expect(try self.row(app, "Design review").answer == .yes)
        #expect(try opened(app).details?.row.answer == .yes)
        #expect(app.composer == nil)
    }

    @Test func anAnswerItDoesNotTellOpensAsAnEmailToSend() async throws {
        let (app, engine, _) = await shown()
        let row = try row(app, "Design review")
        await app.openEvent(row)
        engine.state.withLock { state in
            state.calendar.reply = EventReply(
                to: EventPerson(name: "Maya Chen", email: "maya@example.com"), title: "Design review", answer: .no,
                accountId: Fixture.imap.id, from: Fixture.imap.email, file: Data([1])
            )
        }
        await app.answerEvent(row, .no, all: true)
        #expect(app.calendar.sheet == nil)
        // The message opens once the event's page is gone: two sheets cannot be up at once.
        #expect(app.composer == nil)
        app.calendarSheetClosed()
        let composer = try #require(app.composer)
        #expect(composer.to == ["maya@example.com"])
        #expect(composer.subject == "Declined: Design review")
        #expect(composer.files.map(\.name) == ["invite.ics"])
        #expect(composer.from == Fixture.imap.id)
    }

    @Test func aMessageToTheGuestsLeavesTheWriterOut() async throws {
        let (app, _, _) = await shown()
        await app.openEvent(try row(app, "Design review"))
        let details = try #require(try opened(app).details)
        await app.writeToGuests(of: details)
        app.calendarSheetClosed()
        let composer = try #require(app.composer)
        #expect(composer.to == ["maya@northwind.studio", "jonas@northwind.studio"])
        #expect(composer.subject == "Design review")
    }

    // MARK: The calendars

    @Test func aHiddenCalendarsEventsGoAndComeBack() async throws {
        let (app, _, _) = await shown()
        let work = try #require(app.calendar.calendar(SampleCalendar.work))
        await app.showCalendar(work, false)
        #expect(titles(app) == ["Lunch with Ana", "Evening run"])
        await app.showOnly(work)
        #expect(titles(app) == ["Standup", "Design review", "Focus time"])
        #expect(app.calendar.calendars.filter(\.shown).map(\.id) == [SampleCalendar.work])
    }

    @Test func onlyWhatChangedOfItsLookIsKept() async throws {
        let (app, engine, _) = await shown()
        let work = try #require(app.calendar.calendar(SampleCalendar.work))
        forget(engine)
        await app.setLook(of: work, name: "  ", color: work.color)
        #expect(calls(engine).isEmpty)
        await app.setLook(of: work, name: "Studio", color: 0x2F9BFF)
        #expect(app.calendar.calendar(SampleCalendar.work)?.name == "Studio")
        #expect(try row(app, "Focus time").color == 0x2F9BFF)
    }

    @Test func anAccountRemovedTakesItsCalendarsAlong() async {
        let (app, _, _) = await shown()
        await app.removeCalendarSource("account")
        #expect(app.calendar.calendars.map(\.id) == [SampleCalendar.holidays])
        #expect(titles(app).isEmpty)
    }

    @Test func aServerElsewhereGetsThePasswordOnlyWithAYes() async {
        let (app, engine, _) = await shown()
        app.startAdding(.account)
        engine.fail("addCalendarAccount", with: .Calendar(problem: .elsewhere(url: "https://dav.example.net")))
        forget(engine)
        await app.addCalendarAccount(server: "", user: " ana@example.org ", password: "secret", authenticate: nobody)
        #expect(app.calendar.adding == AddingCalendar(way: .account, elsewhere: "https://dav.example.net"))
        #expect(calls(engine) == ["addCalendarAccount  ana@example.org secret"])
        await app.addCalendarAccount(server: "https://dav.example.net", user: "ana@example.org", password: "secret", authenticate: nobody)
        #expect(app.calendar.adding == nil)
        #expect(Array(calls(engine).dropFirst()) == ["addCalendarAccount https://dav.example.net ana@example.org secret", "syncCalendars account"])
    }

    @Test func aWrongPasswordSaysSoOnItsPage() async {
        let (app, engine, _) = await shown()
        let way = AddWay.edit(source: "account", server: "https://dav.example.org", user: "ana@example.org")
        app.startAdding(way)
        engine.fail("changeCalendarAccount", with: .Calendar(problem: .signIn))
        await app.changeCalendarAccount("account", server: "https://dav.example.org", user: "ana@example.org", password: "wrong")
        #expect(app.calendar.adding == AddingCalendar(way: way, refusal: MailError.calendarMessage(.signIn)))
        #expect(app.alert == nil)
    }

    @Test func aGmailAddressIsAskedAtGoogle() async {
        let (app, engine, _) = await shown()
        app.startAdding(.account)
        forget(engine)
        // Without a sign-in on Google's page in this build, an app password opens them.
        engine.fail("addCalendarAccount", with: .Calendar(problem: .signIn))
        await app.addCalendarAccount(server: "", user: "ana@gmail.com", password: "its password", authenticate: nobody)
        #expect(app.calendar.adding == AddingCalendar(way: .account, refusal: "Google did not take that app password. Make a new one for this account and try again."))
        await app.addCalendarAccount(server: "", user: " ana@gmail.com", password: "abcd efgh ijkl mnop", authenticate: nobody)
        #expect(calls(engine) == [
            "addCalendarAccount google.com ana@gmail.com its password", "addCalendarAccount google.com ana@gmail.com abcd efgh ijkl mnop", "syncCalendars account",
        ])
        #expect(app.calendar.adding == nil)
    }

    @Test func googlesPageAddsItsCalendars() async throws {
        let (app, engine, _) = await shown { $0.providers = [.google] }
        await app.loadCalendarOffers()
        #expect(app.calendar.providers == [.google])
        forget(engine)
        app.startAdding(.account)
        var pages: [URL] = []
        await app.addCalendarAccount(server: "", user: "ana@gmail.com", password: "", authenticate: { url, scheme in
            pages.append(url)
            return URL(string: "\(scheme):/oauth2redirect?code=ok")
        })
        #expect(pages.map(\.absoluteString) == ["https://accounts.example.com/sign-in"])
        #expect(app.calendar.adding == nil)
        #expect(calls(engine) == ["beginCalendarSignIn google - ana@gmail.com", "finishCalendarSignIn r1", "syncCalendars account"])
    }

    @Test func aProviderThisBuildCannotComeBackFromIsNotOffered() async {
        let engine = FakeEngine(accounts: [Fixture.imap])
        engine.state.withLock { $0.calendar.providers = [.google, .microsoft] }
        let app = Fixture.app(engine, oauth: OAuthConfig(googleClientID: "", microsoftClientID: "", bundleID: "x"))
        await app.start()
        await app.loadCalendarOffers()
        #expect(app.calendar.providers.isEmpty)
    }

    @Test func aSignInLeftIsCancelledAndCanBeTriedAgain() async {
        let (app, engine, _) = await shown { $0.providers = [.google] }
        await app.loadCalendarOffers()
        forget(engine)
        await app.signInToCalendars(of: .google, source: "account", hint: "ana@gmail.com", authenticate: nobody)
        #expect(app.calendar.adding == AddingCalendar(way: .provider(.google, source: "account", hint: "ana@gmail.com")))
        #expect(calls(engine) == ["beginCalendarSignIn google account ana@gmail.com", "cancel r1"])
    }

    @Test func aChangeAServerRefusedIsSaidOnce() async {
        let (app, _, _) = await shown { $0.refused = [RefusedEventChange(title: "Launch planning", problem: .changed)] }
        #expect(app.calendar.list?.refused.map(\.title) == ["Launch planning"])
        // Said once nothing else is up.
        #expect(app.showsRefusedChanges)
        app.calendar.sheet = .calendars
        #expect(!app.showsRefusedChanges)
        app.calendar.sheet = nil
        await app.refusedChangesSeen()
        #expect(!app.showsRefusedChanges)
        #expect(app.calendar.list?.refused.isEmpty == true)
        await app.readCalendar()
        #expect(app.calendar.list?.refused.isEmpty == true)
    }

    // MARK: Invitations

    private let ics = Data("""
        BEGIN:VCALENDAR
        BEGIN:VEVENT
        SUMMARY:Offsite dinner
        LOCATION:Lisbon
        DTSTART:20261209T190000
        DTEND:20261209T210000
        END:VEVENT
        END:VCALENDAR
        """.utf8)

    @Test func anInvitationIsAddedToACalendarHere() async throws {
        let (app, _, _) = await signedIn()
        let event = try #require(await app.invitations(in: ics).first)
        #expect(event.stand == .add(calendarId: SampleCalendar.work))
        #expect(await app.addInvitation(ics, uid: event.uid, to: SampleCalendar.personal))
        #expect(app.toast?.text == "Added to Personal.")
        guard case .there(let key, _) = await app.invitations(in: ics).first?.stand else { return #expect(Bool(false), "It is not there") }
        #expect(key.calendarId == SampleCalendar.personal)
        // Its page comes over the calendar, which comes in front.
        #expect(!app.calendar.isAskedFor)
        await app.openEvent(key, occurrence: nil)
        #expect(app.calendar.isAskedFor)
        #expect(try opened(app).row.title == "Offsite dinner")
        #expect(app.calendar.day == today)
    }

    @Test func anInvitationAnsweredByEmailGivesTheMessage() async {
        let (app, engine, _) = await signedIn()
        let told = await app.answerInvitation(ics, uid: "invited", in: "i1", .maybe)
        #expect(told != nil && told?.message == nil)
        engine.state.withLock { state in
            state.calendar.reply = EventReply(
                to: EventPerson(name: nil, email: "maya@example.com"), title: "Offsite dinner", answer: .maybe, accountId: "i1", from: "ana@example.org", file: Data([1])
            )
        }
        let message = await app.answerInvitation(ics, uid: "invited", in: "i1", .maybe)?.message
        #expect(message?.subject == "Maybe: Offsite dinner")
        engine.fail("answerInvitation", with: .Calendar(problem: .gone))
        #expect(await app.answerInvitation(ics, uid: "invited", in: "i1", .yes) == nil)
        #expect(app.alert == .calendar(.gone))
    }

    @Test func aFileThatIsNoInvitationHasNone() async {
        let (app, _, _) = await signedIn()
        #expect(await app.invitations(in: Data("hello".utf8)).isEmpty)
    }

    // MARK: Reminders

    @Test func remindersAheadAreHandedToTheSystem() async throws {
        let (app, engine, _) = await shown()
        let row = try row(app, "Design review")
        var cancelled = row
        cancelled.cancelled = true
        let when = row.startsAtMs - 10 * 60_000
        let reminders = [EventReminder(atMs: when, event: row), EventReminder(atMs: when, event: cancelled)]
        engine.state.withLock { $0.calendar.reminders = reminders }
        await app.scheduleEventAlerts()
        let notifier = app.notifier as! FakeNotifier
        #expect(notifier.eventAlerts.count == 1)
        let alert = try #require(notifier.eventAlerts.first)
        #expect(alert.title == "Design review")
        #expect(alert.fireDate == Date(milliseconds: when))
        #expect(alert.body.hasSuffix(" · Studio, second floor"))
        // Two reminders of one event are two notifications.
        #expect(EventAlert(EventReminder(atMs: when - 60_000, event: row), sound: .miradorChime).id != alert.id)
        #expect(EventAlert(EventReminder(atMs: when, event: row), sound: .miradorChime).id == alert.id)
    }

    @Test func aReminderGoesWithTheMomentAndAWholeDaysWithTheClock() async throws {
        let (app, _, _) = await shown()
        let row = try row(app, "Design review")
        let timed = EventAlert(EventReminder(atMs: row.startsAtMs, event: row), sound: .miradorChime)
        #expect((timed.request.trigger as? UNCalendarNotificationTrigger)?.dateComponents.timeZone != nil)
        let birthday = try #require(app.calendar.on(today.adding(3)).first)
        let whole = EventAlert(EventReminder(atMs: birthday.startsAtMs, event: birthday), sound: .miradorChime)
        #expect((whole.request.trigger as? UNCalendarNotificationTrigger)?.dateComponents.timeZone == nil)
    }

    @Test func aRemindersIdNamesItsEvent() {
        let id = NotificationID.event(calendar: "work", address: "a/b c.ics", occurrence: "2026-12-11", at: 5)
        let event = NotificationID.parseEvent(id)
        #expect(event?.calendar == "work")
        #expect(event?.address == "a/b c.ics")
        #expect(event?.occurrence == "2026-12-11")
        #expect(NotificationID.parseEvent(NotificationID.event(calendar: "work", address: "x", occurrence: nil, at: 5)).map { $0.occurrence == nil } == true)
        #expect(NotificationID.parseEvent("acct:g1:t1") == nil)
        #expect(MailNotification.parse(id) == nil)
    }

    @Test func aTappedReminderOpensItsEventOnceSignedIn() async throws {
        let engine = FakeEngine(accounts: [Fixture.imap])
        engine.state.withLock { $0.calendar.keeper = SampleCalendar(today: today) }
        let app = Fixture.app(engine)
        // The app was closed: the tap comes before it has started.
        await app.answerNotification(id: NotificationID.event(calendar: SampleCalendar.work, address: "standup", occurrence: "2026-12-11", at: 5), action: "")
        #expect(!app.showsCalendarSheet)
        await app.start()
        #expect(app.showsCalendarSheet)
        #expect(try opened(app).row.occurrence == "2026-12-11")
        #expect(app.calendar.day.text == "2026-12-11")
        #expect(app.calendar.isAskedFor)
        #expect(app.calendar.list != nil)
    }

    @Test func aReminderOfAnEventThatIsGoneSaysSo() async {
        let (app, _, _) = await signedIn()
        await app.openEvent(EventKey(calendarId: SampleCalendar.work, address: "gone"), occurrence: nil)
        #expect(app.calendar.sheet == nil)
        #expect(app.alert == .notFound)
    }
}
