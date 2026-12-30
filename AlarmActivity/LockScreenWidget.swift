import CoreText
import SwiftUI
import UIKit
import WidgetKit

// MARK: - Date

/// An inline widget above the clock that shows the date as "01/12/2026" (iOS already shows the weekday beside it).
struct LockScreenDateWidget: Widget {
    static let kind = "DuewispLockScreenDate"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: DateProvider()) { entry in
            DateInlineView(date: entry.date)
                .containerBackground(for: .widget) {}
        }
        .configurationDisplayName("Duewisp Date")
        .description("Shows the full date.")
        .supportedFamilies([.accessoryInline])
    }
}

struct DateEntry: TimelineEntry {
    let date: Date
    /// Start-of-day dates with open reminders, for the calendar's dots.
    /// Start-of-day dates with open reminders; these are drawn bold and bright.
    var reminderDays: Set<Date> = []
    /// Share of today's items finished (0...1), or nil when nothing was due today.
    var todayProgress: Double? = nil
}

struct DateProvider: TimelineProvider {
    func placeholder(in context: Context) -> DateEntry { Self.sample }

    /// What the widget gallery shows: a few busy days and today partly done, like a real week.
    static var sample: DateEntry {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        return DateEntry(
            date: .now,
            reminderDays: Set([-5, -2, 0, 2, 5, 9].compactMap { calendar.date(byAdding: .day, value: $0, to: today) }),
            todayProgress: 0.6
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (DateEntry) -> Void) {
        if context.isPreview {
            completion(Self.sample)
            return
        }
        let snapshot = TodayWidgetSnapshot.read()
        completion(DateEntry(date: .now, reminderDays: snapshot?.reminderDays() ?? [], todayProgress: snapshot?.progress(on: .now)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DateEntry>) -> Void) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        // One entry for now, then one at each of the next seven midnights.
        let midnights = (1...7).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        let snapshot = TodayWidgetSnapshot.read()
        let days = snapshot?.reminderDays(calendar: calendar) ?? []
        let entries = ([Date.now] + midnights).map {
            DateEntry(date: $0, reminderDays: days, todayProgress: snapshot?.progress(on: $0, calendar: calendar))
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

private struct DateInlineView: View {
    let date: Date

    var body: some View {
        let day = date.formatted(.dateTime.day(.twoDigits))
        let month = date.formatted(.dateTime.month(.twoDigits))
        let year = date.formatted(.dateTime.year())
        Label {
            Text(verbatim: "\(day)/\(month)/\(year)")
                .accessibilityLabel(Text(date.formatted(date: .complete, time: .omitted)))
        } icon: {
            Image(systemName: "calendar")
        }
    }
}

// MARK: - Calendar

/// A three-week calendar (last week, this week, next week) with today circled.
struct LockScreenCalendarWidget: Widget {
    static let kind = "DuewispLockScreenCalendar"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: DateProvider()) { entry in
            CalendarWeeksView(date: entry.date, reminderDays: entry.reminderDays, todayProgress: entry.todayProgress)
                .containerBackground(for: .widget) {}
                .widgetURL(URL(string: "duewisp://folder?id=today"))
        }
        .configurationDisplayName("Duewisp Calendar")
        .description("Last week, this week and next week at a glance.")
        .supportedFamilies([.accessoryRectangular])
    }
}

private struct CalendarWeeksView: View {
    let date: Date
    var reminderDays: Set<Date> = []
    var todayProgress: Double? = nil
    private let calendar = Calendar.autoupdatingCurrent
    /// Letters and numbers share one size and weight: in SF Rounded, capitals and
    /// lining figures have the same cap height, so they read as optically equal.
    private let cellSize: CGFloat = 9.5
    private let todayDiameter: CGFloat = 15.5

    /// Weekday letters in the phone's order, starting on its first weekday.
    private var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    /// Three rows of seven days: last week, this week, next week.
    private var weeks: [[Date]] {
        let start = calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
        return (-1...1).map { week in
            (0..<7).compactMap { day in calendar.date(byAdding: .day, value: week * 7 + day, to: start) }
        }
    }

    var body: some View {
        VStack(spacing: 1) {
            spreadRow(weekdaySymbols.map { symbol in
                AnyView(Text(verbatim: symbol)
                    .font(.system(size: cellSize, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .frame(width: 17, height: 15))
            })
            ForEach(weeks, id: \.first) { week in
                spreadRow(week.map { AnyView(dayCell($0)) })
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(date.formatted(date: .complete, time: .omitted)))
    }

    /// Seven fixed-width cells with equal gaps, the first and last flush with the widget's edges.
    private func spreadRow(_ cells: [AnyView]) -> some View {
        HStack(spacing: 0) {
            ForEach(cells.indices, id: \.self) { index in
                if index > 0 { Spacer(minLength: 0) }
                cells[index]
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// The stem width of the bold rounded digits at `size`, measured from the font itself:
    /// the capital "I" is a plain vertical stem, so its glyph width is the stroke thickness.
    private static func boldStemWidth(size: CGFloat) -> CGFloat {
        let bold = UIFont.systemFont(ofSize: size, weight: .bold)
        let font = bold.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? bold
        var character: UniChar = 0x49 // "I"
        var glyph = CGGlyph()
        guard CTFontGetGlyphsForCharacters(font as CTFont, &character, &glyph, 1) else { return size * 0.15 }
        var bounds = CGRect.zero
        CTFontGetBoundingRectsForGlyphs(font as CTFont, .horizontal, &glyph, &bounds, 1)
        return bounds.width > 0 ? bounds.width : size * 0.15
    }

    /// Today keeps its filled circle; while items are left, a thin ring around it
    /// fills clockwise as today's reminders and events are completed.
    private var todayMarker: some View {
        let ringWidth = Self.boldStemWidth(size: cellSize)
        return ZStack {
            AccessoryWidgetBackground()
                .clipShape(Circle())
                .frame(width: todayDiameter, height: todayDiameter)
            if let progress = todayProgress, progress < 1 {
                Circle()
                    .stroke(lineWidth: ringWidth)
                    .opacity(0.25)
                Circle()
                    .trim(from: 0, to: max(progress, 0.02))
                    .stroke(style: StrokeStyle(lineWidth: ringWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .widgetAccentable()
            }
        }
        .frame(width: 18.5, height: 18.5)
    }

    private func dayCell(_ day: Date) -> some View {
        let isToday = calendar.isDate(day, inSameDayAs: date)
        // Days with open reminders are bold and bright; the rest are dimmed.
        let isHighlighted = isToday || reminderDays.contains(calendar.startOfDay(for: day))
        return Group {
            if isToday {
                todayMarker.overlay {
                    CenteredDayNumber(day: day, size: cellSize, weight: .bold)
                }
            } else {
                Text(day, format: .dateTime.day())
                    .font(.system(size: cellSize, weight: isHighlighted ? .bold : .medium, design: .rounded).monospacedDigit())
                    .minimumScaleFactor(0.7)
            }
        }
        .foregroundStyle(isHighlighted ? .primary : .secondary)
        .frame(width: 17, height: 15)
        .widgetAccentable(isToday)
    }
}

#Preview("Date", as: .accessoryInline) { LockScreenDateWidget() } timeline: { DateEntry(date: .now) }
#Preview("Calendar", as: .accessoryRectangular) { LockScreenCalendarWidget() } timeline: { DateProvider.sample }

// Align the visible digit outlines to the marker, excluding font leading and side bearings.
struct CenteredDayNumber: View {
    let day: Date
    let size: CGFloat
    let weight: UIFont.Weight

    var body: some View {
        let digits = day.formatted(.dateTime.day())
        let base = UIFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
        let font = base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? base
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: digits, attributes: [.font: font]))
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        Text(verbatim: digits)
            .font(Font(font))
            .fixedSize()
            .alignmentGuide(HorizontalAlignment.center) { _ in bounds.midX }
            .alignmentGuide(VerticalAlignment.center) { $0[.firstTextBaseline] - bounds.midY }
    }
}
