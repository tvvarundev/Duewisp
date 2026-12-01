import AppIntents
import SwiftUI
import WidgetKit

@main
struct DuewispWidgets: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        HomeCalendarWidget()
        LockScreenDateWidget()
        LockScreenCalendarWidget()
        if #available(iOS 26, *) {
            AlarmActivity()
        }
    }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: TodayWidgetSnapshot.kind, intent: ReminderWidgetSettings.self, provider: TodayProvider()) { entry in
            TodayWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
                .widgetURL(entry.folderURL)
        }
        .configurationDisplayName("Duewisp Today")
        .description("See reminders due today or overdue.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct ReminderWidgetSettings: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Reminder Folder"

    @Parameter(title: "Folder")
    var folder: WidgetReminderFolder?

    @Parameter(title: "Show Date", default: true)
    var showDate: Bool
}

struct WidgetReminderFolder: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Folder"
    static let defaultQuery = WidgetReminderFolderQuery()
    static var today: Self { Self(id: "today", name: String(localized: "Today")) }

    let id: String
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct WidgetReminderFolderQuery: EntityQuery {
    func defaultResult() async -> WidgetReminderFolder? { .today }

    func suggestedEntities() async throws -> [WidgetReminderFolder] {
        [WidgetReminderFolder.today,
         WidgetReminderFolder(id: "inbox", name: String(localized: "Inbox"))]
            + (TodayWidgetSnapshot.read()?.folders ?? []).map { WidgetReminderFolder(id: $0.id, name: $0.name) }
    }

    func entities(for identifiers: [String]) async throws -> [WidgetReminderFolder] {
        try await suggestedEntities().filter { identifiers.contains($0.id) }
    }
}

private struct TodayEntry: TimelineEntry {
    let date: Date
    var title = String(localized: "Today")
    var symbol = "calendar"
    var folderID = "today"
    var showDate = true
    let items: [TodayWidgetSnapshot.Item]?

    var folderURL: URL? {
        var components = URLComponents()
        components.scheme = "duewisp"
        components.host = "folder"
        components.queryItems = [URLQueryItem(name: "id", value: folderID)]
        return components.url
    }
}

private struct TodayProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> TodayEntry { Self.sample }

    /// What the widget gallery and Xcode previews show: a realistic day, with ids so each row
    /// gets its checklist circle like the real widget.
    static var sample: TodayEntry {
        let today = Calendar.current.startOfDay(for: .now)
        return TodayEntry(date: .now, items: [
            .init(title: String(localized: "Team stand-up"), id: "sample-event", dueDate: today.addingTimeInterval(9.5 * 3600),
                  availableAt: nil, isDateOnly: false, calendarDay: today),
            .init(title: String(localized: "Call the dentist"), id: "sample-alarm", dueDate: today.addingTimeInterval(15 * 3600),
                  availableAt: nil, isDateOnly: false, hasAlarm: true),
            .init(title: String(localized: "Review the budget"), id: "sample-today", dueDate: today,
                  availableAt: nil, isDateOnly: true),
            .init(title: String(localized: "Pay the rent"), id: "sample-overdue",
                  dueDate: Calendar.current.date(byAdding: .day, value: -2, to: today), availableAt: nil, isDateOnly: true),
            .init(title: String(localized: "Water the plants"), id: "sample-soon",
                  dueDate: Calendar.current.date(byAdding: .day, value: 2, to: today), availableAt: nil, isDateOnly: true)
        ])
    }

    func snapshot(for configuration: ReminderWidgetSettings, in context: Context) async -> TodayEntry {
        context.isPreview ? placeholder(in: context) : entry(at: .now, snapshot: TodayWidgetSnapshot.read(), configuration: configuration)
    }

    func timeline(for configuration: ReminderWidgetSettings, in context: Context) async -> Timeline<TodayEntry> {
        let now = Date.now
        let snapshot = TodayWidgetSnapshot.read()
        let calendar = Calendar.current
        let tomorrow = calendar.dateInterval(of: .day, for: now)?.end ?? now.addingTimeInterval(86400)
        let changes = snapshot?.items.flatMap { item in
            [item.availableAt, item.completionUnlockAt, item.hasAlarm == true ? item.dueDate : nil].compactMap { $0 }
        }.filter { now < $0 && $0 < tomorrow } ?? []
        let dates = [now] + Set(changes).sorted()
        return Timeline(entries: dates.map { entry(at: $0, snapshot: snapshot, configuration: configuration) }, policy: .after(tomorrow))
    }

    private func entry(at date: Date, snapshot: TodayWidgetSnapshot?, configuration: ReminderWidgetSettings) -> TodayEntry {
        guard let folder = configuration.folder, folder.id != "today" else {
            return TodayEntry(date: date, showDate: configuration.showDate, items: snapshot?.dueItems(at: date))
        }
        let items = snapshot?.items.filter {
            ($0.availableAt ?? .distantPast) <= date &&
                (folder.id == "inbox" ? $0.folderID == nil : $0.folderID == folder.id)
        }
        let name = snapshot?.folders?.first { $0.id == folder.id }?.name ?? folder.name
        return TodayEntry(
            date: date, title: name, symbol: folder.id == "inbox" ? "tray" : "folder",
            folderID: folder.id, showDate: configuration.showDate, items: items
        )
    }
}

