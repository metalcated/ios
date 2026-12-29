import Foundation
import MiradorCore

/// What the calendar says about days, times, rules and reminders, in the device's language and
/// clock.
nonisolated enum CalendarWords {
    // MARK: Days

    /// A day's own words: its noon in UTC, read in UTC, is that day everywhere.
    private static func text(_ day: Day, _ style: (Date.FormatStyle) -> Date.FormatStyle) -> String {
        day.noonInUTC.formatted(style(Date.FormatStyle(timeZone: .gmt)))
    }

    /// "December 2026".
    static func month(_ day: Day) -> String { capitalized(text(day) { $0.month(.wide).year() }) }
    /// "Dec 2026".
    static func shortMonth(_ day: Day) -> String { capitalized(text(day) { $0.month(.abbreviated).year() }) }
    /// "Dec".
    static func shortMonthAlone(_ day: Day) -> String { text(day) { $0.month(.abbreviated) } }
    /// "Thursday, November 5".
    static func day(_ day: Day) -> String { capitalized(text(day) { $0.weekday(.wide).month(.wide).day() }) }
    /// "Thu, Nov 5", with its year only when that is not this one.
    static func shortDay(_ day: Day, today: Day = Day(.now)) -> String {
        text(day) { day.year == today.year ? $0.weekday(.abbreviated).month(.abbreviated).day() : $0.weekday(.abbreviated).month(.abbreviated).day().year() }
    }
    /// "November 5".
    static func monthDay(_ day: Day) -> String { text(day) { $0.month(.wide).day() } }
    /// "Nov 5, 2026".
    static func monthDayYear(_ day: Day) -> String { text(day) { $0.month(.abbreviated).day().year() } }

    /// The days of the week as this device starts it, as `Day.weekday` counts them.
    static var weekdays: [Int] {
        let first = CalendarLayout.firstWeekday()
        return (0..<7).map { (first - 1 + $0) % 7 + 1 }
    }

    static func weekday(_ weekday: Int) -> String { Calendar.current.standaloneWeekdaySymbols[weekday % 7] }
    static func shortWeekday(_ weekday: Int) -> String { Calendar.current.shortStandaloneWeekdaySymbols[weekday % 7] }
    static func narrowWeekday(_ weekday: Int) -> String { Calendar.current.veryShortStandaloneWeekdaySymbols[weekday % 7] }

    /// The title over the days shown: "December 2026", or "Nov – Dec 2026" where two months show.
    static func months(from: Day, to: Day) -> String {
        if (from.year, from.month) == (to.year, to.month) { return month(from) }
        let first = from.year == to.year ? shortMonthAlone(from) : shortMonth(from)
        return String(localized: "\(first) – \(shortMonth(to))", comment: "The months a view of several weeks starts and ends in: Nov – Dec 2026.")
    }

    private static func capitalized(_ text: String) -> String { text.prefix(1).localizedUppercase + text.dropFirst() }

    // MARK: Times

    static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    /// A time of day, in minutes after midnight.
    static func time(minutes: Int) -> String {
        Date(timeIntervalSince1970: Double(minutes) * 60).formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: .gmt))
    }

    /// An hour beside the grid: "9 AM".
    static func hour(_ hour: Int) -> String {
        Date(timeIntervalSince1970: Double(hour) * 3_600).formatted(Date.FormatStyle(timeZone: .gmt).hour())
    }

    /// "9:00 – 10:00 AM".
    static func times(_ start: Date, _ end: Date) -> String {
        end > start ? (start..<end).formatted(.interval.hour().minute()) : time(start)
    }

    /// An event's day and times in full: "Thursday, November 5, 9:00 – 10:00 AM", its days for
    /// whole days. `short` is for one line of a row.
    static func when(_ start: Date, _ end: Date, isAllDay: Bool, short: Bool = false) -> String {
        let days: Date.IntervalFormatStyle = short
            ? .interval.weekday(.abbreviated).month(.abbreviated).day()
            : .interval.weekday(.wide).month(.wide).day()
        // One of whole days ends at the midnight after its last.
        let end = isAllDay ? max(start, end.addingTimeInterval(-1)) : end
        let style = isAllDay ? days : days.hour().minute()
        return capitalized((start..<max(end, start.addingTimeInterval(1))).formatted(style))
    }

    // MARK: Rules

    private static let workdays: Set = [1, 2, 3, 4, 5]

    /// How often an event repeats, and until when: "Every 2 weeks on Monday and Wednesday, 10
    /// times".
    static func rule(_ rule: EventRule, from start: Day) -> String {
        guard !rule.custom, let often = often(rule, from: start) else { return String(localized: "Repeats") }
        if let count = rule.count.map(Int.init) {
            return count == 1 ? String(localized: "\(often), once") : String(localized: "\(often), \(count) times")
        }
        if let until = rule.until.flatMap({ Day($0) }) { return String(localized: "\(often), until \(monthDayYear(until))") }
        return often
    }

    private static func often(_ rule: EventRule, from start: Day) -> String? {
        let every = max(Int(rule.interval), 1)
        switch rule.frequency {
        case .daily:
            return every == 1 ? String(localized: "Every day") : String(localized: "Every \(every) days")
        case .weekly:
            let on = rule.weekdays.isEmpty ? [start.weekday] : Set(rule.weekdays.map { Int($0.weekday) })
            if every == 1, on == workdays { return String(localized: "Every weekday") }
            let days = weekdays.filter(on.contains).map(weekday).formatted(.list(type: .and))
            return every == 1 ? String(localized: "Every week on \(days)") : String(localized: "Every \(every) weeks on \(days)")
        case .monthly:
            guard let on = rule.weekdays.first else {
                let day = start.ofMonth
                return every == 1 ? String(localized: "Every month on day \(day)") : String(localized: "Every \(every) months on day \(day)")
            }
            guard let which = which(on) else { return nil }
            return every == 1 ? String(localized: "Every month on the \(which)") : String(localized: "Every \(every) months on the \(which)")
        case .yearly:
            let day = monthDay(start)
            return every == 1 ? String(localized: "Every year on \(day)") : String(localized: "Every \(every) years on \(day)")
        }
    }

    /// "first Thursday"; nil for one it has no words for.
    static func which(_ on: RuleWeekday) -> String? {
        let day = weekday(Int(on.weekday))
        return switch on.which {
        case 1: String(localized: "first \(day)", comment: "The first Thursday of a month.")
        case 2: String(localized: "second \(day)")
        case 3: String(localized: "third \(day)")
        case 4: String(localized: "fourth \(day)")
        case -1: String(localized: "last \(day)", comment: "The last Thursday of a month.")
        default: nil
        }
    }

    // MARK: Reminders

    /// The reminders an event with times is offered, in minutes before its start (the Mac's).
    static let alarms: [Int64] = [0, 5, 10, 15, 30, 60, 120, 1_440, 2_880, 10_080, 20_160]
    /// And one of whole days: at nine that day, the day before, two days before, a week before.
    static let wholeDayAlarms: [Int64] = [-540, 900, 2_340, 9_540]

    /// When a reminder comes: "15 minutes before", "The day before at 9:00 AM".
    static func alarm(_ minutes: Int64, wholeDays: Bool) -> String {
        let minutes = Int(minutes)
        let day = CalendarLayout.dayMinutes
        if wholeDays {
            // Minutes before the midnight it starts at: how many days before that is, and when
            // that day.
            let days = Int((Double(minutes) / Double(day)).rounded(.up))
            let time = time(minutes: days * day - minutes)
            if days <= 0 { return String(localized: "That day at \(time)") }
            return days == 1 ? String(localized: "The day before at \(time)") : String(localized: "\(days) days before at \(time)")
        }
        if minutes <= 0 { return String(localized: "When it starts") }
        if minutes.isMultiple(of: 7 * day) {
            let weeks = minutes / (7 * day)
            return weeks == 1 ? String(localized: "1 week before") : String(localized: "\(weeks) weeks before")
        }
        if minutes.isMultiple(of: day) {
            let days = minutes / day
            return days == 1 ? String(localized: "1 day before") : String(localized: "\(days) days before")
        }
        if minutes.isMultiple(of: 60) {
            let hours = minutes / 60
            return hours == 1 ? String(localized: "1 hour before") : String(localized: "\(hours) hours before")
        }
        return minutes == 1 ? String(localized: "1 minute before") : String(localized: "\(minutes) minutes before")
    }

    // MARK: Time zones

    /// The city a time zone is named after: "New York".
    static func city(ofZone id: String) -> String {
        (id.split(separator: "/").last.map(String.init) ?? id).replacing("_", with: " ")
    }

    /// Its name in the device's language: "Eastern Time".
    static func name(ofZone id: String) -> String {
        TimeZone(identifier: id)?.localizedName(for: .generic, locale: .current) ?? id
    }

    /// The time zones whose city or name has every word of `query`, each named after a city:
    /// "Etc/GMT+3" and the old names such as "US/Eastern" are left out.
    static func zones(matching query: String) -> [String] {
        let words = query.lowercased().split(separator: " ")
        guard !words.isEmpty else { return [] }
        return TimeZone.knownTimeZoneIdentifiers.filter { id in
            guard let area = id.split(separator: "/").first.map(String.init), continents.contains(area) else { return false }
            let text = "\(id) \(city(ofZone: id)) \(name(ofZone: id))".lowercased()
            return words.allSatisfy { text.contains($0) }
        }
    }

    private static let continents: Set<String> = ["Africa", "America", "Antarctica", "Asia", "Atlantic", "Australia", "Europe", "Indian", "Pacific"]

    // MARK: Answers

    static func answer(_ answer: EventAnswer) -> String {
        switch answer {
        case .none: String(localized: "No answer")
        case .yes: String(localized: "Coming")
        case .maybe: String(localized: "Maybe")
        case .no: String(localized: "Not coming")
        }
    }
}

