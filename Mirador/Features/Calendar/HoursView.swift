import MiradorCore
import SwiftUI
import UIKit

/// How far the hours are scrolled, the same on every page of days: they stay where they are
/// from day to day.
@Observable
final class HoursPlace {
    var y: CGFloat

    /// Opens an hour before now, or at seven on another day, with that hour's name in full.
    init(day: Day, now: DayTime = DayTime(.now)) {
        let hour = day == now.day ? max(0, now.minutes / 60 - 1) : 7
        y = max(0, (CGFloat(hour) - 0.2) * HoursView.hourHeight)
    }
}

/// The hours of one, three or seven days, with what is planned in them. Held where nothing is,
/// a new event.
struct HoursView: View {
    let days: [Day]
    let calendar: CalendarState
    let place: HoursPlace
    /// The page in front: the others follow where it is scrolled to.
    let isFront: Bool
    let open: (EventRow) -> Void
    let show: (Day) -> Void
    let write: (_ start: DayTime, _ allDay: Bool) -> Void

    @State private var position: ScrollPosition
    @Environment(\.calendarFoot) private var foot

    static let hourHeight: CGFloat = 56
    /// The column with the hours' names.
    static let namesWidth: CGFloat = 54
    private static let trailing: CGFloat = 8

    init(
        days: [Day], calendar: CalendarState, place: HoursPlace, isFront: Bool,
        open: @escaping (EventRow) -> Void, show: @escaping (Day) -> Void, write: @escaping (DayTime, Bool) -> Void
    ) {
        self.days = days
        self.calendar = calendar
        self.place = place
        self.isFront = isFront
        self.open = open
        self.show = show
        self.write = write
        _position = State(initialValue: ScrollPosition(y: place.y))
    }

    var body: some View {
        VStack(spacing: 0) {
            heads
            WholeDays(days: days, calendar: calendar, open: open) { write(DayTime($0, minutes: 9 * 60), true) }
                .padding(.trailing, Self.trailing)
            Divider().overlay(Color.borderSubtle)
            ScrollView {
                HStack(alignment: .top, spacing: 0) {
                    HourNames()
                    ForEach(days) { day in
                        DayColumn(day: day, calendar: calendar, isAlone: days.count == 1, isNarrow: days.count > 3, open: open) { write($0, false) }
                    }
                }
                .padding(.trailing, Self.trailing)
            }
            .contentMargins(.bottom, foot, for: .scrollContent)
            .scrollPosition($position)
            .onScrollPhaseChange { _, phase, context in
                if phase == .idle, isFront { place.y = context.geometry.contentOffset.y }
            }
            .onChange(of: place.y) { _, y in
                if !isFront { position.scrollTo(y: y) }
            }
        }
    }

    // MARK: The days' names

    private var heads: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: Self.namesWidth, height: 1)
            ForEach(days) { day in
                if days.count == 1 {
                    head(day).accessibilityElement(children: .ignore).accessibilityLabel(Text(verbatim: CalendarWords.day(day)))
                } else {
                    Button { show(day) } label: { head(day).contentShape(.rect) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(verbatim: CalendarWords.day(day)))
                }
            }
        }
        .padding(.trailing, Self.trailing)
        .padding(.bottom, 4)
    }

    private func head(_ day: Day) -> some View {
        let isToday = day == calendar.today
        return VStack(spacing: 0) {
            Text(verbatim: days.count == 1 ? CalendarWords.weekday(day.weekday) : CalendarWords.shortWeekday(day.weekday))
                .textCase(.uppercase)
                .miradorText(.overline)
                .foregroundStyle(isToday ? Color.accent : Color.textTertiary)
                .lineLimit(1)
            DayNumber(day: day, isToday: isToday)
        }
        .frame(maxWidth: .infinity)
    }
}

/// The events of whole days, over the hours.
private struct WholeDays: View {
    let days: [Day]
    let calendar: CalendarState
    let open: (EventRow) -> Void
    let write: (Day) -> Void

    @ScaledMetric(relativeTo: .caption) private var line: CGFloat = 24
    private static let gap: CGFloat = 2
    /// The most lines before they scroll.
    private static let mostLines = 4

