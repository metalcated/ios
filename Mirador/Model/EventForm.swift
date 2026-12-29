import Foundation
import MiradorCore
import Observation

/// An event being written or changed. It keeps what the editor shows as the engine's own
/// `EventDraft`, so what the editor has no field for goes back as it came.
@Observable
final class EventForm: Identifiable {
    /// The event being changed; nil for a new one.
    let key: EventKey?
    /// Which of its series it is.
    let occurrence: String?
    /// The calendar's server tells the guests when it is changed.
    let guestsTold: Bool

    private(set) var draft: EventDraft
    var calendarID: String
    /// A guest typed and not added yet.
    var typingGuest = ""
    var isSaving = false
    /// Why it cannot be saved as it is.
    var refusal: String?

    @ObservationIgnored private let first: EventDraft
    @ObservationIgnored private let firstCalendar: String

    init(_ draft: EventDraft, in calendar: String, key: EventKey? = nil, occurrence: String? = nil, guestsTold: Bool = false) {
        self.draft = draft
        first = draft
        calendarID = calendar
        firstCalendar = calendar
        self.key = key
        self.occurrence = occurrence
        self.guestsTold = guestsTold
    }

    var isNew: Bool { key == nil }
    var isChanged: Bool { draft != first || calendarID != firstCalendar || !typingGuest.trimmingCharacters(in: .whitespaces).isEmpty }
    var changesCalendar: Bool { !isNew && calendarID != firstCalendar }

    var start: DayTime { DayTime(draft.start) ?? DayTime(.now) }
    var end: DayTime { DayTime(draft.end) ?? start }

    func change(_ change: (inout EventDraft) -> Void) {
        change(&draft)
        refusal = nil
    }

    // MARK: When

    /// Another start: the end keeps its distance, and a rule its days.
    func starts(at start: DayTime) {
        guard let moved = try? eventDraftStarting(draft: draft, start: start.text) else { return }
        change { $0 = moved }
    }

    func ends(at end: DayTime) { change { $0.end = end.text } }

    /// Whole days, or times again: the days stay. Its reminders are of the other kind then
    /// (minutes before a start at midnight), so they start over.
    func setAllDay(_ on: Bool) {
        guard draft.allDay != on else { return }
        let (start, end) = (start, end)
        change { draft in
            draft.allDay = on
            draft.reminders = []
            if !on {
                // From nine on its first day to ten on its last.
                draft.start = DayTime(start.day, minutes: 9 * 60).text
                draft.end = DayTime(end.day, minutes: 10 * 60).text
            }
        }
    }

    // MARK: Repeating

    func repeats(_ rule: EventRule?) { change { $0.rule = rule } }

    /// Weekly: the day taken in or out; never its last one.
    func toggle(weekday: Int) {
        guard let rule = draft.rule, let toggled = try? eventRuleToggling(rule: rule, weekday: UInt8(weekday), start: draft.start) else { return }
        repeats(toggled)
    }

    /// The usual rules for the day it starts on.
    var ruleChoices: [EventRule] { (try? eventRuleChoices(day: start.day.text)) ?? [] }

    // MARK: Reminders

    func remind(_ minutes: Int64, onlyOne: Bool) {
        change { $0.reminders = onlyOne ? [minutes] : Set($0.reminders + [minutes]).sorted() }
    }

    func forget(_ reminder: Int64) { change { $0.reminders.removeAll { $0 == reminder } } }

    // MARK: Guests

    /// Adds the guest typed; false, and why, for one with no whole address.
    @discardableResult
    func addTypedGuest() -> Bool {
        let typed = typingGuest.trimmingCharacters(in: CharacterSet(charactersIn: ",;").union(.whitespaces))
        guard !typed.isEmpty else { return true }
        // "Ana Ruiz <ana@example.com>" as a contact is pasted.
        let parts = typed.split(separator: "<", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        let address = (parts.count > 1 ? parts[1].replacing(">", with: "") : typed).trimmingCharacters(in: .whitespaces)
        guard isEmailAddress(text: address) else {
            refusal = String(localized: "That isn’t a whole email address.")
            return false
        }
        let name = parts.count > 1 ? parts[0].trimmingCharacters(in: CharacterSet(charactersIn: "\"").union(.whitespaces)) : ""
        add(EventPerson(name: name.isEmpty ? nil : name, email: address))
        return true
    }

    func add(_ guest: EventPerson) {
        change { draft in
            guard !draft.guests.contains(where: { $0.email.lowercased() == guest.email.lowercased() }) else { return }
            draft.guests.append(guest)
        }
        typingGuest = ""
    }

    func takeAway(_ guest: EventPerson) { change { $0.guests.removeAll { $0 == guest } } }

    // MARK: Saving

    /// Whether it can be saved as it is; `refusal` says why not.
    func check() -> Bool {
        guard addTypedGuest() else { return false }
        guard !eventEndsBeforeStart(draft: draft) else {
            refusal = String(localized: "The event ends before it starts.")
            return false
        }
        return true
    }

    /// How much of a series the change can be for: nothing to ask of an event that does not
    /// repeat, or of one that goes to another calendar (all of it does). A rule is the
    /// series', so with another one "Only this event" is no choice.
    var scopes: [EventScope] {
        if isNew || occurrence == nil || changesCalendar { return [.all] }
        return draft.rule == first.rule ? [.one, .following, .all] : [.following, .all]
    }

    /// The guests hear of it: there are some, or were, and the calendar's server tells them.
    var tellsGuests: Bool { !isNew && guestsTold && !(first.guests.isEmpty && draft.guests.isEmpty) }
}

/// One is only itself: two with the same words are two events.
nonisolated extension EventForm: Equatable {
    static func == (one: EventForm, other: EventForm) -> Bool { one === other }
}
