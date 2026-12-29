import Foundation
import MiradorCore

/// The calendar of the sample engine, of previews and of the tests: a few calendars, and
/// events around `today`. It repeats an event on days of the week, every day or every year, and
/// takes a change to one of a series as a change to all of them; the engine knows the rest.
nonisolated struct SampleCalendar: Sendable {
    /// An event as it is kept: what is written in it, and what its server says of it.
    struct Event: Sendable {
        var calendar: String
        let address: String
        var draft: EventDraft
        var organizer: EventPerson?
        var answers: [String: EventAnswer] = [:]
        /// The user is one of its guests, and said this.
        var answer: EventAnswer?
        var join: String?

        var key: EventKey { EventKey(calendarId: calendar, address: address) }
    }

    private(set) var sources: [CalendarSource]
    private(set) var calendars: [EventCalendar]
    private(set) var events: [Event]
    private let today: Day
    private let zone: TimeZone
    private var added = 0

    init(
        today: Day = Day(.now), zone: TimeZone = .current,
        sources: [CalendarSource] = Self.sampleSources, calendars: [EventCalendar] = Self.sampleCalendars, events: [Event]? = nil
    ) {
        self.today = today
        self.zone = zone
        self.sources = sources
        self.calendars = calendars
        self.events = events ?? Self.sampleEvents(around: today)
    }

    static let work = "work"
    static let personal = "personal"
    static let holidays = "holidays"
    /// The address of the event a sample's invitation adds.
    private static let invited = "invited"

    // MARK: Reading

    var list: CalendarList { CalendarList(sources: sources, calendars: calendars, refused: [], updatedMs: nil) }

    func rows(from: Int64, to: Int64) -> [EventRow] {
        let first = Day(Date(milliseconds: from), in: zone)
        let last = Day(Date(milliseconds: to), in: zone)
        let shown = Set(calendars.filter(\.shown).map(\.id))
        return events.filter { shown.contains($0.calendar) }
            .flatMap { event in starts(event, from: first, to: last).map { row(event, on: $0) } }
            .filter { $0.startsAtMs < to && $0.endsAtMs > from }
            .sorted { $0.startsAtMs < $1.startsAtMs }
    }

    func search(_ query: String, most: Int) -> [EventRow] {
        let words = query.lowercased().split(separator: " ")
        return Array(
            events.filter { event in
                let text = "\(event.draft.title) \(event.draft.place) \(event.draft.notes)".lowercased()
                return words.allSatisfy { text.contains($0) }
            }
            .compactMap { event in starts(event, from: today, to: today.adding(366)).first.map { row(event, on: $0) } }
            .sorted { $0.startsAtMs < $1.startsAtMs }
            .prefix(most)
        )
    }

    func details(_ key: EventKey, _ occurrence: String?) throws -> EventDetails {
        let event = try kept(key)
        let draft = event.draft
        let source = source(of: try calendar(event.calendar))
        var guests = draft.guests.map { EventGuest(person: $0, answer: event.answers[$0.email] ?? .none, optional: false, isMe: false) }
        if let answer = event.answer {
            guests.append(EventGuest(person: EventPerson(name: SampleData.work.nickname, email: SampleData.work.email), answer: answer, optional: false, isMe: true))
        }
        let day = occurrence.flatMap { Day($0) } ?? (DayTime(draft.start)?.day ?? today)
        return EventDetails(
            row: row(event, on: day), notes: draft.notes, link: draft.link, join: event.join, rule: draft.rule,
            zone: draft.zone == zone.identifier ? nil : draft.zone, organizer: event.organizer, guests: guests,
            reminders: draft.reminders, privacy: draft.privacy, categories: draft.categories,
            serverTells: source.sendsInvitations, guestsTold: source.sendsInvitations && event.organizer?.email == SampleData.work.email
        )
    }

    // MARK: Writing

    func draft(_ key: EventKey, _ occurrence: String?) throws -> EventDraft {
        var draft = try kept(key).draft
        guard let day = occurrence.flatMap({ Day($0) }), let start = DayTime(draft.start), let end = DayTime(draft.end) else { return draft }
        let moved = start.day.distance(to: day)
        draft.start = DayTime(start.day.adding(moved), minutes: start.minutes).text
        draft.end = DayTime(end.day.adding(moved), minutes: end.minutes).text
        return draft
    }

    func newDraft(start: String, end: String, allDay: Bool) throws -> EventDraft {
        guard let start = DayTime(start), let end = DayTime(end) else { throw MiradorError.Invalid(message: "Not a time.") }
        var draft = Self.draft(start, end, allDay: allDay)
        draft.zone = allDay ? nil : zone.identifier
        draft.reminders = allDay ? [] : [10]
        return draft
    }

    func forNew(_ chosen: String?) -> String? {
        let writable = calendars.filter(\.writable)
        return (writable.first { $0.id == chosen } ?? writable.first)?.id
    }

    mutating func add(_ draft: EventDraft, to calendarID: String) throws -> EventKey {
        let sends = source(of: try calendar(calendarID)).sendsInvitations
        added += 1
        var event = Event(calendar: calendarID, address: "added-\(added)", draft: draft)
        if sends, !draft.guests.isEmpty { event.organizer = EventPerson(name: nil, email: SampleData.work.email) }
        events.append(event)
        return event.key
    }

    mutating func change(_ key: EventKey, _ change: (inout Event) -> Void) throws {
        guard let index = events.firstIndex(where: { $0.key == key }) else { throw MiradorError.NotFound }
        change(&events[index])
    }

    mutating func delete(_ key: EventKey) throws {
        _ = try kept(key)
        events.removeAll { $0.key == key }
    }

    // MARK: The calendars

    mutating func look(_ id: String, _ change: (inout EventCalendar) -> Void) throws {
        guard let index = calendars.firstIndex(where: { $0.id == id }) else { throw MiradorError.NotFound }
        change(&calendars[index])
    }

    mutating func addDevice(name: String, color: UInt32) -> String {
        if !sources.contains(where: { $0.id == "device" }) {
            sources.insert(CalendarSource(id: "device", origin: .device, name: "", sendsInvitations: false, oneReminder: false, oneCalendar: false, problem: nil), at: 0)
        }
        added += 1
        calendars.append(EventCalendar(id: "here-\(added)", sourceId: "device", name: name, color: color, writable: true, shown: true))
        return "device"
    }

    mutating func deleteCalendar(_ id: String) {
        calendars.removeAll { $0.id == id }
        events.removeAll { $0.calendar == id }
    }

    mutating func removeSource(_ id: String) {
        for calendar in calendars where calendar.sourceId == id { deleteCalendar(calendar.id) }
        sources.removeAll { $0.id == id }
    }

    // MARK: An invitation in an email

    /// The one event of a sample's file: offered to the calendar, and there once it was added.
    func invitations(in file: Data) -> [EventInvitation] {
        guard let invite = Self.invite(file) else { return [] }
        let stand: InvitationStand = if let there = events.first(where: { $0.address == Self.invited }) {
            .there(key: there.key, newer: false)
        } else if let calendar = forNew(nil) {
            .add(calendarId: calendar)
        } else {
            .elsewhere
        }
        return [EventInvitation(
            uid: Self.invited, title: invite.title, place: invite.location ?? "",
            startsAtMs: invite.start.milliseconds, endsAtMs: invite.end.milliseconds, firstDay: nil, lastDay: nil,
            repeats: false, cancelled: false, organizer: nil, stand: stand
        )]
    }

    mutating func addInvitation(_ file: Data, to calendarID: String) throws -> EventKey {
        guard let invite = Self.invite(file) else { throw MiradorError.Invalid(message: "No event in the file.") }
        let draft = Self.draft(DayTime(invite.start, in: zone), DayTime(invite.end, in: zone), title: invite.title, place: invite.location ?? "")
        let event = Event(calendar: try calendar(calendarID).id, address: Self.invited, draft: draft)
        events.append(event)
        return event.key
    }

    private static func invite(_ file: Data) -> CalendarInvite? { CalendarInvite.parse(String(decoding: file, as: UTF8.self)) }

    // MARK: Rows

    private func kept(_ key: EventKey) throws -> Event {
        guard let event = events.first(where: { $0.key == key }) else { throw MiradorError.NotFound }
        return event
    }

    private func calendar(_ id: String) throws -> EventCalendar {
        guard let calendar = calendars.first(where: { $0.id == id }) else { throw MiradorError.NotFound }
        return calendar
    }

    private func source(of calendar: EventCalendar) -> CalendarSource {
        sources.first { $0.id == calendar.sourceId }
            ?? CalendarSource(id: calendar.sourceId, origin: .device, name: "", sendsInvitations: false, oneReminder: false, oneCalendar: false, problem: nil)
    }

    /// The days an event starts on from `first` to `last`; one that lasts days may have started
    /// before.
    private func starts(_ event: Event, from first: Day, to last: Day) -> [Day] {
        guard let start = DayTime(event.draft.start)?.day else { return [] }
        guard let rule = event.draft.rule else { return [start] }
        let from = max(start, first.adding(-7))
        let until = min(last, rule.until.flatMap { Day($0) } ?? last)
        guard from <= until else { return [] }
        let weekdays = Set(rule.weekdays.map { Int($0.weekday) })
        return (from...until).filter { day in
            switch rule.frequency {
            case .daily: true
            case .weekly: weekdays.isEmpty ? day.weekday == start.weekday : weekdays.contains(day.weekday)
            case .monthly: day.ofMonth == start.ofMonth
            case .yearly: (day.month, day.ofMonth) == (start.month, start.ofMonth)
            }
        }
    }

    private func row(_ event: Event, on day: Day) -> EventRow {
        let draft = event.draft
        let calendar = calendars.first { $0.id == event.calendar }
        let start = DayTime(draft.start) ?? DayTime(today, minutes: 0)
        let end = DayTime(draft.end) ?? start
        let last = end.day.adding(start.day.distance(to: day))
        // The draft's last day is its own; the row ends at the midnight after it.
        let until = draft.allDay ? last.adding(1).start(in: zone) : DayTime(last, minutes: end.minutes).date(in: zone)
        return EventRow(
            key: event.key, occurrence: draft.rule == nil ? nil : day.text, title: draft.title, place: draft.place,
            startsAtMs: DayTime(day, minutes: draft.allDay ? 0 : start.minutes).date(in: zone).milliseconds, endsAtMs: until.milliseconds,
            firstDay: draft.allDay ? day.text : nil, lastDay: draft.allDay ? last.text : nil,
            color: calendar?.color ?? 0, writable: calendar?.writable ?? false, cancelled: false, free: draft.free, answer: event.answer, waits: false
        )
    }

    // MARK: What the demo has planned

    static let sampleSources = [
        CalendarSource(
            id: "account", origin: .account(address: "https://caldav.riangle.com", user: SampleData.work.email, mailAccountId: SampleData.work.id),
            name: SampleData.work.email, sendsInvitations: true, oneReminder: false, oneCalendar: false, problem: nil
        ),
        CalendarSource(id: "link", origin: .link(url: "https://example.com/holidays.ics"), name: "", sendsInvitations: false, oneReminder: false, oneCalendar: false, problem: nil),
    ]

    static let sampleCalendars = [
        EventCalendar(id: work, sourceId: "account", name: "Work", color: 0x7C5CFF, writable: true, shown: true),
        EventCalendar(id: personal, sourceId: "account", name: "Personal", color: 0x1FA88A, writable: true, shown: true),
        EventCalendar(id: holidays, sourceId: "link", name: "Holidays", color: 0xE0862B, writable: false, shown: true),
    ]

    static func draft(
        _ start: DayTime, _ end: DayTime, title: String = "", place: String = "", allDay: Bool = false, notes: String = "",
        rule: EventRule? = nil, reminders: [Int64] = [], guests: [EventPerson] = []
    ) -> EventDraft {
        EventDraft(
            title: title, place: place, notes: notes, link: "", allDay: allDay, start: start.text, end: end.text, zone: nil, endZone: nil,
            rule: rule, reminders: reminders, guests: guests, free: false, privacy: .public, categories: [], was: ""
        )
    }

    static func weekly(_ weekdays: [UInt8]) -> EventRule {
        EventRule(
            frequency: .weekly, interval: 1, weekdays: weekdays.map { RuleWeekday(weekday: $0, which: 0) }, until: nil, count: nil,
            custom: false, text: ""
        )
    }

    static func sampleEvents(around today: Day) -> [Event] {
        let monday = CalendarLayout.weekStart(today, first: 1)
        func at(_ day: Day, _ hour: Int, _ minute: Int = 0) -> DayTime { DayTime(day, minutes: hour * 60 + minute) }
        let maya = EventPerson(name: "Maya Chen", email: "maya@northwind.studio")
        let jonas = EventPerson(name: "Jonas Weber", email: "jonas@northwind.studio")
        let first = monday.adding(-56)
        return [
            Event(
                calendar: work, address: "standup",
                draft: draft(at(first, 9, 30), at(first, 9, 45), title: "Standup", rule: weekly([1, 3, 5]), reminders: [5]),
                join: "https://meet.google.com/abc-defg-hij"
            ),
            Event(
                calendar: work, address: "review",
                draft: draft(
                    at(today, 11), at(today, 12), title: "Design review", place: "Studio, second floor",
                    notes: "The new icon, then the calendar.", reminders: [10], guests: [maya, jonas]
                ),
                organizer: maya, answers: [maya.email: .yes, jonas.email: .maybe], answer: EventAnswer.none
            ),
            Event(calendar: work, address: "focus", draft: draft(at(today, 11, 30), at(today, 13), title: "Focus time")),
            Event(calendar: personal, address: "lunch", draft: draft(at(today, 13), at(today, 14), title: "Lunch with Ana", place: "Café Lomi")),
            Event(calendar: personal, address: "run", draft: draft(at(today, 18, 30), at(today, 19, 30), title: "Evening run")),
            Event(calendar: personal, address: "dentist", draft: draft(at(today.adding(1), 8, 15), at(today.adding(1), 9), title: "Dentist", reminders: [60, 1_440])),
            Event(calendar: work, address: "launch", draft: draft(at(today.adding(2), 15), at(today.adding(2), 16, 30), title: "Launch planning", reminders: [15])),
            Event(calendar: work, address: "offsite", draft: draft(at(today.adding(5), 0), at(today.adding(7), 0), title: "Team offsite", place: "Lisbon", allDay: true)),
            Event(calendar: personal, address: "birthday", draft: draft(at(today.adding(3), 0), at(today.adding(3), 0), title: "Mina’s birthday", allDay: true)),
            Event(calendar: holidays, address: "holiday", draft: draft(at(today.adding(9), 0), at(today.adding(9), 0), title: "Public holiday", allDay: true)),
            Event(calendar: personal, address: "flight", draft: draft(at(today.adding(4), 22), at(today.adding(5), 1, 30), title: "Flight to Lisbon")),
            Event(calendar: personal, address: "concert", draft: draft(at(today.adding(-6), 20), at(today.adding(-6), 22, 30), title: "Concert")),
        ]
    }
}
