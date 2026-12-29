import Foundation
import MiradorCore
import Synchronization

/// The sample's calendar, which is nowhere but here: it syncs with no server, and reminds of
/// nothing.
nonisolated extension SampleEngine {
    func setCalendarTimeZone(name: String) -> Bool { true }
    func calendars() throws -> CalendarList { calendar.withLock { $0.list } }
    func seenRefusedEventChanges() {}

    // MARK: Adding

    func calendarMailLogins() throws -> [CalendarMailLogin] { [] }
    func calendarProviders() -> [CalendarProvider] { [] }
    func calendarProviderOf(address: String) -> CalendarProvider? { nil }
    func beginCalendarSignIn(provider: CalendarProvider, redirectUri: String, sourceId: String?, hint: String?) throws -> SignInRequest { throw MiradorError.Offline }
    func finishCalendarSignIn(requestId: String, callbackUrl: String) throws -> String { throw MiradorError.Offline }
    func addDeviceCalendar(name: String, color: UInt32) throws -> String { calendar.withLock { $0.addDevice(name: name, color: color) } }
    func addCalendarLink(link: String, name: String) throws -> String { throw MiradorError.Offline }
    func addCalendarAccount(account: CalendarAccount) throws -> String { throw MiradorError.Offline }
    func addMailAccountCalendars(accountId: String, server: String) throws -> String { throw MiradorError.Offline }
    func changeCalendarAccount(sourceId: String, account: CalendarAccount) throws {}
    func showWholeCalendarAccount(sourceId: String) throws {}
    func bringMailCalendars() throws -> MailCalendars { MailCalendars(added: [], offers: []) }
    func declineMailCalendars(accountId: String) throws {}

    // MARK: The calendars

    func removeCalendarSource(sourceId: String) throws { calendar.withLock { $0.removeSource(sourceId) } }
    func deleteDeviceCalendar(calendarId: String) throws { calendar.withLock { $0.deleteCalendar(calendarId) } }
    func showCalendar(calendarId: String, shown: Bool) throws { try calendar.withLock { try $0.look(calendarId) { $0.shown = shown } } }
    func setCalendarColor(calendarId: String, color: UInt32) throws { try calendar.withLock { try $0.look(calendarId) { $0.color = color } } }
    func setCalendarName(calendarId: String, name: String) throws { try calendar.withLock { try $0.look(calendarId) { $0.name = name } } }
    func syncCalendars(sourceId: String?) throws {}
    func eventChangesWait() throws -> Bool { false }

    // MARK: Events

    func events(fromMs: Int64, toMs: Int64) throws -> [EventRow] { calendar.withLock { $0.rows(from: fromMs, to: toMs) } }
    func searchEvents(query: String, most: UInt32) throws -> [EventRow] { calendar.withLock { $0.search(query, most: Int(most)) } }
    func event(key: EventKey, occurrence: String?) throws -> EventDetails { try calendar.withLock { try $0.details(key, occurrence) } }
    func eventReminders(fromMs: Int64, toMs: Int64) throws -> [EventReminder] { [] }
    func calendarForNewEvent(chosen: String?) throws -> String? { calendar.withLock { $0.forNew(chosen) } }
    func newEventDraft(start: String, end: String, allDay: Bool) throws -> EventDraft { try calendar.withLock { try $0.newDraft(start: start, end: end, allDay: allDay) } }
    func eventDraft(key: EventKey, occurrence: String?) throws -> EventDraft { try calendar.withLock { try $0.draft(key, occurrence) } }
    func addEvent(calendarId: String, draft: EventDraft) throws -> EventKey { try calendar.withLock { try $0.add(draft, to: calendarId) } }
    func changeEvent(key: EventKey, occurrence: String?, scope: EventScope, draft: EventDraft) throws { try calendar.withLock { try $0.change(key) { $0.draft = draft } } }
    func moveEvent(key: EventKey, calendarId: String) throws -> EventKey {
        try calendar.withLock { try $0.change(key) { $0.calendar = calendarId } }
        return EventKey(calendarId: calendarId, address: key.address)
    }
    func deleteEvent(key: EventKey, occurrence: String?, scope: EventScope) throws { try calendar.withLock { try $0.delete(key) } }
    func answerEvent(key: EventKey, occurrence: String?, answer: EventAnswer) throws -> EventReply? {
        try calendar.withLock { try $0.change(key) { $0.answer = answer } }
        return nil
    }

    // MARK: Invitations

    func eventInvitations(file: Data, chosen: String?) throws -> [EventInvitation] { calendar.withLock { $0.invitations(in: file) } }
    func addFromInvitation(file: Data, uid: String, calendarId: String) throws -> EventKey { try calendar.withLock { try $0.addInvitation(file, to: calendarId) } }
    func updateFromInvitation(file: Data, uid: String, key: EventKey) throws {}
    func removeCalledOff(file: Data, uid: String, key: EventKey) throws { try calendar.withLock { try $0.delete(key) } }
    func answerInvitation(file: Data, uid: String, accountId: String, chosen: String?, answer: EventAnswer) throws -> EventReply? { nil }
}
