import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Widget

/// A Home Screen calendar: this month with busy days marked, plus today's reminders and events
/// beside it (medium). Tapping it opens Today in the app.
struct HomeCalendarWidget: Widget {
    static let kind = "DuewispCalendar"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: HomeCalendarProvider()) { entry in
            HomeCalendarView(entry: entry)
                .containerBackground(.background, for: .widget)
                .widgetURL(URL(string: "duewisp://folder?id=today"))
        }
        .configurationDisplayName("Duewisp Calendar")
        .description("This month at a glance, with what's due today.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct HomeCalendarEntry: TimelineEntry {
    let date: Date
    /// Start-of-day dates with open reminders, repeats or enabled calendar events; drawn in the accent colour.
    var reminderDays: Set<Date> = []
    /// Share of today's items finished (0...1), or nil when nothing was due today.
    var todayProgress: Double? = nil
    /// Today's open reminders and calendar events, or nil before the app has written a snapshot.
    var items: [TodayWidgetSnapshot.Item]? = []
}

struct HomeCalendarProvider: TimelineProvider {
    func placeholder(in context: Context) -> HomeCalendarEntry { Self.sample }

    func getSnapshot(in context: Context, completion: @escaping (HomeCalendarEntry) -> Void) {
        completion(context.isPreview ? Self.sample : entry(at: .now, snapshot: TodayWidgetSnapshot.read()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<HomeCalendarEntry>) -> Void) {
        let calendar = Calendar.current
        let now = Date.now
        let today = calendar.startOfDay(for: now)
        let snapshot = TodayWidgetSnapshot.read()
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? now.addingTimeInterval(86400)
        // Redraw when a held reminder becomes available later today, then at each of the next seven midnights.
        let changes = (snapshot?.items.compactMap(\.availableAt) ?? []).filter { now < $0 && $0 < tomorrow }
        let midnights = (1...7).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        let dates = [now] + Set(changes).sorted() + midnights
        completion(Timeline(entries: dates.map { entry(at: $0, snapshot: snapshot) }, policy: .atEnd))
    }

    private func entry(at date: Date, snapshot: TodayWidgetSnapshot?) -> HomeCalendarEntry {
        HomeCalendarEntry(
            date: date,
            reminderDays: snapshot?.reminderDays() ?? [],
            todayProgress: snapshot?.progress(on: date),
            items: snapshot?.dueItems(at: date)
        )
    }

    static var sample: HomeCalendarEntry {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        func day(_ offset: Int, hour: Double = 0) -> Date {
            (calendar.date(byAdding: .day, value: offset, to: today) ?? today).addingTimeInterval(hour * 3600)
        }
        return HomeCalendarEntry(
            date: .now,
            reminderDays: Set([-3, 0, 2, 5, 9, 16].map { day($0) }),
            todayProgress: 0.4,
            items: [
                .init(title: String(localized: "Team stand-up"), id: "sample-event", dueDate: day(0, hour: 9.5),
                      availableAt: nil, isDateOnly: false, calendarDay: day(0)),
                .init(title: String(localized: "Pay the rent"), id: "sample-overdue", dueDate: day(-2),
                      availableAt: nil, isDateOnly: true),
                .init(title: String(localized: "Call the dentist"), id: "sample-alarm", dueDate: day(0, hour: 15),
                      availableAt: nil, isDateOnly: false, hasAlarm: true),
                .init(title: String(localized: "Review the budget"), id: "sample-today", dueDate: day(0),
                      availableAt: nil, isDateOnly: true)
            ]
        )
    }
}

private let accent = Color("ReminderAccent")

// MARK: - Layouts

private struct HomeCalendarView: View {
    @Environment(\.widgetFamily) private var family
    let entry: HomeCalendarEntry

    var body: some View {
        switch family {
        case .systemMedium:
            HStack(spacing: 16) {
                TodayItemList(entry: entry, limit: 3)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                MonthGrid(entry: entry)
                    .frame(maxWidth: .infinity)
            }
        default:
            MonthGrid(entry: entry)
        }
    }
}

// MARK: - Month grid

/// This month's days in a seven-column grid, starting on the phone's first weekday.
/// Busy days in the accent colour; today filled with a progress ring, as on the Lock Screen calendar.
private struct MonthGrid: View {
    let entry: HomeCalendarEntry
    private let calendar = Calendar.autoupdatingCurrent

