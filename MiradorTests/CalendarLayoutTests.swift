import Foundation
import MiradorCore
import Testing
@testable import Mirador

/// Where days and events go: the days themselves, an event's days, the month's six weeks, the
/// hours side by side, and the lines of long events.
struct CalendarLayoutTests {
    private let zone = TimeZone(identifier: "Europe/Berlin")!
    private let day = Day(year: 2026, month: 12, day: 9)

    private func at(_ day: Day, _ hour: Int, _ minute: Int = 0) -> DayTime { DayTime(day, minutes: hour * 60 + minute) }

    private func event(_ title: String, _ start: DayTime, _ end: DayTime) -> EventRow {
        EventRow(
            key: EventKey(calendarId: "c", address: title), occurrence: nil, title: title, place: "",
            startsAtMs: start.date(in: zone).milliseconds, endsAtMs: end.date(in: zone).milliseconds, firstDay: nil, lastDay: nil,
            color: 0, writable: true, cancelled: false, free: false, answer: nil, waits: false
        )
    }

    private func whole(_ title: String, _ first: Day, _ last: Day) -> EventRow {
        var event = event(title, at(first, 0), at(last.adding(1), 0))
        event.firstDay = first.text
        event.lastDay = last.text
        return event
    }

    // MARK: Days

    @Test func aDayReadsBackAsItIsWritten() {
        #expect(day.text == "2026-12-09")
        #expect(Day("2026-12-09") == day)
        #expect(Day("1970-01-01")?.number == 0)
        #expect(Day("2024-02-29")?.text == "2024-02-29")
        #expect(Day("1899-12-31")?.adding(1).text == "1900-01-01")
        #expect(Day("2026-02-29") == nil)
        #expect(Day("2026-13-01") == nil)
        #expect(Day("today") == nil)
        #expect(DayTime("2026-12-09T14:05") == at(day, 14, 5))
        #expect(DayTime("2026-12-09T14:05:30")?.text == "2026-12-09T14:05")
        #expect(DayTime("2026-12-09T24:00") == nil)
    }

    @Test func weekdaysCountFromMonday() {
        // 9 December 2026 is a Wednesday, and 1 January 1970 was a Thursday.
        #expect(day.weekday == 3)
        #expect(Day(number: 0).weekday == 4)
        #expect(Day(number: -4).weekday == 7)
        #expect((1...7).contains(Day(year: 1890, month: 5, day: 4).weekday))
    }

    @Test func aMonthOnKeepsTheDayWhereThereIsOne() {
        #expect(Day(year: 2027, month: 1, day: 31).adding(months: 1).text == "2027-02-28")
        #expect(day.adding(months: 1).text == "2027-01-09")
        #expect(day.adding(months: -12).text == "2025-12-09")
        #expect(Day(year: 2028, month: 2, day: 10).daysInMonth == 29)
        #expect(day.daysInMonth == 31)
    }

    @Test func aDayStartsAtMidnightWhateverTheClocksDo() {
        // Berlin's clocks go forward on 28 March 2027.
        let forward = Day(year: 2027, month: 3, day: 28)
        #expect(forward.adding(1).start(in: zone).timeIntervalSince(forward.start(in: zone)) == 23 * 3_600)
        #expect(Day(forward.start(in: zone), in: zone) == forward)
        // In Beirut they go forward at midnight itself.
        let beirut = TimeZone(identifier: "Asia/Beirut")!
        #expect(Day(forward.start(in: beirut), in: beirut) == forward)
        #expect(at(day, 23, 30).adding(minutes: 60) == at(day.adding(1), 0, 30))
        #expect(at(day, 0).adding(minutes: -1) == at(day.adding(-1), 23, 59))
        #expect(DayTime(inUTC: at(day, 7, 45).inUTC) == at(day, 7, 45))
    }

    @Test func anEventThatEndsAtMidnightIsNotOnTheNextDay() {
        #expect(event("a", at(day, 22), at(day.adding(1), 0)).days(in: zone) == day...day)
        #expect(event("b", at(day, 22), at(day.adding(1), 0, 30)).days(in: zone) == day...day.adding(1))
        #expect(event("a moment", at(day, 0), at(day, 0)).days(in: zone) == day...day)
    }

