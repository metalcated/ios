import Foundation
import MiradorCore

/// The calendar: what its screens show, its events and what is done with them, syncing and
/// reminders. The engine keeps the events, on the device, and sends the changes; the calendars
/// themselves are added in `AppModel+Calendars`.
extension AppModel {
    /// What opens once the calendar's sheet is gone.
    enum AfterCalendarSheet {
        /// An answer to an invitation, or a message to the guests.
        case message(Composer)
        /// Reminders need iOS's leave to notify.
        case notifications
    }

    /// How often the calendars sync by themselves, and at least when the calendar comes in front.
    static let calendarSyncInterval: TimeInterval = 15 * 60
    static let calendarShownInterval: TimeInterval = 60
    /// Minutes before a new event that its reminder comes, until changed (as on the Mac).
    nonisolated static let standardReminder: Int64 = 15
    private nonisolated static let mostFound: UInt32 = 60

    private var dayTimeNow: DayTime { DayTime(clock.now()) }

    // MARK: Reading

    /// The calendars and the events around the day in front, as the device has them. Disk the
    /// first time.
    func readCalendar(report: Bool = false) async {
        let reach = calendar.reach
        calendarReads += 1
        let turn = calendarReads
        let zone = TimeZone.current
        let read = await engine(report: report) { engine -> (CalendarList, [EventRow]) in
            _ = engine.setCalendarTimeZone(name: zone.identifier)
            let from = reach.lowerBound.start(in: zone).milliseconds
            let to = reach.upperBound.adding(1).start(in: zone).milliseconds
            return (try engine.calendars(), try engine.events(fromMs: from, toMs: to))
        }
        // One read started later has what is newer.
        guard let (list, events) = read, turn == calendarReads else { return }
        calendar.list = list
        calendar.events = CalendarLayout.byDay(events, in: reach, zone: zone)
        calendar.loaded = reach
        calendar.today = dayTimeNow.day
        await readCalendarSearch()
        // The event that is open may have been changed, or be gone.
        if case .event(let row, _) = calendar.sheet { await readEvent(row.key, row.occurrence) }
    }

    private func readEvent(_ key: EventKey, _ occurrence: String?) async {
        guard let host else { return }
        do throws(MailError) {
            let details = try await host.call { try $0.event(key: key, occurrence: occurrence) }
            if calendar.shows(key, occurrence) { calendar.sheet = .event(details.row, details) }
        } catch .notFound {
            if calendar.shows(key, occurrence) { calendar.sheet = nil }
        } catch {
            handle(error, account: nil, report: true)
        }
    }

    // MARK: Looking at it

    /// The calendar came in front: as the device has it, then synced when that was a while ago.
    func calendarShown() async {
        if calendar.list == nil {
            calendar.span = keptCalendarSpan
            calendar.day = dayTimeNow.day
        }
        await readCalendar(report: true)
        // Neither waits for the other: each may ask a server.
        async let brought: Void = bringMailCalendars()
        await syncCalendarsIfDue(every: Self.calendarShownInterval)
        await brought
    }

    private var keptCalendarSpan: CalendarSpan {
        deviceDefaults.string(forKey: CalendarSpan.key).flatMap(CalendarSpan.init) ?? .month
    }

    /// `day` in front, in the view shown or in another one.
    func showDay(_ day: Day, in span: CalendarSpan? = nil) {
        if let span, span != calendar.span {
            deviceDefaults.set(span.rawValue, forKey: CalendarSpan.key)
            calendar.span = span
        }
        calendar.day = day
        calendar.agendaDays = CalendarState.agendaStep
        readMissingDays()
    }

    func showToday() { showDay(dayTimeNow.day) }

    /// The agenda's "Show later events".
    func showLaterEvents() {
        calendar.agendaDays += CalendarState.agendaStep
        readMissingDays()
    }