    private var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    /// Rows of seven slots; nil before the 1st and after the month's last day.
    private var weeks: [[Date?]] {
        guard let start = calendar.dateInterval(of: .month, for: entry.date)?.start,
              let days = calendar.range(of: .day, in: .month, for: entry.date) else { return [] }
        let lead = (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
        let slots: [Date?] = Array(repeating: nil, count: lead)
            + days.map { calendar.date(byAdding: .day, value: $0 - 1, to: start) }
        let padded = slots + Array(repeating: nil, count: (7 - slots.count % 7) % 7)
        return stride(from: 0, to: padded.count, by: 7).map { Array(padded[$0..<$0 + 7]) }
    }

    var body: some View {
        let monthWeeks = weeks
        VStack(alignment: .leading, spacing: 4) {
            header
            GeometryReader { space in
                let cellWidth = space.size.width / 7
                let cellHeight = space.size.height / CGFloat(monthWeeks.count + 1)
                let fontSize = min(cellHeight * 0.6, cellWidth * 0.5, 17)
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        ForEach(weekdaySymbols.indices, id: \.self) { index in
                            Text(verbatim: weekdaySymbols[index])
                                .font(.system(size: fontSize * 0.85, weight: .medium, design: .rounded))
                                .foregroundStyle(.secondary)
                                .frame(width: cellWidth, height: cellHeight)
                        }
                    }
                    ForEach(monthWeeks.indices, id: \.self) { row in
                        HStack(spacing: 0) {
                            ForEach(0..<7, id: \.self) { column in
                                Group {
                                    if let day = monthWeeks[row][column] {
                                        DayCell(
                                            day: day, entry: entry, fontSize: min(fontSize, cellWidth * 0.46),
                                            markerSize: min(cellWidth * 1.09, cellHeight * 1.28)
                                        )
                                    } else {
                                        Color.clear
                                    }
                                }
                                .frame(width: cellWidth, height: cellHeight)
                            }
                        }
                    }
                }
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(monthWeeks))
    }

    private var header: some View {
        Text(entry.date, format: .dateTime.month(.wide))
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(accent)
            .widgetAccentable()
    }

    private func accessibilityLabel(_ weeks: [[Date?]]) -> Text {
        let busy = weeks.joined().compactMap { $0 }.filter { entry.reminderDays.contains(calendar.startOfDay(for: $0)) }.count
        let today = entry.date.formatted(date: .complete, time: .omitted)
        return busy == 0 ? Text("Today is \(today)") : Text("Today is \(today). Something due on \(busy) days this month.")
    }
}

private struct DayCell: View {
    let day: Date
    let entry: HomeCalendarEntry
    let fontSize: CGFloat
    let markerSize: CGFloat
    private let calendar = Calendar.autoupdatingCurrent