    @Test func oneOfWholeDaysKeepsItsDaysInEveryTimeZone() {
        let event = whole("a", day, day.adding(2))
        #expect(event.days(in: zone) == day...day.adding(2))
        #expect(event.days(in: TimeZone(identifier: "America/Los_Angeles")!) == day...day.adding(2))
    }

    @Test func aDayListsLongEventsFirstThenByTheirStart() {
        let late = event("late", at(day, 15), at(day, 16))
        let early = event("early", at(day, 9), at(day, 10))
        let trip = whole("trip", day.adding(-3), day)
        let days = CalendarLayout.byDay([late, early, trip], in: day.adding(-1)...day.adding(1), zone: zone)
        #expect(days[day]?.map(\.title) == ["trip", "early", "late"])
        #expect(Set(days.keys) == [day.adding(-1), day])
    }

    // MARK: The month

    @Test func aMonthIsSixWeeksFromTheWeekOfItsFirstDay() {
        let grid = CalendarLayout.monthGrid(day, first: 1)
        #expect(grid.count == 42)
        #expect(grid.first?.text == "2026-11-30")
        #expect(CalendarLayout.monthGrid(day, first: 7).first?.text == "2026-11-29")
        #expect(CalendarLayout.monthGrid(Day(year: 2026, month: 2, day: 14), first: 7).first?.text == "2026-02-01")
    }