    /// Reads the events when the days shown are not all among those read.
    private func readMissingDays() {
        let reach = calendar.reach
        if let loaded = calendar.loaded, loaded.lowerBound <= reach.lowerBound, loaded.upperBound >= reach.upperBound { return }
        Task { await readCalendar() }
    }

    /// Searches the events, those to come first; nothing typed closes the search.
    func searchCalendar(_ query: String) async {
        calendar.query = query
        calendar.found = query.trimmingCharacters(in: .whitespaces).isEmpty ? nil : calendar.found ?? []
        await readCalendarSearch()
    }

    private func readCalendarSearch() async {
        let query = calendar.query
        let words = query.trimmingCharacters(in: .whitespaces)
        guard !words.isEmpty, let found = await engine(work: { try $0.searchEvents(query: words, most: Self.mostFound) }) else { return }
        if calendar.query == query { calendar.found = found }
    }

    // MARK: The sheet over it

    /// The root view's sheet: swiping it away closes it.
    var showsCalendarSheet: Bool {
        get { calendar.sheet != nil && phase == .signedIn }
        set { if !newValue { calendar.sheet = nil } }
    }

    /// The sheet is gone: what waited for that opens now.
    func calendarSheetClosed() {
        calendar.adding = nil
        let next = afterCalendarSheet
        afterCalendarSheet = nil
        switch next {
        case .message(let composer): present(composer)
        case .notifications:
            asksToRemind = true
            isAskingForNotifications = true
        case nil: break
        }
    }

    func openEvent(_ row: EventRow) async {
        calendar.sheet = .event(row, nil)
        await readEvent(row.key, row.occurrence)
    }

    /// An event found by its key alone: a reminder that was tapped, or an invitation's. The
    /// calendar comes in front on its day.
    func openEvent(_ key: EventKey, occurrence: String?) async {
        let zone = TimeZone.current.identifier
        let read = await engine(report: true) { engine in
            _ = engine.setCalendarTimeZone(name: zone)
            return try engine.event(key: key, occurrence: occurrence)
        }
        guard let details = read else { return }
        if calendar.list == nil { calendar.span = keptCalendarSpan }
        calendar.day = details.row.days().lowerBound
        calendar.sheet = .event(details.row, details)
        calendar.isAskedFor = true
        await readCalendar()
    }

    // MARK: Writing an event

    /// A new event at `start`, or at the next hour of the day in front; with no calendar to
    /// put it in, the way to add one.
    func startEvent(at start: DayTime? = nil, allDay: Bool = false) async {
        let now = dayTimeNow
        let from = start ?? CalendarLayout.nextStart(on: calendar.list == nil ? now.day : calendar.day, now: now)
        let to = allDay ? from : from.adding(minutes: 60)
        let zone = TimeZone.current.identifier
        let chosen = calendarForEvents
        let made = await engine(report: true) { engine -> (String?, EventDraft) in
            _ = engine.setCalendarTimeZone(name: zone)
            var draft = try engine.newEventDraft(start: from.text, end: to.text, allDay: allDay)
            if !allDay { draft.reminders = [Self.standardReminder] }
            return (try engine.calendarForNewEvent(chosen: chosen), draft)
        }
        guard let (calendarID, draft) = made else { return }
        if calendar.list == nil { await readCalendar() }
        calendar.sheet = calendarID.map { .edit(EventForm(draft, in: $0)) } ?? .calendars
    }

    /// The calendar the last event was written to, which the next one starts in.
    private(set) var calendarForEvents: String? {
        get { deviceDefaults.string(forKey: "Calendar.ForEvents") }
        set { deviceDefaults.set(newValue, forKey: "Calendar.ForEvents") }
    }

    func editEvent(_ row: EventRow) async {
        let read = await engine(report: true) { engine in
            (try engine.eventDraft(key: row.key, occurrence: row.occurrence), try engine.event(key: row.key, occurrence: row.occurrence))
        }
        guard let (draft, details) = read else { return }
        calendar.sheet = .edit(EventForm(draft, in: row.key.calendarId, key: row.key, occurrence: row.occurrence, guestsTold: details.guestsTold))
    }

