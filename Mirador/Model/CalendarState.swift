import Foundation
import MiradorCore

/// How the calendar is looked at: a month, the hours of a few days or of one, or a list.
nonisolated enum CalendarSpan: String, CaseIterable, Identifiable, Sendable {
    case month, week, day, agenda

    var id: Self { self }

    /// Where the last one chosen is kept.
    static let key = "Calendar.Span"
}

/// The calendar as its screens show it (`AppModel+Calendar`).
nonisolated struct CalendarState: Sendable {
    var span = CalendarSpan.month
    /// The day in front: its month, its week, or itself, as `span` shows it.
    var day = Day(.now)
    var today = Day(.now)
    /// The calendars and where they come from; nil until read.
    var list: CalendarList?
    /// The events of `loaded`'s days, by day: those of whole days first, then by when they start.
    var events: [Day: [EventRow]] = [:]
    var loaded: ClosedRange<Day>?
    /// How many days the agenda lists from `day` on.
    var agendaDays = Self.agendaStep
    var isSyncing = false
    /// What is searched for, and the events found; nil while nothing is.
    var query = ""
    var found: [EventRow]?
    /// What is open over the calendar, or over the mail (a reminder tapped).
    var sheet: CalendarSheet?
    /// Adding a calendar, or signing in to one again, while its page is up.
    var adding: AddingCalendar?
    /// The mail accounts whose calendars can be added, and the providers with a sign-in of
    /// their own in this build.
    var logins: [CalendarMailLogin] = []
    var providers: [CalendarProvider] = []
    /// The accounts whose mail is here without their calendars, at Microsoft or at Google with an
    /// app password: those are offered, until they are here or not wanted.
    var offers: [CalendarMailLogin] = []
    /// Something asked for the calendar to be in front (a reminder tapped, an invitation's
    /// event): the layout on screen shows it and takes this back.
    var isAskedFor = false

    /// Days listed in the agenda at first, and more each time later ones are asked for.
    static let agendaStep = 60

    var sources: [CalendarSource] { list?.sources ?? [] }
    var calendars: [EventCalendar] { list?.calendars ?? [] }

    /// Read, and there is none: the calendar says how to add one.
    var isEmpty: Bool { list != nil && calendars.isEmpty && !syncs }
    /// Something here has a server to sync with.
    var syncs: Bool { sources.contains { $0.origin != .device } }

    func calendar(_ id: String) -> EventCalendar? { calendars.first { $0.id == id } }
    func source(_ id: String) -> CalendarSource? { sources.first { $0.id == id } }
    func calendars(of source: String) -> [EventCalendar] { calendars.filter { $0.sourceId == source } }
    func on(_ day: Day) -> [EventRow] { events[day] ?? [] }

    /// The days read around the day in front: what a swipe or two away shows is there already.
    var reach: ClosedRange<Day> {
        switch span {
        case .agenda: day...day.adding(agendaDays - 1)
        case .month, .week, .day: day.firstOfMonth.adding(months: -1).adding(-7)...day.firstOfMonth.adding(months: 2).adding(13)
        }
    }

    /// The event of a key is the one open.
    func shows(_ key: EventKey, _ occurrence: String?) -> Bool {
        guard case .event(let row, _) = sheet else { return false }
        return row.isSame(key, occurrence)
    }
}

/// What is open over the calendar.
nonisolated enum CalendarSheet: Equatable, Sendable {
    /// An event: its row at once, the rest once read.
    case event(EventRow, EventDetails?)
    /// An event being written or changed.
    case edit(EventForm)
    /// The calendars: shown or hidden, named, added and removed.
    case calendars
}

/// How a calendar is added.
nonisolated enum AddWay: Hashable, Sendable {
    /// The calendars of a mail account that is here already.
    case mailAccount(id: String, email: String)
    /// Microsoft's or Google's own page; `source` signs in to one that is here again, as `hint`.
    case provider(CalendarProvider, source: String? = nil, hint: String? = nil)
    /// A Google account by its address and an app password, where this build has no sign-in on
    /// Google's page.
    case google(user: String = "")
    /// Any CalDAV server, by address and password.
    case account
    /// A calendar by link; `ofGoogle`, the secret one Google has for each.
    case link(ofGoogle: Bool = false)
    case device
    /// The server, the user and the password of one that is here, changed.
    case edit(source: String, server: String, user: String)
}

/// A calendar being added.
nonisolated struct AddingCalendar: Equatable, Sendable {
    var way: AddWay
    var isBusy = false
    /// Why it did not work.
    var refusal: String?
    /// The calendars are on this other server: the password goes there only with a yes.
    var elsewhere: String?
}

nonisolated extension EventInvitation {
    /// A calendar here can do something with it; without, the system's is offered as before.
    var hasUse: Bool { stand != .elsewhere && stand != .nothing }
}

// MARK: Where events go

