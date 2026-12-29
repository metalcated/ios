import Foundation
import MiradorCore
import Synchronization
@testable import Mirador

/// The calendar calls: `SampleCalendar` keeps the events, each change recorded. The tests set
/// what a server would say (`FakeEngine.State.calendar`).
nonisolated extension FakeEngine {
    struct CalendarFake {
        var keeper = SampleCalendar()
        var reminders: [EventReminder] = []
        var refused: [RefusedEventChange] = []
        var waits = false
        var providers: [CalendarProvider] = []
        var logins: [CalendarMailLogin] = []
        /// What comes of looking for the calendars of the mail's Microsoft accounts.
        var brought = MailCalendars(added: [], offers: [])
        /// What an answer has to tell by email; nil where the server does.
        var reply: EventReply?
    }

    private func calendar<Value: Sendable>(_ work: (inout CalendarFake) throws -> Value) rethrows -> Value {
        try state.withLock { try work(&$0.calendar) }
    }

    func setCalendarTimeZone(name: String) -> Bool { true }
    func calendars() throws -> CalendarList {
        calendar { fake in
            var list = fake.keeper.list
            list.refused = fake.refused
            list.updatedMs = 1_000
            return list
        }
    }
    func seenRefusedEventChanges() { calendar { $0.refused = [] } }

    // MARK: Adding

    func calendarMailLogins() throws -> [CalendarMailLogin] { calendar { $0.logins } }
    func calendarProviders() -> [CalendarProvider] { calendar { $0.providers } }
    func calendarProviderOf(address: String) -> CalendarProvider? { address.hasSuffix("@gmail.com") ? .google : nil }
    func beginCalendarSignIn(provider: CalendarProvider, redirectUri: String, sourceId: String?, hint: String?) throws -> SignInRequest {
        try record("beginCalendarSignIn \(provider) \(sourceId ?? "-") \(hint ?? "-")", "beginCalendarSignIn")
        return SignInRequest(id: "r1", url: "https://accounts.example.com/sign-in")
    }
    func finishCalendarSignIn(requestId: String, callbackUrl: String) throws -> String {
        try record("finishCalendarSignIn \(requestId)", "finishCalendarSignIn")
        return "account"
    }
    func addDeviceCalendar(name: String, color: UInt32) throws -> String {
        try record("addDeviceCalendar \(name)", "addDeviceCalendar")
        return calendar { $0.keeper.addDevice(name: name, color: color) }
    }
    func addCalendarLink(link: String, name: String) throws -> String {
        try record("addCalendarLink \(link) \(name)", "addCalendarLink")
        return "link"
    }
    func addCalendarAccount(account: CalendarAccount) throws -> String {
        try record("addCalendarAccount \(account.server) \(account.user) \(account.password)", "addCalendarAccount")
        return "account"
    }
    func addMailAccountCalendars(accountId: String, server: String) throws -> String {
        try record("addMailAccountCalendars \(accountId) \(server)", "addMailAccountCalendars")
        return "account"
    }
    func changeCalendarAccount(sourceId: String, account: CalendarAccount) throws {
        try record("changeCalendarAccount \(sourceId) \(account.server) \(account.user) \(account.password)", "changeCalendarAccount")
    }
    func showWholeCalendarAccount(sourceId: String) throws { try record("showWholeCalendarAccount \(sourceId)", "showWholeCalendarAccount") }
    /// Added once, as the engine does; not recorded, as each look at the calendar asks.
    func bringMailCalendars() throws -> MailCalendars {
        calendar { fake in
            defer { fake.brought.added = [] }
            return fake.brought
        }
    }
    func declineMailCalendars(accountId: String) throws {
        try record("declineMailCalendars \(accountId)", "declineMailCalendars")
        calendar { $0.brought.offers.removeAll { $0.accountId == accountId } }
    }

    // MARK: The calendars

    func removeCalendarSource(sourceId: String) throws {
        try record("removeCalendarSource \(sourceId)", "removeCalendarSource")
        calendar { $0.keeper.removeSource(sourceId) }
    }
    func deleteDeviceCalendar(calendarId: String) throws {
        try record("deleteDeviceCalendar \(calendarId)", "deleteDeviceCalendar")
        calendar { $0.keeper.deleteCalendar(calendarId) }
    }
    func showCalendar(calendarId: String, shown: Bool) throws {
        try record("showCalendar \(calendarId) \(shown)", "showCalendar")
        try calendar { try $0.keeper.look(calendarId) { $0.shown = shown } }
    }
    func setCalendarColor(calendarId: String, color: UInt32) throws {
        try record("setCalendarColor \(calendarId)", "setCalendarColor")
        try calendar { try $0.keeper.look(calendarId) { $0.color = color } }
    }
    func setCalendarName(calendarId: String, name: String) throws {
        try record("setCalendarName \(calendarId) \(name)", "setCalendarName")
        try calendar { try $0.keeper.look(calendarId) { $0.name = name } }
    }
    func syncCalendars(sourceId: String?) throws { try record("syncCalendars \(sourceId ?? "-")", "syncCalendars") }
    func eventChangesWait() throws -> Bool { calendar { $0.waits } }

    // MARK: Events

    func events(fromMs: Int64, toMs: Int64) throws -> [EventRow] { calendar { $0.keeper.rows(from: fromMs, to: toMs) } }
    func searchEvents(query: String, most: UInt32) throws -> [EventRow] { calendar { $0.keeper.search(query, most: Int(most)) } }
    func event(key: EventKey, occurrence: String?) throws -> EventDetails { try calendar { try $0.keeper.details(key, occurrence) } }
    func eventReminders(fromMs: Int64, toMs: Int64) throws -> [EventReminder] { calendar { $0.reminders } }
    func calendarForNewEvent(chosen: String?) throws -> String? { calendar { $0.keeper.forNew(chosen) } }
    func newEventDraft(start: String, end: String, allDay: Bool) throws -> EventDraft {
        try calendar { try $0.keeper.newDraft(start: start, end: end, allDay: allDay) }
    }
    func eventDraft(key: EventKey, occurrence: String?) throws -> EventDraft { try calendar { try $0.keeper.draft(key, occurrence) } }
    func addEvent(calendarId: String, draft: EventDraft) throws -> EventKey {
        try record("addEvent \(calendarId) \(draft.title)", "addEvent")
        return try calendar { try $0.keeper.add(draft, to: calendarId) }
    }
    func changeEvent(key: EventKey, occurrence: String?, scope: EventScope, draft: EventDraft) throws {
        try record("changeEvent \(key.address) \(occurrence ?? "-") \(scope)", "changeEvent")
        try calendar { try $0.keeper.change(key) { $0.draft = draft } }
    }
    func moveEvent(key: EventKey, calendarId: String) throws -> EventKey {
        try record("moveEvent \(key.address) \(calendarId)", "moveEvent")
        try calendar { try $0.keeper.change(key) { $0.calendar = calendarId } }
        return EventKey(calendarId: calendarId, address: key.address)
    }
    func deleteEvent(key: EventKey, occurrence: String?, scope: EventScope) throws {
        try record("deleteEvent \(key.address) \(occurrence ?? "-") \(scope)", "deleteEvent")
        try calendar { try $0.keeper.delete(key) }
    }
    func answerEvent(key: EventKey, occurrence: String?, answer: EventAnswer) throws -> EventReply? {
        try record("answerEvent \(key.address) \(occurrence ?? "-") \(answer)", "answerEvent")
        return try calendar { fake in
            try fake.keeper.change(key) { $0.answer = answer }
            return fake.reply
        }
    }

    // MARK: Invitations

    func eventInvitations(file: Data, chosen: String?) throws -> [EventInvitation] { calendar { $0.keeper.invitations(in: file) } }
    func addFromInvitation(file: Data, uid: String, calendarId: String) throws -> EventKey {
        try record("addFromInvitation \(calendarId)", "addFromInvitation")
        return try calendar { try $0.keeper.addInvitation(file, to: calendarId) }
    }
    func updateFromInvitation(file: Data, uid: String, key: EventKey) throws { try record("updateFromInvitation \(key.address)", "updateFromInvitation") }
    func removeCalledOff(file: Data, uid: String, key: EventKey) throws {
        try record("removeCalledOff \(key.address)", "removeCalledOff")
        try calendar { try $0.keeper.delete(key) }
    }
    func answerInvitation(file: Data, uid: String, accountId: String, chosen: String?, answer: EventAnswer) throws -> EventReply? {
        try record("answerInvitation \(accountId) \(answer)", "answerInvitation")
        return calendar { $0.reply }
    }
}