    @Test func aWeekStartsWhereTheDeviceSaysItDoes() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 1
        #expect(CalendarLayout.firstWeekday(calendar) == 7)
        calendar.firstWeekday = 2
        #expect(CalendarLayout.firstWeekday(calendar) == 1)
        calendar.firstWeekday = 7
        #expect(CalendarLayout.firstWeekday(calendar) == 6)
        #expect(CalendarLayout.weekStart(day, first: 7).text == "2026-12-06")
    }

    // MARK: The hours

    @Test func anEventOverMidnightIsOnBothDays() {
        let flight = event("flight", at(day, 22), at(day.adding(1), 1, 30))
        #expect(flight.minutes(on: day, in: zone) == 22 * 60...CalendarLayout.dayMinutes)
        #expect(flight.minutes(on: day.adding(1), in: zone) == 0...90)
        #expect(flight.minutes(on: day.adding(2), in: zone) == nil)
    }

    @Test func anHourThatComesTwiceDoesNotTurnAnEventAround() {
        // The night Berlin's clocks go back: 2:30 the first time (0:30 UTC) to 2:15 the second.
        let back = Day(year: 2026, month: 10, day: 25)
        var night = event("night", at(back, 1), at(back, 1))
        night.startsAtMs = at(back, 0, 30).inUTC.milliseconds
        night.endsAtMs = at(back, 1, 15).inUTC.milliseconds
        #expect(night.minutes(on: back, in: zone) == 150...150)
    }

    @Test func eventsAtTheSameTimeStandSideBySide() {
        typealias Beside = CalendarLayout.Beside
        #expect(CalendarLayout.beside([540...600, 600...660]) == [Beside(column: 0, of: 1), Beside(column: 0, of: 1)])
        #expect(CalendarLayout.beside([540...600, 570...660]) == [Beside(column: 0, of: 2), Beside(column: 1, of: 2)])
        // The third fits under the first, beside the second still.
        #expect(CalendarLayout.beside([540...600, 570...700, 600...660]) == [Beside(column: 0, of: 2), Beside(column: 1, of: 2), Beside(column: 0, of: 2)])
        // One alone after three at once takes what is free beside it.
        #expect(CalendarLayout.beside([540...700, 540...570, 540...570, 600...660])[3] == Beside(column: 1, of: 3, wide: 2))
        #expect(CalendarLayout.beside([]).isEmpty)
    }

    @Test func aShortEventTakesTheRoomItsTitleNeeds() {
        #expect(CalendarLayout.beside([540...545, 550...600]).map(\.of) == [2, 2])
    }

    // MARK: Long events

    @Test func longEventsTakeTheFirstFreeLine() {
        let days = (0..<7).map { day.adding($0) }
        let before = whole("before", day.adding(-4), day.adding(1))
        let over = whole("over", day.adding(1), day.adding(3))
        let after = whole("after", day.adding(2), day.adding(9))
        let short = event("short", at(day, 9), at(day, 10))
        let all = CalendarLayout.byDay([over, after, before, short], in: day...day.adding(6), zone: zone)
        let places = CalendarLayout.longPlaces(days, zone: zone) { all[$0] ?? [] }
        #expect(places.map(\.event.title) == ["before", "over", "after"])
        #expect(places.map(\.from) == [0, 1, 2])
        #expect(places.map(\.days) == [2, 3, 5])
        #expect(places.map(\.line) == [0, 1, 0])
    }

    // MARK: The wide month's weeks

    private func plan(_ events: [EventRow], lines: Int) -> CalendarLayout.WeekPlan {
        let all = CalendarLayout.byDay(events, in: day...day.adding(6), zone: zone)
        return CalendarLayout.weekPlan((0..<7).map { day.adding($0) }, lines: lines, zone: zone) { all[$0] ?? [] }
    }

    @Test func shortEventsTakeTheLinesLongOnesLeave() {
        let trip = whole("trip", day, day.adding(1))
        let week = plan([trip, event("one", at(day, 9), at(day, 10)), event("two", at(day, 11), at(day, 12))], lines: 3)
        #expect(week.long.map(\.line) == [0])
        #expect(week.short.map(\.line) == [1, 2])
        #expect(week.more.isEmpty)
    }

    @Test func aDayWithMoreThanItsLinesSaysHowMany() {
        let events = (0..<5).map { event("\($0)", at(day, 9 + $0), at(day, 10 + $0)) }
        let week = plan(events, lines: 3)
        #expect(week.short.map(\.event.title) == ["0", "1"])
        #expect(week.more == [.init(column: 0, count: 3, line: 2)])
        #expect(plan(Array(events.prefix(3)), lines: 3).more.isEmpty)
    }

    @Test func aLongEventThatDoesNotFitOneOfItsDaysIsCountedOnAll() {
        let first = whole("first", day, day)
        let second = whole("second", day, day)
        let long = whole("third", day, day.adding(1))
        let other = event("short", at(day, 9), at(day, 10))
        // The third is on the first line: it is the longest. The first day has four for two lines.
        let week = plan([first, second, long, other], lines: 2)
        #expect(week.long.map(\.event.title) == ["third"])
        #expect(week.more == [.init(column: 0, count: 3, line: 1)])
        // With no line to spare, not even that one shows, and both days say so.
        let none = plan([first, second, long, other], lines: 1)
        #expect(none.long.isEmpty)
        #expect(none.more == [.init(column: 0, count: 4, line: 0), .init(column: 1, count: 1, line: 0)])
    }

    // MARK: A new event

    @Test func aNewEventIsAtTheNextHourTodayAndAtNineOnAnotherDay() {
        #expect(CalendarLayout.nextStart(on: day, now: at(day, 14, 20)) == at(day, 15))
        #expect(CalendarLayout.nextStart(on: day.adding(1), now: at(day, 14, 20)) == at(day.adding(1), 9))
        #expect(CalendarLayout.nextStart(on: day, now: at(day, 23, 20)) == at(day, 9))
    }

    // MARK: Time zones

    @Test func aTimeZoneIsFoundByItsCity() {
        #expect(CalendarWords.city(ofZone: "America/New_York") == "New York")
        #expect(CalendarWords.city(ofZone: "America/Argentina/Buenos_Aires") == "Buenos Aires")
        #expect(CalendarWords.zones(matching: "new york").contains("America/New_York"))
        #expect(CalendarWords.zones(matching: "BERLIN") == ["Europe/Berlin"])
        #expect(CalendarWords.zones(matching: "  ").isEmpty)
        #expect(CalendarWords.zones(matching: "nowhere at all").isEmpty)
        // One named after no city is not offered.
        #expect(!CalendarWords.zones(matching: "gmt").contains { $0.hasPrefix("Etc/") })
    }
}