nonisolated extension EventRow {
    /// It lasts whole days, rather than from a time to a time.
    var isAllDay: Bool { firstDay != nil }

    var start: Date { Date(milliseconds: startsAtMs) }
    var end: Date { Date(milliseconds: endsAtMs) }

    /// Whether it is drawn above the hours: whole days, or a day long and more.
    var isLong: Bool { isAllDay || endsAtMs - startsAtMs >= Self.dayLength }

    private static let dayLength: Int64 = 86_400_000

    /// What tells one event of a list from another: a series has one key for all of its events.
    var listID: String { "\(key.calendarId)|\(key.address)|\(occurrence ?? "")|\(startsAtMs)" }

    /// The first and last day it is on. One that ends at midnight is not on the day that
    /// starts then.
    func days(in zone: TimeZone = .current) -> ClosedRange<Day> {
        if let first = firstDay.flatMap({ Day($0) }) {
            return first...max(first, lastDay.flatMap { Day($0) } ?? first)
        }
        let start = DayTime(start, in: zone)
        let end = DayTime(end, in: zone)
        let last = end > start && end.minutes == 0 ? end.day.adding(-1) : end.day
        return start.day...max(start.day, last)
    }

    /// Its minutes on `day`, when it is on it: 0 at the day's start, 1,440 at its end.
    func minutes(on day: Day, in zone: TimeZone = .current) -> ClosedRange<Int>? {
        let days = days(in: zone)
        guard days.contains(day) else { return nil }
        let from = day == days.lowerBound ? DayTime(start, in: zone).minutes : 0
        let end = DayTime(end, in: zone)
        let to = day == days.upperBound && end.day == day ? end.minutes : CalendarLayout.dayMinutes
        // A clock set back can have it end before it starts.
        return from...max(from, to)
    }

    /// The same event, as its key and its place in its series say.
    func isSame(_ key: EventKey, _ occurrence: String?) -> Bool { self.key == key && self.occurrence == occurrence }
}

