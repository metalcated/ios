import Foundation

/// A day of the calendar, in no time zone: what the calendar's grids are made of, and what
/// an event of whole days has. Counted from 1 January 1970, so days add and compare as
/// numbers, whatever clocks change in between.
nonisolated struct Day: Hashable, Comparable, Sendable, Identifiable {
    let number: Int

    var id: Int { number }

    init(number: Int) { self.number = number }

    init(year: Int, month: Int, day: Int) {
        // The civil calendar as a count of days, a year taken to start in March so a leap
        // day is its last one.
        let shifted = month <= 2 ? year - 1 : year
        let era = Self.floor(shifted, 400)
        let ofEra = shifted - era * 400
        let ofYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        number = era * 146_097 + ofEra * 365 + ofEra / 4 - ofEra / 100 + ofYear - 719_468
    }

    /// The day `date` is on in `zone`.
    init(_ date: Date, in zone: TimeZone = .current) {
        let seconds = date.timeIntervalSince1970 + Double(zone.secondsFromGMT(for: date))
        number = Int((seconds / 86_400).rounded(.down))
    }

    /// As the engine writes one: "2026-12-27".
    init?(_ text: some StringProtocol) {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
        guard parts.count == 3, let year = parts[0], let month = parts[1], let day = parts[2], (1...12).contains(month), (1...31).contains(day) else { return nil }
        let made = Day(year: year, month: month, day: day)
        // The 31st of a month that has none.
        guard made.parts == (year, month, day) else { return nil }
        self = made
    }

    static func < (one: Day, other: Day) -> Bool { one.number < other.number }

    /// Its year, month and day of the month.
    var parts: (year: Int, month: Int, day: Int) {
        let shifted = number + 719_468
        let era = Self.floor(shifted, 146_097)
        let ofEra = shifted - era * 146_097
        let year = (ofEra - ofEra / 1_460 + ofEra / 36_524 - ofEra / 146_096) / 365
        let ofYear = ofEra - (365 * year + year / 4 - year / 100)
        let shiftedMonth = (5 * ofYear + 2) / 153
        let month = shiftedMonth < 10 ? shiftedMonth + 3 : shiftedMonth - 9
        return (year + era * 400 + (month <= 2 ? 1 : 0), month, ofYear - (153 * shiftedMonth + 2) / 5 + 1)
    }

    var year: Int { parts.year }
    var month: Int { parts.month }
    /// Its number in its month.
    var ofMonth: Int { parts.day }
    /// 1 is Monday and 7 Sunday, as the engine counts them.
    var weekday: Int { Self.modulo(number + 3, 7) + 1 }
    /// "2026-12-27".
    var text: String {
        let (year, month, day) = parts
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    func adding(_ days: Int) -> Day { Day(number: number + days) }

    /// The same day of the month `months` later, or that month's last day when it is shorter.
    func adding(months: Int) -> Day {
        let (year, month, day) = parts
        let count = year * 12 + month - 1 + months
        let first = Day(year: Self.floor(count, 12), month: Self.modulo(count, 12) + 1, day: 1)
        return first.adding(min(day, first.daysInMonth) - 1)
    }

    var firstOfMonth: Day { adding(1 - ofMonth) }
    var daysInMonth: Int {
        let (year, month, _) = parts
        return Day(year: month == 12 ? year + 1 : year, month: month == 12 ? 1 : month + 1, day: 1).number - Day(year: year, month: month, day: 1).number
    }

    /// When it starts in `zone`: midnight, or the first moment there is where clocks jump
    /// over it.
    func start(in zone: TimeZone = .current) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let (year, month, day) = parts
        let noon = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? noonInUTC
        return calendar.startOfDay(for: noon)
    }

    /// Its noon in UTC: for a formatter whose zone is UTC too, which then names this very day.
    var noonInUTC: Date { Date(timeIntervalSince1970: Double(number) * 86_400 + 43_200) }

    private static func floor(_ value: Int, _ by: Int) -> Int { (value - modulo(value, by)) / by }
    private static func modulo(_ value: Int, _ by: Int) -> Int { ((value % by) + by) % by }
}

/// A range of days is a list of them, in order.
nonisolated extension Day: Strideable {
    func distance(to other: Day) -> Int { other.number - number }
    func advanced(by days: Int) -> Day { adding(days) }
}

/// A day and a time on it, in no time zone, as the engine's drafts have them:
/// "2026-12-27T14:00".
nonisolated struct DayTime: Hashable, Comparable, Sendable {
    var day: Day
    /// Minutes after midnight.
    var minutes: Int

    init(_ day: Day, minutes: Int) {
        self.day = day
        self.minutes = minutes
    }

    init(_ date: Date, in zone: TimeZone = .current) {
        day = Day(date, in: zone)
        let seconds = date.timeIntervalSince1970 + Double(zone.secondsFromGMT(for: date)) - Double(day.number) * 86_400
        minutes = Int(seconds) / 60
    }

    init?(_ text: String) {
        let halves = text.split(separator: "T")
        guard let first = halves.first, let day = Day(first) else { return nil }
        self.day = day
        guard halves.count > 1 else {
            minutes = 0
            return
        }
        let time = halves[1].split(separator: ":").prefix(2).map { Int($0) }
        guard time.count == 2, let hour = time[0], let minute = time[1], (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
        minutes = hour * 60 + minute
    }

    static func < (one: DayTime, other: DayTime) -> Bool {
        (one.day, one.minutes) < (other.day, other.minutes)
    }

    var text: String { day.text + String(format: "T%02d:%02d", minutes / 60, minutes % 60) }

    func adding(minutes more: Int) -> DayTime {
        let total = day.number * 1_440 + minutes + more
        let rest = ((total % 1_440) + 1_440) % 1_440
        return DayTime(Day(number: (total - rest) / 1_440), minutes: rest)
    }

    /// The moment it is in `zone`.
    func date(in zone: TimeZone = .current) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = day.parts
        return calendar.date(from: DateComponents(year: parts.year, month: parts.month, day: parts.day, hour: minutes / 60, minute: minutes % 60)) ?? day.start(in: zone)
    }

    /// As a date of UTC, and back: what the editor's pickers turn, so a time that some clocks
    /// skip can still be picked.
    var inUTC: Date { Date(timeIntervalSince1970: Double(day.number) * 86_400 + Double(minutes) * 60) }

    init(inUTC date: Date) { self.init(date, in: .gmt) }
}