    var body: some View {
        let isToday = calendar.isDate(day, inSameDayAs: entry.date)
        let isBusy = entry.reminderDays.contains(calendar.startOfDay(for: day))
        // Days with something due are drawn in the accent colour rather than bold,
        // so the grid keeps the same light weight as the list beside it.
        Group {
            if isToday {
                todayMarker.overlay {
                    CenteredDayNumber(day: day, size: fontSize, weight: .semibold)
                }
            } else {
                Text(day, format: .dateTime.day())
                    .font(.system(size: fontSize, weight: .medium, design: .rounded).monospacedDigit())
                    .minimumScaleFactor(0.7)
            }
        }
        .foregroundStyle(isToday ? Color(uiColor: .systemBackground) : isBusy ? accent : Color.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetAccentable(isBusy && !isToday)
    }

    /// A filled accent circle; while items are left today, a thin ring around it
    /// fills clockwise as they are completed (as on the Lock Screen calendar).
    private var ringWidth: CGFloat { fontSize * 0.15 }
    private var showsRing: Bool { entry.todayProgress.map { $0 < 1 } ?? false }
    private var fillDiameter: CGFloat { max(1, markerSize - (showsRing ? 2 * (ringWidth + fontSize * 0.07) : 0)) }

    private var todayMarker: some View {
        return ZStack {
            Circle()
                .fill(accent)
                .frame(width: fillDiameter, height: fillDiameter)
            if showsRing, let progress = entry.todayProgress {
                Circle()
                    .strokeBorder(accent.opacity(0.25), lineWidth: ringWidth)
                Circle()
                    .inset(by: ringWidth / 2)
                    .trim(from: 0, to: max(progress, 0.02))
                    .stroke(accent, style: StrokeStyle(lineWidth: ringWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
        .frame(width: markerSize, height: markerSize)
        .widgetAccentable()
    }
}

// MARK: - Today's items

/// The Today widget's header and checklist rows, as many of today's items as fit.
private struct TodayItemList: View {
    let entry: HomeCalendarEntry
    let limit: Int
    /// The Today widget's row spacing, so both widgets' lists feel the same.
    @ScaledMetric(relativeTo: .footnote) private var rowSpacing: CGFloat = 10
    /// Each row is at least as tall as the Today widget's checklist circle.
    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = 22
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    /// The Today widget's header: calendar symbol, "Today" and the count, in the accent colour.
    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "calendar")
                .frame(width: rowHeight)
                .accessibilityHidden(true)
            Text("Today")
                .lineLimit(1)
            Spacer(minLength: 0)
            if let count = entry.items?.count, count > 0 {
                Text(count, format: .number)
                    .monospacedDigit()
                    .accessibilityLabel(Text("\(count) remaining"))
                    .privacySensitive()
            }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(accent)
        .widgetAccentable()
    }

    @ViewBuilder
    private var content: some View {
        if let items = entry.items {
            if items.isEmpty {
                Text("All clear")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // The Today widget's spacing rule: rows spread evenly over the height
                // as if `limit` rows were shown, never closer than its 10pt row spacing.
                GeometryReader { space in
                    let maxRows = max(1, Int(space.size.height / rowHeight))
                    let counts = (1...min(maxRows, limit, items.count)).reversed()
                    let fittedSpacing = (space.size.height / CGFloat(limit) - rowHeight).rounded(.down)
                    let spacing = dynamicTypeSize.isAccessibilitySize ? rowSpacing : max(rowSpacing, fittedSpacing)
                    ViewThatFits(in: .vertical) {
                        ForEach(counts, id: \.self) { count in
                            rows(items, count: count, spacing: spacing)
                        }
                        Text("\(items.count) reminders")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(.top, 6)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.bottom, 4)
            }
        } else {
            Text("Open Duewisp to load reminders")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .padding(.top, 6)
        }
    }

    private func rows(_ items: [TodayWidgetSnapshot.Item], count: Int, spacing: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: spacing) {
            // Keyed by item like the Today widget, so a completed row fades out
            // and the rows below slide up instead of the whole list redrawing.
            let displayed = items.prefix(count).enumerated().map { index, item in
                (key: item.calendarDay != nil ? "calendar-\(item.id ?? "")" : item.id ?? "preview-\(index)", item: item)
            }
            ForEach(displayed, id: \.key) { row in
                ItemRow(item: row.item, now: entry.date)
                    .transition(.opacity)
            }
        }
        .padding(.top, spacing)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct ItemRow: View {
    let item: TodayWidgetSnapshot.Item
    let now: Date
    /// Same size as the Today widget's checklist circles.
    @ScaledMetric(relativeTo: .body) private var circleSize: CGFloat = 22

    var body: some View {
        let isEvent = item.calendarDay != nil
        HStack(spacing: 8) {
            completeButton(isEvent: isEvent)
            Text(item.title)
                .font(.footnote)
                .lineLimit(1)
        }
        .frame(minHeight: circleSize)
        .fixedSize(horizontal: false, vertical: true)
        .privacySensitive()
        .accessibilityElement(children: .contain)
    }

    /// The same tap-to-complete circle as the Today widget; a lock while completion is held back.
    @ViewBuilder
    private func completeButton(isEvent: Bool) -> some View {
        if let unlock = item.completionUnlockAt, unlock > now {
            Image(systemName: "lock.circle")
                .font(.system(size: circleSize, weight: .light))
                .foregroundStyle(.secondary)
                .frame(width: circleSize, height: circleSize)
                .accessibilityLabel(Text("Completion available at \(unlock.formatted())"))
        } else if let id = item.id {
            Toggle(isOn: false, intent: CompleteWidgetReminder(identifier: id, isCalendarEvent: isEvent, sourceKind: HomeCalendarWidget.kind)) {
                Text("Complete \(item.title)")
            }
            .toggleStyle(ReminderChecklistToggleStyle(title: item.title, circleSize: circleSize))
            .id(id)
        }
    }
}

// MARK: - Previews

#Preview("Small", as: .systemSmall) { HomeCalendarWidget() } timeline: { HomeCalendarProvider.sample }
#Preview("Medium", as: .systemMedium) { HomeCalendarWidget() } timeline: { HomeCalendarProvider.sample }
#Preview("Medium, all clear", as: .systemMedium) { HomeCalendarWidget() } timeline: {
    HomeCalendarEntry(date: .now, reminderDays: [], todayProgress: 1, items: [])
}
