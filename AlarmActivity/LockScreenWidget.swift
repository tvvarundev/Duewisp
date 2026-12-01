import SwiftUI
import WidgetKit

/// Lock Screen widgets: a circular count and an inline line above the clock.
struct LockScreenWidget: Widget {
    static let kind = "DuewispLockScreen"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: LockScreenProvider()) { entry in
            LockScreenWidgetView(entry: entry)
                .containerBackground(for: .widget) {}
                .widgetURL(URL(string: "duewisp://folder?id=today"))
        }
        .configurationDisplayName("Duewisp Up Next")
        .description("See what's due today at a glance.")
        .supportedFamilies([.accessoryCircular, .accessoryInline])
    }
}

struct LockScreenEntry: TimelineEntry {
    let date: Date
    /// `nil` when the app hasn't written a snapshot yet.
    let items: [TodayWidgetSnapshot.Item]?

    var count: Int { items?.count ?? 0 }
    /// The first item still ahead with a time, otherwise the first item in the list.
    var next: TodayWidgetSnapshot.Item? {
        items?.first { $0.timedDueDate.map { $0 >= date } == true } ?? items?.first
    }
}

private extension TodayWidgetSnapshot.Item {
    /// The due date when it carries a time of day.
    var timedDueDate: Date? { isDateOnly == true ? nil : dueDate }

    /// Timed items sort by their time, date-only items sort at the end of their day.
    func sortKey(calendar: Calendar = .current) -> Date {
        guard let dueDate else { return .distantFuture }
        guard isDateOnly == true else { return dueDate }
        return calendar.dateInterval(of: .day, for: dueDate)?.end.addingTimeInterval(-1) ?? dueDate
    }
}

struct LockScreenProvider: TimelineProvider {
    func placeholder(in context: Context) -> LockScreenEntry {
        let now = Date.now
        return LockScreenEntry(date: now, items: [
            .init(title: String(localized: "Call the dentist"), dueDate: now.addingTimeInterval(3600), availableAt: nil, hasAlarm: true),
            .init(title: String(localized: "Review the budget"), dueDate: now, availableAt: nil, isDateOnly: true)
        ])
    }

    func getSnapshot(in context: Context, completion: @escaping (LockScreenEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : entry(at: .now, snapshot: TodayWidgetSnapshot.read()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LockScreenEntry>) -> Void) {
        let now = Date.now
        let snapshot = TodayWidgetSnapshot.read()
        let tomorrow = Calendar.current.dateInterval(of: .day, for: now)?.end ?? now.addingTimeInterval(86400)
        // Refresh when an item appears, unlocks, or its time passes (so "next" moves on).
        let changes = snapshot?.items.flatMap { item in
            [item.availableAt, item.completionUnlockAt, item.timedDueDate].compactMap { $0 }
        }.filter { now < $0 && $0 < tomorrow } ?? []
        let dates = [now] + Set(changes).sorted()
        completion(Timeline(entries: dates.map { entry(at: $0, snapshot: snapshot) }, policy: .after(tomorrow)))
    }

    private func entry(at date: Date, snapshot: TodayWidgetSnapshot?) -> LockScreenEntry {
        let items = snapshot?.dueItems(at: date).sorted { $0.sortKey() < $1.sortKey() }
        return LockScreenEntry(date: date, items: items)
    }
}

struct LockScreenWidgetView: View {
    let entry: LockScreenEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryInline: InlineView(entry: entry)
        default: CircularView(entry: entry)
        }
    }
}

// MARK: - Circular

private struct CircularView: View {
    let entry: LockScreenEntry

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()

            if entry.items == nil {
                Image(systemName: "checklist")
                    .font(.title2.weight(.medium))
            } else if entry.count == 0 {
                Image(systemName: "checkmark")
                    .font(.title.weight(.semibold))
                    .widgetAccentable()
            } else {
                VStack(spacing: 0) {
                    Image(systemName: "checklist")
                        .font(.system(size: 13, weight: .semibold))
                        .widgetAccentable()
                    Text(entry.count, format: .number)
                        .font(.system(size: 24, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                        .contentTransition(.numericText())
                }
                .padding(.horizontal, 6)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
    }

    private var accessibilityLabel: Text {
        guard entry.items != nil else { return Text("Duewisp") }
        guard entry.count > 0 else { return Text("All clear today") }
        return entry.count == 1 ? Text("1 reminder due") : Text("\(entry.count) reminders due")
    }
}

// MARK: - Inline

private struct InlineView: View {
    let entry: LockScreenEntry

    var body: some View {
        if let next = entry.next {
            Label {
                if let time = next.timedDueDate, time >= entry.date {
                    Text("\(Text(time, format: .dateTime.hour().minute())) \(next.title)")
                } else {
                    Text(next.title)
                }
            } icon: {
                Image(systemName: next.hasAlarm == true ? "alarm" : "checklist")
            }
            .privacySensitive()
        } else {
            Label {
                if entry.items == nil { Text("Duewisp") } else { Text("All clear today") }
            } icon: {
                Image(systemName: "checkmark.circle")
            }
        }
    }
}

// MARK: - Date

/// An inline widget above the clock that shows the date as "01/12/2026" (iOS already shows the weekday beside it).
struct LockScreenDateWidget: Widget {
    static let kind = "DuewispLockScreenDate"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: DateProvider()) { entry in
            DateWidgetView(date: entry.date)
                .containerBackground(for: .widget) {}
        }
        .configurationDisplayName("Duewisp Date")
        .description("Shows the full date.")
        .supportedFamilies([.accessoryInline, .accessoryRectangular])
    }
}