    /// The same again as a new event, without its guests: they were asked to the other one.
    func duplicateEvent(_ row: EventRow) async {
        let made = await engine(report: true) { engine -> (String?, EventDraft) in
            let from = try engine.eventDraft(key: row.key, occurrence: row.occurrence)
            var copy = try engine.newEventDraft(start: from.start, end: from.end, allDay: from.allDay)
            copy.title = from.title
            copy.place = from.place
            copy.notes = from.notes
            copy.link = from.link
            copy.zone = from.zone
            copy.endZone = from.endZone
            copy.reminders = from.reminders
            copy.free = from.free
            copy.privacy = from.privacy
            copy.categories = from.categories
            return (try engine.calendarForNewEvent(chosen: row.key.calendarId), copy)
        }
        guard let (calendarID, draft) = made, let calendarID else { return }
        calendar.sheet = .edit(EventForm(draft, in: calendarID))
    }

    /// Saves what the editor has, for as much of its series as `scope` says, and closes it.
    func saveEvent(_ form: EventForm, for scope: EventScope) async {
        guard let host, !form.isSaving, form.check() else { return }
        form.isSaving = true
        defer { form.isSaving = false }
        let (key, occurrence, calendarID, draft, moves) = (form.key, form.occurrence, form.calendarID, form.draft, form.changesCalendar)
        do throws(MailError) {
            try await host.call { engine in
                guard let key else {
                    _ = try engine.addEvent(calendarId: calendarID, draft: draft)
                    return
                }
                try engine.changeEvent(key: key, occurrence: occurrence, scope: scope, draft: draft)
                if moves { _ = try engine.moveEvent(key: key, calendarId: calendarID) }
            }
        } catch {
            form.refusal = error.message
            return
        }
        calendarForEvents = calendarID
        // Where it is now, when that is not what the calendar shows.
        if key == nil, calendar.span != .agenda { calendar.day = form.start.day }
        if !draft.reminders.isEmpty, await shouldAskToRemind() { afterCalendarSheet = .notifications }
        calendar.sheet = nil
        show(Toast(icon: .calendar, text: key == nil ? String(localized: "Event added") : String(localized: "Event saved")))
        await calendarChanged()
    }

    /// The first event with a reminder asks for iOS's leave to notify, as the first new mail does.
    private func shouldAskToRemind() async -> Bool {
        guard !notificationStore.asked else { return false }
        return await notifier.permission() == .notAsked
    }

    func deleteEvent(_ row: EventRow, for scope: EventScope) async {
        let deleted: Void? = await engine(report: true) { try $0.deleteEvent(key: row.key, occurrence: row.occurrence, scope: scope) }
        guard deleted != nil else { return }
        calendar.sheet = nil
        show(Toast(icon: .trash, text: String(localized: "Event deleted")))
        await calendarChanged()
    }

    // MARK: Answering

    /// The person's answer to an event they are invited to, for all of a series or the one
    /// shown. Where the calendar's server does not tell the organizer, the answer opens as an
    /// email to send.
    func answerEvent(_ row: EventRow, _ answer: EventAnswer, all: Bool) async {
        guard let host else { return }
        let occurrence = all ? nil : row.occurrence
        do throws(MailError) {
            let reply = try await host.call { try $0.answerEvent(key: row.key, occurrence: occurrence, answer: answer) }
            await calendarChanged()
            guard let reply, let message = await answerMessage(reply) else { return }
            afterCalendarSheet = .message(message)
            calendar.sheet = nil
        } catch {
            handle(error, account: nil, report: true)
        }
    }