    var body: some View {
        let places = CalendarLayout.longPlaces(days) { calendar.on($0) }
        let lines = (places.map(\.line).max() ?? -1) + 1
        if lines > 0 {
            HStack(alignment: .top, spacing: 0) {
                Text("all day", comment: "Narrow: beside the calendar's events that last all day.")
                    .miradorText(.tab)
                    .foregroundStyle(Color.textTertiary)
                    .multilineTextAlignment(.trailing)
                    .padding(.top, 6)
                    .padding(.trailing, 8)
                    .frame(width: HoursView.namesWidth, alignment: .trailing)
                GeometryReader { proxy in
                    let width = proxy.size.width / CGFloat(days.count)
                    ScrollView {
                        ZStack(alignment: .topLeading) {
                            Color.clear
                                .contentShape(.rect)
                                .gesture(HoldGesture { at in
                                    let index = min(days.count - 1, max(0, Int(at.x / width)))
                                    write(days[index])
                                })
                            ForEach(places) { place in
                                EventBar(event: place.event, day: days[place.from], isFilled: true) { open(place.event) }
                                    .placed(column: place.from, days: place.days, y: (line + Self.gap) * CGFloat(place.line), width: width, height: line)
                            }
                        }
                        .frame(height: (line + Self.gap) * CGFloat(lines), alignment: .top)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
                .frame(height: (line + Self.gap) * CGFloat(min(lines, Self.mostLines)))
            }
            .padding(.bottom, 4)
        }
    }
}

/// "9 AM", beside the line it starts at.
private struct HourNames: View {
    var body: some View {
        ZStack(alignment: .topTrailing) {
            ForEach(1..<24, id: \.self) { hour in
                Text(verbatim: CalendarWords.hour(hour))
                    .miradorText(.tab)
                    .foregroundStyle(Color.textTertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(height: 12)
                    .padding(.top, HoursView.hourHeight * CGFloat(hour) - 6)
            }
        }
        .padding(.trailing, 8)
        .frame(width: HoursView.namesWidth, height: HoursView.hourHeight * 24, alignment: .topTrailing)
        .accessibilityHidden(true)
    }
}

/// One day's hours: its events where and as long as they are, side by side where they
/// overlap, and a line at now.
private struct DayColumn: View {
    let day: Day
    let calendar: CalendarState
    let isAlone: Bool
    /// Seven days side by side: an event keeps less room around its words.
    let isNarrow: Bool
    let open: (EventRow) -> Void
    let write: (DayTime) -> Void

    private struct Timed: Identifiable {
        let event: EventRow
        let minutes: ClosedRange<Int>
        var place = CalendarLayout.Beside()

        var id: String { event.listID }
        /// As long as its title needs, and not past midnight.
        var length: Int { min(max(minutes.upperBound, minutes.lowerBound + CalendarLayout.shortestMinutes), CalendarLayout.dayMinutes) - minutes.lowerBound }
    }

    private var timed: [Timed] {
        var timed = calendar.on(day).filter { !$0.isLong }
            .compactMap { event in event.minutes(on: day).map { Timed(event: event, minutes: $0) } }
            .sorted { one, other in
                (one.minutes.lowerBound, -one.minutes.upperBound) < (other.minutes.lowerBound, -other.minutes.upperBound)
            }
        for (index, place) in CalendarLayout.beside(timed.map(\.minutes)).enumerated() { timed[index].place = place }
        return timed
    }

    var body: some View {
        let hour = HoursView.hourHeight
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                lines
                // Held on an hour: a new event there, on the half hour.
                Color.clear
                    .contentShape(.rect)
                    .gesture(HoldGesture { at in
                        let halves = min(46, max(0, Int(at.y / hour * 2)))
                        write(DayTime(day, minutes: halves * 30))
                    })
                ForEach(timed) { item in
                    let column = (proxy.size.width - 2) / CGFloat(item.place.of)
                    EventBlock(
                        event: item.event, day: day, isShort: item.length < 45, isNarrow: isNarrow || item.place.of > 2
                    ) { open(item.event) }
                        .frame(width: max(0, column * CGFloat(item.place.wide) - 2), height: hour * CGFloat(item.length) / 60 - 1)
                        .padding(.leading, column * CGFloat(item.place.column) + 2)
                        .padding(.top, hour * CGFloat(item.minutes.lowerBound) / 60)
                }
                if day == calendar.today { NowLine() }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: hour * 24)
    }

    private var lines: some View {
        ZStack(alignment: .topLeading) {
            ForEach(1..<24, id: \.self) { hour in
                Rectangle()
                    .fill(Color.borderSubtle)
                    .frame(height: 1)
                    .padding(.top, HoursView.hourHeight * CGFloat(hour))
            }
            if !isAlone {
                Rectangle().fill(Color.borderSubtle).frame(width: 1).frame(maxHeight: .infinity)
            }
        }
        .accessibilityHidden(true)
    }
}

/// An event among the hours: its title, and when and where it is as far as it has room.
private struct EventBlock: View {
    let event: EventRow
    let day: Day
    let isShort: Bool
    let isNarrow: Bool
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 0) {
                Rectangle().fill(event.tint).frame(width: 3)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: event.shownTitle)
                        .miradorText(.caption)
                        .eventInk(event)
                        .lineLimit(isShort ? 1 : 2)
                    if !isShort {
                        details
                            .miradorText(.tab)
                            .foregroundStyle(Color.textSecondary)
                    }
                }
                .multilineTextAlignment(.leading)
                .padding(.horizontal, isNarrow ? 3 : 6)
                .padding(.vertical, isShort ? 2 : 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .eventGround(event, radius: 8)
            .clipShape(.rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: event.spoken(on: day)))
    }

    /// When and where it is. In a narrow column its times are whole or it says only when it
    /// starts, as its height shows how long it is.
    @ViewBuilder
    private var details: some View {
        let time = event.time(on: day)
        if isNarrow {
            VStack(alignment: .leading, spacing: 0) {
                ViewThatFits(in: .horizontal) {
                    Text(verbatim: time)
                    if event.days().count == 1 { Text(verbatim: CalendarWords.time(event.start)) }
                }
                if !event.place.isEmpty { Text(verbatim: event.place) }
            }
            .lineLimit(1)
        } else {
            Text(verbatim: [time, event.place].filter { !$0.isEmpty }.joined(separator: " · ")).lineLimit(2)
        }
    }
}

/// A line across today at the time it is, moved on each minute.
private struct NowLine: View {
    var body: some View {
        TimelineView(.everyMinute) { context in
            let y = HoursView.hourHeight * CGFloat(DayTime(context.date).minutes) / 60
            Rectangle()
                .fill(Color.accentRose)
                .frame(height: 1.5)
                .overlay(alignment: .leading) {
                    Circle().fill(Color.accentRose).frame(width: 8, height: 8).padding(.leading, -3)
                }
                .padding(.top, max(0, y - 0.75))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Where a finger is held still, which SwiftUI's own long press does not say.
struct HoldGesture: UIGestureRecognizerRepresentable {
    let held: (CGPoint) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        UILongPressGestureRecognizer()
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        guard recognizer.state == .began else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        held(context.converter.localLocation)
    }
}