struct DateEntry: TimelineEntry {
    let date: Date
    /// Start-of-day dates with open reminders, for the calendar's dots.
    /// Start-of-day dates with open reminders; these are drawn bold and bright.
    var reminderDays: Set<Date> = []
}

struct DateProvider: TimelineProvider {
    func placeholder(in context: Context) -> DateEntry { DateEntry(date: .now) }

    func getSnapshot(in context: Context, completion: @escaping (DateEntry) -> Void) {
        completion(DateEntry(date: .now, reminderDays: TodayWidgetSnapshot.read()?.reminderDays() ?? []))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DateEntry>) -> Void) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        // One entry for now, then one at each of the next seven midnights.
        let midnights = (1...7).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        let days = TodayWidgetSnapshot.read()?.reminderDays(calendar: calendar) ?? []
        let entries = ([Date.now] + midnights).map { DateEntry(date: $0, reminderDays: days) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

private struct DateWidgetView: View {
    let date: Date
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if family == .accessoryRectangular {
            DateTilesView(date: date)
        } else {
            DateInlineView(date: date)
        }
    }
}

/// Three rows of tiles: the full weekday one letter per tile, then day, month and year
/// (like the date badge on the Home Screen widget), then the full month name one letter per tile.
private struct DateTilesView: View {
    let date: Date
    /// Every tile in all three rows shares this height and corner radius.
    private let tileHeight: CGFloat = 16
    private let tileRadius: CGFloat = 4
    /// Every number and letter shares this size.
    private let tileFont = Font.system(size: 11, weight: .bold, design: .rounded).monospacedDigit()

    private func letters(_ style: Date.FormatStyle) -> [String] {
        date.formatted(style).uppercased().filter { $0.isLetter }.map(String.init)
    }

    var body: some View {
        VStack(spacing: 3) {
            letterRow(letters(.dateTime.weekday(.wide)))
            HStack(spacing: 2) {
                tile(Text(date, format: .dateTime.day(.twoDigits)))
                tile(Text(date, format: .dateTime.month(.twoDigits)))
                tile(Text(date, format: .dateTime.year()))
            }
            letterRow(letters(.dateTime.month(.wide)))
        }
        .font(tileFont)
        .lineLimit(1)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(date.formatted(date: .complete, time: .omitted)))
    }

    /// Letter tiles that share the full widget width, so every row lines up edge to edge.
    private func letterRow(_ letters: [String]) -> some View {
        HStack(spacing: 2) {
            ForEach(Array(letters.enumerated()), id: \.offset) { _, letter in
                Text(verbatim: letter)
                    .minimumScaleFactor(0.7)
                    .widgetAccentable()
                    .frame(maxWidth: .infinity)
                    .frame(height: tileHeight)
                    .background {
                        AccessoryWidgetBackground()
                            .clipShape(RoundedRectangle(cornerRadius: tileRadius, style: .continuous))
                    }
            }
        }
    }

    private func tile(_ text: some View) -> some View {
        text
            .widgetAccentable()
            .frame(maxWidth: .infinity)
            .frame(height: tileHeight)
            .background {
                AccessoryWidgetBackground()
                    .clipShape(RoundedRectangle(cornerRadius: tileRadius, style: .continuous))
            }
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
            CalendarWeeksView(date: entry.date, reminderDays: entry.reminderDays)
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
    private let calendar = Calendar.autoupdatingCurrent
    /// Letters and numbers share one size and weight: in SF Rounded, capitals and
    /// lining figures have the same cap height, so they read as optically equal.
    private let cellSize: CGFloat = 9.5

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

    private func dayCell(_ day: Date) -> some View {
        let isToday = calendar.isDate(day, inSameDayAs: date)
        // Days with open reminders are bold and bright; the rest are dimmed.
        let isHighlighted = isToday || reminderDays.contains(calendar.startOfDay(for: day))
        return Text(day, format: .dateTime.day())
            .font(.system(size: cellSize, weight: isHighlighted ? .bold : .medium, design: .rounded).monospacedDigit())
            .foregroundStyle(isHighlighted ? .primary : .secondary)
            .minimumScaleFactor(0.7)
            .frame(width: 17, height: 15)
            .background {
                if isToday {
                    AccessoryWidgetBackground()
                        .clipShape(Circle())
                        .frame(width: 15, height: 15)
                }
            }
            .widgetAccentable(isToday)
    }
}

private let previewEntry = LockScreenEntry(date: .now, items: [
    .init(title: "Call the dentist", id: "1", dueDate: .now.addingTimeInterval(3600), availableAt: nil, hasAlarm: true),
    .init(title: "Review the budget", id: "2", dueDate: .now, availableAt: nil, isDateOnly: true),
    .init(title: "Water the plants", id: "3", dueDate: .now.addingTimeInterval(-86400), availableAt: nil, isDateOnly: true)
])

#Preview("Circular", as: .accessoryCircular) { LockScreenWidget() } timeline: { previewEntry }
#Preview("Inline", as: .accessoryInline) { LockScreenWidget() } timeline: { previewEntry }
#Preview("Date", as: .accessoryInline) { LockScreenDateWidget() } timeline: { DateEntry(date: .now) }
#Preview("Date Tiles", as: .accessoryRectangular) { LockScreenDateWidget() } timeline: { DateEntry(date: .now) }
#Preview("Calendar", as: .accessoryRectangular) { LockScreenCalendarWidget() } timeline: {
    DateEntry(date: .now, reminderDays: Set([0, 2, 5, 9].compactMap {
        Calendar.current.date(byAdding: .day, value: $0, to: Calendar.current.startOfDay(for: .now))
    }))
}