    /// An answer as an email to the organizer, with the calendar file that tells their
    /// calendar, for the person to send.
    func answerMessage(_ reply: EventReply) async -> Composer? {
        let owner = reply.accountId.flatMap { id in accounts.contains { $0.id == id } ? id : nil }
        guard let from = owner ?? defaultFrom else { return nil }
        let composer = Composer(kind: .new, from: from)
        composer.alias = account(from)?.alias(reply.from)
        composer.to = [reply.to.email]
        composer.subject = switch reply.answer {
        case .maybe: String(localized: "Maybe: \(reply.title)")
        case .no: String(localized: "Declined: \(reply.title)")
        case .yes, .none: String(localized: "Accepted: \(reply.title)")
        }
        composer.files = [Composer.File(name: "invite.ics", mime: "text/calendar", bytes: reply.file)]
        await finish(composer)
        return composer
    }

    /// A message to everyone on an event but the person themselves.
    func writeToGuests(of details: EventDetails) async {
        guard let from = defaultFrom else { return }
        var seen = Set(ownAddresses.map { $0.lowercased() })
        let composer = Composer(kind: .new, from: from)
        composer.alias = account(from)?.newMessageAlias
        composer.to = ([details.organizer].compactMap(\.self) + details.guests.filter { !$0.isMe }.map(\.person))
            .map(\.email).filter { seen.insert($0.lowercased()).inserted }
        composer.subject = details.row.title
        await finish(composer)
        afterCalendarSheet = .message(composer)
        calendar.sheet = nil
    }

    /// What every new message starts with.
    private func finish(_ composer: Composer) async {
        composer.applyAlwaysBcc(account(composer.from)?.alwaysBcc ?? [])
        composer.signature = await startingSignature(for: composer.from, alias: composer.alias)
        await startProtected(composer)
    }

    // MARK: Invitations in an email

    /// The events of a calendar file in an email, and what can be done with each here; none
    /// for a file that is not one.
    func invitations(in file: Data) async -> [EventInvitation] {
        let zone = TimeZone.current.identifier
        let chosen = calendarForEvents
        return await engine { engine in
            _ = engine.setCalendarTimeZone(name: zone)
            return try engine.eventInvitations(file: file, chosen: chosen)
        } ?? []
    }

    /// Puts an invitation's event in a calendar. Whether it is there.
    func addInvitation(_ file: Data, uid: String, to calendarID: String) async -> Bool {
        let added = await engine(report: true) { try $0.addFromInvitation(file: file, uid: uid, calendarId: calendarID) }
        guard added != nil else { return false }
        if calendar.list == nil { await readCalendar() }
        let name = calendar.calendar(calendarID)?.shownName ?? String(localized: "Calendar")
        show(Toast(icon: .calendar, text: String(localized: "Added to \(name).")))
        await calendarChanged()
        return true
    }

    /// Takes the newer copy an email has of an event over into the calendar.
    func updateFromInvitation(_ file: Data, uid: String, _ key: EventKey) async -> Bool {
        let updated: Void? = await engine(report: true) { try $0.updateFromInvitation(file: file, uid: uid, key: key) }
        guard updated != nil else { return false }
        show(Toast(icon: .calendar, text: String(localized: "Event saved")))
        await calendarChanged()
        return true
    }

    /// Takes an event that was called off out of the calendar.
    func removeCalledOff(_ file: Data, uid: String, _ key: EventKey) async -> Bool {
        let removed: Void? = await engine(report: true) { try $0.removeCalledOff(file: file, uid: uid, key: key) }
        guard removed != nil else { return false }
        show(Toast(icon: .trash, text: String(localized: "Event deleted")))
        await calendarChanged()
        return true
    }

    /// Accept, Maybe or Decline on an invitation in an email that came to `account`: nil when
    /// it was not taken, else the message that tells the organizer, where one is needed.
    func answerInvitation(_ file: Data, uid: String, in account: Account.ID, _ answer: EventAnswer) async -> InvitationAnswer? {
        guard let host else { return nil }
        let chosen = calendarForEvents
        do throws(MailError) {
            let reply = try await host.call { try $0.answerInvitation(file: file, uid: uid, accountId: account, chosen: chosen, answer: answer) }
            await calendarChanged()
            guard let reply else { return InvitationAnswer(message: nil) }
            return InvitationAnswer(message: await answerMessage(reply))
        } catch {
            handle(error, account: nil, report: true)
            return nil
        }
    }