nonisolated extension EventRow {
    /// An untitled event is still something to tap.
    var shownTitle: String { title.isEmpty ? String(localized: "(No title)") : title }

    /// When it is on `day`, beside its title: its times, "All day", or on one of several days
    /// from or until when.
    func time(on day: Day) -> String {
        let days = days()
        if isAllDay || day > days.lowerBound && day < days.upperBound { return String(localized: "All day") }
        if days.lowerBound == days.upperBound { return CalendarWords.times(start, end) }
        return day == days.lowerBound
            ? String(localized: "from \(CalendarWords.time(start))", comment: "Of an event over several days, on its first: from 9:00 AM.")
            : String(localized: "until \(CalendarWords.time(end))", comment: "Of an event over several days, on its last: until 5:00 PM.")
    }

    /// What VoiceOver reads for an event on a grid.
    func spoken(on day: Day) -> String {
        [shownTitle, time(on: day), place, cancelled ? String(localized: "Cancelled") : ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

nonisolated extension EventPerson {
    var shownName: String { name.flatMap { $0.isEmpty ? nil : $0 } ?? email }
}

nonisolated extension EventCalendar {
    var shownName: String { name.isEmpty ? String(localized: "Calendar") : name }
}

nonisolated extension CalendarSource {
    /// What a group of calendars is called: where they come from.
    var shownName: String {
        let user = switch origin {
        case .device: String(localized: "On this device")
        case .link: String(localized: "By link")
        case .microsoft(let user, _), .google(let user): user
        case .account(_, let user, _): user
        }
        return user.isEmpty ? name : user
    }
}

nonisolated extension CalendarProvider {
    /// The company's name, which no language changes.
    var name: String { self == .microsoft ? "Microsoft" : "Google" }
    var oauth: OAuthProvider { self == .microsoft ? .microsoft : .google }
}
