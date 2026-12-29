import Foundation
import MiradorCore
import Testing
@testable import Mirador

/// An event being written: its times, its guests, and which of a series a change is for. The
/// rules are the engine's own.
@MainActor
struct EventFormTests {
    private let day = Day(year: 2026, month: 12, day: 9)
    private let key = EventKey(calendarId: "work", address: "lunch")

    private func at(_ day: Day, _ hour: Int, _ minute: Int = 0) -> DayTime { DayTime(day, minutes: hour * 60 + minute) }

    private var lunch: EventDraft { SampleCalendar.draft(at(day, 13), at(day, 14), title: "Lunch") }

    private func form(_ draft: EventDraft? = nil, key: EventKey? = nil, occurrence: String? = nil, guestsTold: Bool = false) -> EventForm {
        EventForm(draft ?? lunch, in: "work", key: key, occurrence: occurrence, guestsTold: guestsTold)
    }

    @Test func theEndGoesAlongWithTheStart() {
        let form = form()
        #expect(!form.isChanged)
        form.starts(at: at(day, 15, 30))
        #expect(form.end == at(day, 16, 30))
        form.starts(at: at(day.adding(2), 15, 30))
        #expect(form.start == at(day.adding(2), 15, 30))
        #expect(form.end == at(day.adding(2), 16, 30))
        form.ends(at: at(day.adding(2), 18))
        #expect(form.end == at(day.adding(2), 18))
        #expect(form.isChanged)
    }

    @Test func aWeeklyRuleGoesToTheDayTheEventDoes() {
        let form = form()
        #expect(form.ruleChoices.count > 3)
        form.repeats(form.ruleChoices.first { $0.frequency == .weekly && $0.interval == 1 && $0.weekdays.count <= 1 })
        form.starts(at: at(day.adding(1), 13))
        #expect(form.draft.rule.map { $0.weekdays.isEmpty || $0.weekdays.map(\.weekday) == [4] } == true)
    }

    @Test func aWeekKeepsOneDayAtLeast() {
        let form = form()
        form.repeats(SampleCalendar.weekly([3]))
        form.toggle(weekday: 5)
        #expect(form.draft.rule?.weekdays.map(\.weekday).sorted() == [3, 5])
        form.toggle(weekday: 3)
        form.toggle(weekday: 5)
        #expect(form.draft.rule?.weekdays.isEmpty == false)
    }

    @Test func anEndBeforeTheStartIsNotSaved() {
        let form = form()
        form.ends(at: at(day, 12))
        #expect(!form.check())
        #expect(form.refusal == "The event ends before it starts.")
        // Put right, the reason goes.
        form.ends(at: at(day, 14, 30))
        #expect(form.refusal == nil)
        #expect(form.check())
    }

    @Test func wholeDaysAndTimesHaveRemindersOfTheirOwn() {
        var draft = lunch
        draft.reminders = [10]
        let form = form(draft)
        form.setAllDay(true)
        #expect(form.draft.allDay)
        #expect(form.draft.reminders.isEmpty)
        #expect(form.check())
        form.setAllDay(false)
        #expect(form.start == at(day, 9))
        #expect(form.end == at(day, 10))
    }

    @Test func aCalendarWithOneReminderChangesTheOneItHas() {
        let form = form()
        form.remind(30, onlyOne: false)
        form.remind(10, onlyOne: false)
        form.remind(10, onlyOne: false)
        #expect(form.draft.reminders == [10, 30])
        form.remind(60, onlyOne: true)
        #expect(form.draft.reminders == [60])
        form.forget(60)
        #expect(form.draft.reminders.isEmpty)
    }

    @Test func aGuestIsAddedByAddressAndOnlyOnce() {
        let form = form()
        form.typingGuest = "Ana Ruiz <ana@example.com>,"
        #expect(form.addTypedGuest())
        #expect(form.draft.guests == [EventPerson(name: "Ana Ruiz", email: "ana@example.com")])
        #expect(form.typingGuest.isEmpty)
        form.typingGuest = "ANA@example.com"
        #expect(form.addTypedGuest())
        #expect(form.draft.guests.count == 1)
        form.takeAway(form.draft.guests[0])
        #expect(form.draft.guests.isEmpty)
    }

    @Test func aGuestStillInTheFieldIsAddedAsItIsSavedOrHoldsItBack() {
        let form = form()
        form.typingGuest = "ana@example.com"
        #expect(form.isChanged)
        #expect(form.check())
        #expect(form.draft.guests.map(\.email) == ["ana@example.com"])
        form.typingGuest = "ana"
        #expect(!form.check())
        #expect(form.refusal == "That isn’t a whole email address.")
        #expect(form.typingGuest == "ana")
    }

    @Test func onlyAnEventOfASeriesAsksWhichOfThem() {
        var series = lunch
        series.rule = SampleCalendar.weekly([3])
        #expect(form().scopes == [.all])
        #expect(form(key: key).scopes == [.all])
        let one = form(series, key: key, occurrence: "2026-12-09")
        #expect(one.scopes == [.one, .following, .all])
        // Another rule is for more than one of them.
        one.repeats(SampleCalendar.weekly([4]))
        #expect(one.scopes == [.following, .all])
        // Another calendar is for all.
        one.calendarID = "personal"
        #expect(one.scopes == [.all])
    }

    @Test func guestsAreToldOnlyWhereTheServerTellsThem() {
        var invited = lunch
        invited.guests = [EventPerson(name: nil, email: "ana@example.com")]
        #expect(form(invited, key: key, guestsTold: true).tellsGuests)
        #expect(!form(invited, key: key).tellsGuests)
        #expect(!form(key: key, guestsTold: true).tellsGuests)
        // The last one taken away hears that too.
        let emptied = form(invited, key: key, guestsTold: true)
        emptied.takeAway(emptied.draft.guests[0])
        #expect(emptied.tellsGuests)
    }
}
