import MiradorCore
import SwiftUI

/// The names of the week's days, over a month's columns.
private struct Weekdays: View {
    let isNarrow: Bool

    static let height: CGFloat = 20

    var body: some View {
        HStack(spacing: 0) {
            ForEach(CalendarWords.weekdays, id: \.self) { day in
                Text(verbatim: isNarrow ? CalendarWords.narrowWeekday(day) : CalendarWords.shortWeekday(day))
                    .textCase(.uppercase)
                    .miradorText(.overline)
                    .foregroundStyle(Color.textTertiary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: Self.height, alignment: .top)
        .accessibilityHidden(true)
    }
}

private extension Day {
    /// The six weeks drawn for its month.
    var weeksOfMonth: [[Day]] {
        let days = CalendarLayout.monthGrid(self, first: CalendarLayout.firstWeekday())
        return stride(from: 0, to: days.count, by: 7).map { Array(days[$0..<$0 + 7]) }
    }

    func isSameMonth(as other: Day) -> Bool { (year, month) == (other.year, other.month) }

    /// What VoiceOver reads for a day of a grid: "Thursday, November 5, 2 events".
    func spoken(events: Int) -> Text {
        let day = CalendarWords.day(self)
        return events == 1 ? Text("\(day), 1 event") : Text("\(day), \(events) events")
    }
}

/// The phone's month: a dot in the colour of each calendar with something on a day. A tap
/// picks the day, whose events the list under it shows.
struct MonthOfDots: View {
    let month: Day
    let calendar: CalendarState
    let pick: (Day) -> Void

    private static let dots: CGFloat = 12

    /// Its height, with day numbers of `number` points: the same for every month.
    static func height(number: CGFloat) -> CGFloat { Weekdays.height + 6 * (number + dots) }

    var body: some View {
        VStack(spacing: 0) {
            Weekdays(isNarrow: true)
            ForEach(month.weeksOfMonth, id: \.first) { week in
                HStack(spacing: 0) {
                    ForEach(week) { day in cell(day) }
                }
            }
        }
        .padding(.horizontal, 12)
    }

    private func cell(_ day: Day) -> some View {
        let events = calendar.on(day)
        let isPicked = day == calendar.day
        return Button { pick(day) } label: {
            VStack(spacing: 0) {
                DayNumber(day: day, isToday: day == calendar.today, isPicked: isPicked, isFaint: !day.isSameMonth(as: month))
                HStack(spacing: 3) {
                    ForEach(colors(events), id: \.self) { color in
                        Circle().fill(Color(hex: color)).frame(width: 5, height: 5)
                    }
                }
                .frame(height: Self.dots)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(day.spoken(events: events.count))
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }

    private func colors(_ events: [EventRow]) -> [UInt32] {
        var seen: [UInt32] = []
        for event in events where !event.cancelled && !seen.contains(event.color) { seen.append(event.color) }
        return Array(seen.prefix(3))
    }
}

/// The wide month: each day's events in it, as many as fit, and how many more. A tap on a day
/// shows its hours; held, a new event.
struct WideMonth: View {
    let month: Day
    let calendar: CalendarState
    let open: (EventRow) -> Void
    let show: (Day) -> Void
    let write: (Day) -> Void

    @ScaledMetric(relativeTo: .caption) private var line: CGFloat = 22
    @ScaledMetric(relativeTo: .subheadline) private var number: CGFloat = DayNumber.size
    @Environment(\.calendarFoot) private var foot

    private static let gap: CGFloat = 2

    var body: some View {
        let weeks = month.weeksOfMonth
        VStack(spacing: 0) {
            Weekdays(isNarrow: false)
            GeometryReader { proxy in
                let head = number + 4
                // Room for its number and two lines: in a low window the month scrolls.
                let height = max((proxy.size.height - foot) / CGFloat(weeks.count), head + (line + Self.gap) * 2)
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(weeks, id: \.first) { week in
                            self.week(week, head: head, width: proxy.size.width / 7)
                                .frame(width: proxy.size.width, height: height, alignment: .topLeading)
                                .clipped()
                                .overlay(alignment: .top) { Divider().overlay(Color.borderSubtle) }
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .contentMargins(.bottom, foot, for: .scrollContent)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
    }

    private func week(_ week: [Day], head: CGFloat, width: CGFloat) -> some View {
        GeometryReader { proxy in
            let step = line + Self.gap
            let lines = max(1, Int((proxy.size.height - head) / step))
            let plan = CalendarLayout.weekPlan(week, lines: lines) { calendar.on($0) }
            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) {
                    ForEach(week) { day in cell(day) }
                }
                ForEach(plan.short) { place in
                    // One that goes on past midnight starts on its first day only.
                    let starts = place.event.days().lowerBound == week[place.column]
                    EventBar(
                        event: place.event, day: week[place.column],
                        time: width >= Self.timedWidth && starts ? CalendarWords.time(place.event.start) : nil
                    ) { open(place.event) }
                        .placed(column: place.column, days: 1, y: head + step * CGFloat(place.line), width: width, height: line)
                }
                ForEach(plan.long) { place in
                    EventBar(event: place.event, day: week[place.from], isFilled: true) { open(place.event) }
                        .placed(column: place.from, days: place.days, y: head + step * CGFloat(place.line), width: width, height: line)
                }
                ForEach(plan.more) { more in
                    Button { show(week[more.column]) } label: {
                        Text("\(more.count) more", comment: "In a day of the calendar's month: events that do not fit.")
                            .miradorText(.caption)
                            .foregroundStyle(Color.textTertiary)
                            .lineLimit(1)
                            .padding(.horizontal, 6)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .placed(column: more.column, days: 1, y: head + step * CGFloat(more.line), width: width, height: line)
                }
            }
        }
    }

    /// The narrowest day with room for an event's time after its title.
    private static let timedWidth: CGFloat = 124

    private func cell(_ day: Day) -> some View {
        DayNumber(day: day, isToday: day == calendar.today, isFaint: !day.isSameMonth(as: month))
            .padding(2)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .contentShape(.rect)
            .onTapGesture { show(day) }
            .onLongPressGesture { write(day) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(day.spoken(events: calendar.on(day).count))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { show(day) }
            .accessibilityAction(named: Text("New event")) { write(day) }
    }
}

extension View {
    /// On a grid of days `width` wide: from `column` over `days`, `y` from its top.
    func placed(column: Int, days: Int, y: CGFloat, width: CGFloat, height: CGFloat) -> some View {
        frame(width: max(0, width * CGFloat(days) - 4), height: height)
            // Padding, not an offset: it turns around with the reading direction.
            .padding(.leading, width * CGFloat(column) + 2)
            .padding(.top, y)
    }
}
