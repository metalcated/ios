import MiradorCore
import SwiftUI

/// What is planned from the day in front on, day by day.
struct AgendaView: View {
    let calendar: CalendarState
    let open: (EventRow) -> Void
    let later: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.calendarFoot) private var foot

    var body: some View {
        let days = calendar.events.keys.filter { calendar.reach.contains($0) }.sorted()
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if days.isEmpty, calendar.loaded != nil {
                    Text("Nothing planned from \(CalendarWords.monthDay(calendar.day)) on")
                        .miradorText(.subhead)
                        .foregroundStyle(Color.textTertiary)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 16)
                }
                ForEach(days) { day in
                    DayHeader(day: day, today: calendar.today)
                    ForEach(calendar.on(day), id: \.listID) { event in
                        EventLine(event: event, day: day) { open(event) }
                    }
                }
                if calendar.loaded != nil {
                    Button(action: later) {
                        Text("Show later events")
                            .miradorText(.subheadMedium)
                            .foregroundStyle(Color.accent)
                            .frame(minHeight: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                }
            }
        }
        .contentMargins(.bottom, foot, for: .scrollContent)
        .refreshable { await app.syncCalendars() }
        // Another day in front starts at its top.
        .id(calendar.day)
    }
}

/// The events of one day, under the phone's month.
struct DayList: View {
    let calendar: CalendarState
    let open: (EventRow) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.calendarFoot) private var foot

    var body: some View {
        let events = calendar.on(calendar.day)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                DayHeader(day: calendar.day, today: calendar.today)
                if events.isEmpty, calendar.loaded != nil {
                    Text("Nothing planned")
                        .miradorText(.subhead)
                        .foregroundStyle(Color.textTertiary)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 6)
                }
                ForEach(events, id: \.listID) { event in
                    EventLine(event: event, day: calendar.day) { open(event) }
                }
            }
        }
        .contentMargins(.bottom, foot, for: .scrollContent)
        .refreshable { await app.syncCalendars() }
        .id(calendar.day)
    }
}

/// "TODAY · THURSDAY, NOVEMBER 5".
private struct DayHeader: View {
    let day: Day
    let today: Day

    var body: some View {
        Text(verbatim: [near, CalendarWords.day(day)].compactMap(\.self).joined(separator: " · "))
            .textCase(.uppercase)
            .miradorText(.overline)
            .foregroundStyle(day == today ? Color.accent : Color.textTertiary)
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 6)
            .accessibilityAddTraits(.isHeader)
    }

    private var near: String? {
        switch today.distance(to: day) {
        case 0: String(localized: "Today")
        case 1: String(localized: "Tomorrow")
        default: nil
        }
    }
}