    /// An answer that was taken, and the message to send with it.
    struct InvitationAnswer {
        let message: Composer?
    }

    // MARK: Syncing

    /// Something was changed here: shown at once, its reminders set again, and sent to its server.
    func calendarChanged() async {
        await readCalendar()
        await scheduleEventAlerts()
        if calendar.syncs { Task { await syncCalendars() } }
    }

    /// Sends what was changed here and brings what is new, for one source or all of them. What
    /// went wrong is shown on each calendar's account, and a change a server refused in an
    /// alert; never an alert for being offline. Network.
    func syncCalendars(_ source: String? = nil) async {
        guard !calendar.isSyncing else {
            // The one under way goes once more for it (the engine's own rule), and this returns at once.
            await engine { try $0.syncCalendars(sourceId: source) }
            return
        }
        calendar.isSyncing = true
        calendarSyncedAt = clock.now()
        await engine { try $0.syncCalendars(sourceId: source) }
        calendar.isSyncing = false
        await readCalendar()
        await scheduleEventAlerts()
    }

    /// Syncs when the last time was at least `interval` ago, or changes wait to be sent.
    private func syncCalendarsIfDue(every interval: TimeInterval) async {
        if calendar.list == nil { await readCalendar() }
        guard calendar.syncs, !calendar.isSyncing else { return }
        let waits = await engine { try $0.eventChangesWait() } ?? false
        if waits || clock.now().timeIntervalSince(calendarSyncedAt) >= interval { await syncCalendars() }
    }

    /// While Mirador is in front: the calendars synced, their reminders set, and today moved on
    /// at midnight. Run it from the scene's `.task`; it ends when cancelled.
    func keepCalendarCurrent() async {
        guard phase == .signedIn else { return }
        await readCalendar()
        await scheduleEventAlerts()
        while !Task.isCancelled {
            await syncCalendarsIfDue(every: Self.calendarSyncInterval)
            do { try await clock.sleep(.seconds(60)) } catch { return }
            guard dayTimeNow.day != calendar.today else { continue }
            await readCalendar()
            await scheduleEventAlerts()
        }
    }

    /// A background refresh's part: the reminders ahead set again, then synced when due (which
    /// sets them once more).
    func refreshCalendarInBackground() async {
        await readCalendar()
        await scheduleEventAlerts()
        guard !Task.isCancelled else { return }
        await syncCalendarsIfDue(every: Self.calendarSyncInterval)
    }

    /// The device went to another time zone, or its clock was set: the days and the reminders
    /// follow.
    func clockChanged() async {
        guard phase == .signedIn else { return }
        await readCalendar()
        await scheduleEventAlerts()
    }

    /// What a server would not take was read: the notice goes.
    func refusedChangesSeen() async {
        calendar.list?.refused = []
        await engine { $0.seenRefusedEventChanges() }
    }

    // MARK: Reminders

    /// Hands the reminders of the coming days to iOS, in place of those handed over before: it
    /// shows each at its time, also when Mirador is closed.
    func scheduleEventAlerts() async {
        let now = clock.now()
        let zone = TimeZone.current.identifier
        let ahead = await engine { engine in
            _ = engine.setCalendarTimeZone(name: zone)
            return try engine.eventReminders(fromMs: now.milliseconds, toMs: now.addingTimeInterval(EventAlert.ahead).milliseconds)
        }
        guard let ahead else { return }
        let sound = notificationSoundOption
        let alerts = ahead.filter { !$0.event.cancelled }.prefix(EventAlert.most).map { EventAlert($0, sound: sound) }
        await notifier.setEventAlerts(alerts)
    }
}