private struct TodayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let entry: TodayEntry
    @ScaledMetric(relativeTo: .body) private var iconWidth: CGFloat = 22
    @ScaledMetric(relativeTo: .subheadline) private var headerTitleSize: CGFloat = 15
    private let iconSpacing: CGFloat = 8
    private var headerSpacing: CGFloat { family == .systemSmall ? 4 : 6 }
    @ScaledMetric(relativeTo: .footnote) private var rowSpacing: CGFloat = 10

    private var checklistRowLimit: Int {
        switch family {
        case .systemSmall, .systemMedium: dynamicTypeSize.isAccessibilitySize ? 1 : 3
        case .systemLarge: dynamicTypeSize.isAccessibilitySize ? 3 : 8
        default: .max
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header

            if let items = entry.items, !items.isEmpty {
                GeometryReader { space in
                    let maxRows = max(1, Int(space.size.height / iconWidth))
                    let counts = (1...min(maxRows, checklistRowLimit)).reversed()
                    let fittedSpacing = (space.size.height / CGFloat(checklistRowLimit) - iconWidth).rounded(.down)
                    let spacing = dynamicTypeSize.isAccessibilitySize ? rowSpacing : max(rowSpacing, fittedSpacing)
                    ViewThatFits(in: .vertical) {
                        ForEach(counts, id: \.self) { count in
                            reminderList(items, limit: count, spacing: spacing)
                        }
                        Text("\(items.count) reminders")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(.top, headerSpacing)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.bottom, 4)
            } else if entry.items == nil {
                Text("Open Duewisp to load reminders")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.top, headerSpacing)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay {
            if entry.items?.isEmpty == true {
                Text("All clear")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private var header: some View {
        let showsDate = entry.showDate && (family == .systemMedium || family == .systemLarge)

        return HStack(spacing: iconSpacing) {
            HStack(spacing: iconSpacing) {
                Image(systemName: entry.symbol)
                    .frame(width: iconWidth)
                    .accessibilityHidden(true)
                Text(entry.title)
                    .lineLimit(1)
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

            if showsDate {
                dateBadge
            }

            headerCount
                .frame(minWidth: showsDate ? 0 : nil, maxWidth: showsDate ? .infinity : nil, alignment: .trailing)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Color("ReminderAccent"))
        .widgetAccentable()
    }

    private var dateBadge: some View {
        let titleFont = UIFont.systemFont(ofSize: headerTitleSize, weight: .semibold)
        let digitFont = UIFont.systemFont(ofSize: headerTitleSize, weight: .bold)
        let dateSize = headerTitleSize * titleFont.xHeight / digitFont.capHeight * 0.95

        let tileSpacing: CGFloat = 2
        let tileHeight = ceil(titleFont.lineHeight) - 2 * tileSpacing

        return HStack(spacing: tileSpacing) {
            dateTile(Text(entry.date, format: .dateTime.day(.twoDigits)), height: tileHeight)
            dateTile(Text(entry.date, format: .dateTime.month(.twoDigits)), height: tileHeight)
            dateTile(Text(entry.date, format: .dateTime.year()), height: tileHeight)
        }
        .font(.system(size: dateSize, weight: .bold).monospacedDigit())
        .foregroundStyle(Color(uiColor: .systemBackground))
        .padding(tileSpacing)
        .background(Color("ReminderAccent"), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(entry.date.formatted(date: .complete, time: .omitted)))
    }

    private func dateTile(_ text: Text, height: CGFloat) -> some View {
        text
            .padding(.horizontal, 3.5)
            .frame(height: height)
            .background {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color(uiColor: .systemBackground).opacity(0.20))
            }
    }

    @ViewBuilder
    private var headerCount: some View {
        if let count = entry.items?.count, count > 0 {
            Text(count, format: .number)
                .monospacedDigit()
                .accessibilityLabel(Text("\(count) remaining"))
                .privacySensitive()
        } else {
            Color.clear.frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
    }

    private func reminderList(_ items: [TodayWidgetSnapshot.Item], limit: Int, spacing: CGFloat) -> some View {
        let displayed = items.prefix(limit).enumerated().map { index, item in
            (key: item.calendarDay != nil ? "calendar-\(item.id ?? "")" : item.id ?? "preview-\(index)", item: item)
        }
        return VStack(alignment: .leading, spacing: spacing) {
            ForEach(displayed, id: \.key) { row in
                let item = row.item
                HStack(spacing: iconSpacing) {
                    if let unlock = item.completionUnlockAt, unlock > entry.date {
                        Image(systemName: "lock.circle")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: iconWidth, height: iconWidth)
                            .accessibilityLabel(Text("Completion available at \(unlock.formatted())"))
                    } else if let id = item.id {
                        Toggle(isOn: false, intent: CompleteWidgetReminder(identifier: id, isCalendarEvent: item.calendarDay != nil, sourceKind: TodayWidgetSnapshot.kind)) {
                            Text("Complete \(item.title)")
                        }
                        .toggleStyle(ReminderChecklistToggleStyle(title: item.title, circleSize: iconWidth))
                        .id(id)
                    }
                    HStack(spacing: 8) {
                        // The title takes all the width the row has; a Spacer here would cost
                        // the HStack's 8pt spacing and truncate titles early in the small widget.
                        Text(item.title)
                            .font(.footnote)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        // The small widget keeps rows to the circle and title: no trailing labels or icons.
                        if family != .systemSmall {
                            if item.calendarDay == nil, let dueDate = item.dueDate {
                                let calendar = Calendar.current
                                let daysRemaining = calendar.dateComponents(
                                    [.day],
                                    from: calendar.startOfDay(for: entry.date),
                                    to: calendar.startOfDay(for: dueDate)
                                ).day ?? 0
                                if daysRemaining > 0 {
                                    Text("\(daysRemaining)d left")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .accessibilityLabel(daysRemaining == 1 ? Text("1 day left") : Text("\(daysRemaining) days left"))
                                } else if daysRemaining < 0 {
                                    Text("\(-daysRemaining)d ago")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.red)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .accessibilityLabel(Text(RelativeDateTimeFormatter().localizedString(
                                            from: DateComponents(day: daysRemaining)
                                        )))
                                }
                            }
                            if item.calendarDay != nil {
                                Image(systemName: "calendar")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .accessibilityLabel("From Calendar")
                            } else if item.hasAlarm == true, let dueDate = item.dueDate, dueDate > entry.date {
                                Image(systemName: "alarm")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .accessibilityLabel("Alarm")
                            }
                        }
                    }
                }
                .frame(minHeight: iconWidth)
                .fixedSize(horizontal: false, vertical: true)
                .privacySensitive()
                .transition(.opacity)
            }
        }
        .padding(.top, spacing)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Shared with the Home Screen calendar's medium widget.
struct ReminderChecklistToggleStyle: ToggleStyle {
    let title: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let circleSize: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            Image(systemName: configuration.isOn ? "checkmark.circle.fill" : "circle")
                .font(.system(size: circleSize, weight: .light))
                .foregroundStyle(configuration.isOn ? Color("ReminderAccent") : Color(uiColor: .systemGray3))
                .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                .frame(width: circleSize, height: circleSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(reduceMotion ? nil : .default, value: configuration.isOn)
        .accessibilityLabel(Text("Complete \(title)"))
    }
}

#Preview("Today, small", as: .systemSmall) { TodayWidget() } timeline: { TodayProvider.sample }
#Preview("Today, medium", as: .systemMedium) { TodayWidget() } timeline: { TodayProvider.sample }
#Preview("Today, large", as: .systemLarge) { TodayWidget() } timeline: { TodayProvider.sample }
#Preview("Today, all clear", as: .systemMedium) { TodayWidget() } timeline: { TodayEntry(date: .now, items: []) }