/// Where the grids put days and events.
nonisolated enum CalendarLayout {
    static let dayMinutes = 24 * 60
    /// An event shorter than this is drawn as if it took this long, so its title shows.
    static let shortestMinutes = 30

    /// The events by each day they are on within `range`: those above the hours first, then
    /// by when they start.
    static func byDay(_ events: [EventRow], in range: ClosedRange<Day>, zone: TimeZone = .current) -> [Day: [EventRow]] {
        var byDay: [Day: [EventRow]] = [:]
        for event in events {
            let days = event.days(in: zone)
            guard days.overlaps(range) else { continue }
            for day in days.clamped(to: range) { byDay[day, default: []].append(event) }
        }
        return byDay.mapValues { events in
            events.sorted { one, other in
                if one.isLong != other.isLong { return one.isLong }
                if one.startsAtMs != other.startsAtMs { return one.startsAtMs < other.startsAtMs }
                if one.endsAtMs != other.endsAtMs { return one.endsAtMs > other.endsAtMs }
                return one.title < other.title
            }
        }
    }

    /// The first day of the week `day` is in; `first` is the weekday a week starts on (1 is Monday).
    static func weekStart(_ day: Day, first: Int) -> Day { day.adding(-((day.weekday - first + 7) % 7)) }

    /// The six weeks a month is drawn as, from the week its first day is in.
    static func monthGrid(_ month: Day, first: Int) -> [Day] {
        let start = weekStart(month.firstOfMonth, first: first)
        return (0..<42).map { start.adding($0) }
    }

    /// Days side by side, a page of them after another: weeks start where the device's do, and
    /// other counts where today is.
    struct DayPages: Hashable, Sendable {
        let count: Int
        /// The first day of page 0.
        let anchor: Day

        init(count: Int, today: Day, firstWeekday: Int) {
            self.count = count
            anchor = count == 7 ? weekStart(today, first: firstWeekday) : today
        }

        func page(of day: Day) -> Int { Int((Double(anchor.distance(to: day)) / Double(count)).rounded(.down)) }
        func first(of page: Int) -> Day { anchor.adding(page * count) }
        func first(with day: Day) -> Day { first(of: page(of: day)) }
        func days(of page: Int) -> [Day] { (0..<count).map { first(of: page).adding($0) } }
    }

    /// The weekday this device starts a week on, as `Day.weekday` counts.
    static func firstWeekday(_ calendar: Calendar = .current) -> Int { (calendar.firstWeekday + 5) % 7 + 1 }

    /// A place beside the others at the same time: its column, of how many, and how many it takes.
    struct Beside: Equatable, Sendable {
        var column = 0
        var of = 1
        var wide = 1
    }

    /// Puts events that overlap side by side, as the desktop's grids do. `times` are minutes,
    /// in order of start.
    static func beside(_ times: [ClosedRange<Int>]) -> [Beside] {
        let shown = times.map { $0.lowerBound..<max($0.upperBound, $0.lowerBound + shortestMinutes) }
        var places = Array(repeating: Beside(), count: times.count)
        var start = 0
        while start < shown.count {
            // Those that hang together: each starts before one before it ends.
            var end = start + 1
            var until = shown[start].upperBound
            while end < shown.count, shown[end].lowerBound < until {
                until = max(until, shown[end].upperBound)
                end += 1
            }
            // Each in the first column that is free by then.
            var columns: [Int] = []
            for index in start..<end {
                let column = columns.firstIndex { $0 <= shown[index].lowerBound } ?? columns.count
                if column == columns.count { columns.append(0) }
                columns[column] = shown[index].upperBound
                places[index].column = column
            }
            for index in start..<end {
                // As far to the right as nothing else is at that time.
                let next = (start..<end)
                    .filter { places[$0].column > places[index].column && shown[$0].overlaps(shown[index]) }
                    .map { places[$0].column }.min() ?? columns.count
                places[index].of = columns.count
                places[index].wide = next - places[index].column
            }
            start = end
        }
        return places
    }

    /// A long event's line over the days shown: from which of them, over how many, and on
    /// which line.
    struct LongPlace: Identifiable, Sendable {
        let event: EventRow
        let from: Int
        let days: Int
        let line: Int

        var id: String { event.listID }
        var columns: Range<Int> { from..<from + days }
    }

    /// The long events of `days` (side by side, in order), each on the first line that is free.
    static func longPlaces(_ days: [Day], zone: TimeZone = .current, events: (Day) -> [EventRow]) -> [LongPlace] {
        guard let first = days.first, let last = days.last else { return [] }
        var seen: Set<String> = []
        let long = days.flatMap(events).filter { $0.isLong && seen.insert($0.listID).inserted }
            .map { (event: $0, days: $0.days(in: zone)) }
            .sorted { one, other in
                if one.days.lowerBound != other.days.lowerBound { return one.days.lowerBound < other.days.lowerBound }
                if one.days.count != other.days.count { return one.days.count > other.days.count }
                return one.event.title < other.event.title
            }
        // Up to which day each line is taken.
        var busy: [Day] = []
        return long.map { event, on in
            let shown = on.clamped(to: first...last)
            let line = busy.firstIndex { $0 < shown.lowerBound } ?? busy.count
            if line == busy.count { busy.append(shown.upperBound) } else { busy[line] = shown.upperBound }
            return LongPlace(event: event, from: first.distance(to: shown.lowerBound), days: shown.count, line: line)
        }
    }

    /// A week of the wide month: which events show, each on one of the `lines` under the days'
    /// numbers, and how many more a day has.
    struct WeekPlan: Sendable {
        struct Short: Identifiable, Sendable {
            let event: EventRow
            let column: Int
            let line: Int

            var id: String { "\(column)|\(event.listID)" }
        }

        struct More: Equatable, Identifiable, Sendable {
            let column: Int
            let count: Int
            let line: Int

            var id: Int { column }
        }

        var long: [LongPlace] = []
        var short: [Short] = []
        var more: [More] = []
    }

    /// Fills `week`'s days: the long events over them, the others on the lines those leave
    /// free. A day with more than its lines keeps the last one to say so.
    static func weekPlan(_ week: [Day], lines: Int, zone: TimeZone = .current, events: (Day) -> [EventRow]) -> WeekPlan {
        let long = longPlaces(week, zone: zone, events: events)
        let columns = week.enumerated().map { column, day in
            let over = long.filter { $0.columns.contains(column) }
            let taken = Set(over.map(\.line))
            let short = events(day).filter { !$0.isLong }
            let free = Array((0...).lazy.filter { !taken.contains($0) }.prefix(short.count))
            let last = max(over.map(\.line).max() ?? -1, free.last ?? -1)
            return (over: over, short: Array(zip(short, free)), fits: last < lines ? lines : lines - 1)
        }
        var plan = WeekPlan()
        // One that does not fit on one of its days shows on none: a bar has no gaps.
        plan.long = long.filter { place in place.columns.allSatisfy { place.line < columns[$0].fits } }
        let shown = Set(plan.long.map(\.id))
        for (column, day) in columns.enumerated() {
            plan.short += day.short.filter { $0.1 < day.fits }.map { WeekPlan.Short(event: $0.0, column: column, line: $0.1) }
            let hidden = day.over.filter { !shown.contains($0.id) }.map(\.line) + day.short.map(\.1).filter { $0 >= day.fits }
            guard let first = hidden.min() else { continue }
            plan.more.append(WeekPlan.More(column: column, count: hidden.count, line: min(first, day.fits)))
        }
        return plan
    }

    /// The next whole hour of `day` for a new event: from now today, else at nine.
    static func nextStart(on day: Day, now: DayTime) -> DayTime {
        day == now.day && now.minutes < 23 * 60 ? DayTime(day, minutes: (now.minutes / 60 + 1) * 60) : DayTime(day, minutes: 9 * 60)
    }
}
