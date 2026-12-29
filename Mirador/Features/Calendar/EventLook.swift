import MiradorCore
import SwiftUI

extension EventRow {
    /// Its calendar's colour.
    var tint: Color { Color(hex: color) }

    /// Not happening for the person: called off, or declined.
    var isDim: Bool { cancelled || answer == EventAnswer.no }
}

extension View {
    /// An event's ground: its calendar's colour, light enough for the text over it, and only
    /// outlined while it waits for an answer.
    func eventGround(_ event: EventRow, radius: CGFloat) -> some View {
        modifier(EventGround(event: event, radius: radius))
    }

    /// Struck out when it is not happening for the person.
    func eventInk(_ event: EventRow) -> some View {
        strikethrough(event.isDim)
            .foregroundStyle(event.isDim ? Color.textTertiary : Color.textPrimary)
    }
}

private struct EventGround: ViewModifier {
    let event: EventRow
    let radius: CGFloat
    @Environment(\.colorScheme) private var scheme

    private var waits: Bool { event.answer == EventAnswer.none }

    private var strength: Double {
        if event.isDim || event.free || waits { return 0.08 }
        return scheme == .dark ? 0.34 : 0.2
    }

    func body(content: Content) -> some View {
        content
            .background(event.tint.opacity(strength), in: .rect(cornerRadius: radius))
            // Opaque: the grid's lines do not run through it.
            .background(Color.bgList, in: .rect(cornerRadius: radius))
            .overlay {
                if waits { RoundedRectangle(cornerRadius: radius).strokeBorder(event.tint) }
            }
    }
}

/// An event on one line of a grid: its title in its calendar's colour, or after a dot of it,
/// and when it starts where there is room.
struct EventBar: View {
    let event: EventRow
    let day: Day
    /// On its calendar's colour: one of whole days.
    var isFilled = false
    var time: String?
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            if isFilled {
                line.eventGround(event, radius: 6)
            } else {
                line
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: event.spoken(on: day)))
    }

    private var line: some View {
        HStack(spacing: 5) {
            if !isFilled {
                Circle().fill(event.tint).frame(width: 6, height: 6)
            }
            Text(verbatim: event.shownTitle)
                .miradorText(.caption)
                .eventInk(event)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let time {
                Text(verbatim: time)
                    .miradorText(.caption)
                    .foregroundStyle(Color.textTertiary)
                    .fixedSize()
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 5)
        .frame(maxHeight: .infinity)
        .contentShape(.rect)
    }
}

/// An event in a list: its calendar's colour, its title, and when and where it is.
struct EventLine: View {
    let event: EventRow
    /// The day it is listed under; nil in Search, where it says its own.
    let day: Day?
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(event.tint.opacity(event.isDim ? 0.4 : 1))
                    .frame(width: 4)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: event.shownTitle)
                        .miradorText(.bodyMedium)
                        .eventInk(event)
                        .lineLimit(2)
                    Text(verbatim: [when, event.place].filter { !$0.isEmpty }.joined(separator: " · "))
                        .miradorText(.subhead)
                        .foregroundStyle(Color.textSecondary)
                        .lineLimit(1)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                if event.occurrence != nil {
                    Icon(.reload, size: 14).foregroundStyle(Color.textFaint)
                }
                if event.waits {
                    Icon(.upload, size: 14).foregroundStyle(Color.textTertiary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 6)
            .frame(minHeight: 48)
            .padding(.horizontal, 20)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityValue(Text(verbatim: event.waits ? String(localized: "Saved here, and waiting to sync") : ""))
    }

    private var when: String {
        guard let day else { return CalendarWords.when(event.start, event.end, isAllDay: event.isAllDay, short: true) }
        return event.time(on: day)
    }
}

/// A day's number: today's on the accent, the one picked on its tint.
struct DayNumber: View {
    let day: Day
    var isToday = false
    var isPicked = false
    /// Of another month than the one shown.
    var isFaint = false
    @ScaledMetric(relativeTo: .subheadline) private var size: CGFloat = DayNumber.size

    static let size: CGFloat = 32

    var body: some View {
        Text(verbatim: day.ofMonth.formatted())
            .miradorText(.subheadMedium)
            .foregroundStyle(ink)
            .lineLimit(1)
            .frame(width: size, height: size)
            .background(ground, in: .circle)
    }

    private var ink: Color {
        if isToday { return .onAccent }
        if isPicked { return .accent }
        return isFaint ? .textFaint : .textPrimary
    }

    private var ground: Color {
        if isToday { return .accent }
        return isPicked ? .surfaceSelected : .clear
    }
}
