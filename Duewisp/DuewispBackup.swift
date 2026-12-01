import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// A full copy of the app's data in one JSON file: reminders (including completed, deleted and
/// calendar completions), folders, alarm groups and the settings that live in UserDefaults.
/// Dates are stored as seconds since 2001-01-01 so they round-trip exactly.
struct DuewispBackup: Codable {
    static let currentFormatVersion = 1

    var formatVersion = Self.currentFormatVersion
    var exportedAt = Date.now
    var appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    var folders: [Folder]
    var reminders: [ReminderRecord]
    var alarmGroups: [AlarmGroupRecord]
    var settings: AppSettings

    struct Folder: Codable {
        var id: String
        var name: String
        var sortOrder: Int?
        var showsRemindersInline: Bool?
    }

    struct ReminderRecord: Codable {
        var title: String
        var folderID: String?
        var dueDate: Date?
        var isDateOnly: Bool?
        var deletedAt: Date?
        var isCompleted: Bool
        var completedAt: Date?
        var calendarOccurrenceID: String?
        var createdAt: Date
        var repeatMode: String?
        var repeatUnit: String?
        var repeatInterval: Int?
        var repeatAnchor: Date?
        var repeatStartDate: Date?
        var repeatEndDate: Date?
        var hasScheduledNextOccurrence: Bool?
        var scheduledOccurrenceID: UUID?
        var generatedOccurrenceID: UUID?
        var previousOccurrenceCompletedAt: Date?
        var generatedOccurrenceWasEdited: Bool?
        var availableAt: Date?
        var earlyCompletionUnlockAt: Date?
        var alarmID: UUID?
        var alarmStopped: Bool?
        var alarmSnoozeMinutes: Int?
    }

    struct AlarmGroupRecord: Codable {
        var name: String
        var isEnabled: Bool
        var dateEnabled: Bool?
        var repeatDays: [Int]?
        var sortOrder: Int?
        var alarms: [Alarm]

        struct Alarm: Codable {
            var id: UUID
            var date: Date
            var isEnabled: Bool
        }
    }

    struct AppSettings: Codable {
        var bools: [String: Bool]
        var homeView: String?
        /// Home screen order as portable tokens: "today", "inbox", … or "folder:<folder id>".
        var folderOrder: [String]?
        /// Folders expanded in Mixed View, using the same tokens.
        var expandedFolders: [String]?
    }

    enum RestoreError: LocalizedError {
        case newerFormat(Int)

        var errorDescription: String? {
            switch self {
            case .newerFormat:
                String(localized: "This backup was made by a newer version of Duewisp. Update the app and try again.")
            }
        }
    }

    // UserDefaults keys mirrored from ContentView's @AppStorage properties.
    private static let boolKeys = [
        TodayWidgetUpdates.badgesEnabledKey, "showsCalendarItems", "showsBirthdays",
        "showsAllDayEvents", "showsTimedEvents", "showsGroupedReminders",
    ]
    private static let homeViewKey = "reminderHomeView"
    private static let folderOrderKey = "homeFolderOrder"
    private static let expandedFoldersKey = "mixedExpandedFolders"

    var summary: String {
        let active = reminders.filter { $0.deletedAt == nil && $0.calendarOccurrenceID == nil }.count
        return String(localized: "\(active) reminders, \(folders.count) folders and \(alarmGroups.count) alarm groups")
    }

    // MARK: Export

    @MainActor
    static func make(from context: ModelContext) throws -> DuewispBackup {
        let folders = try context.fetch(FetchDescriptor<ReminderFolder>(sortBy: [SortDescriptor(\.name)]))
        let folderIDs = Dictionary(uniqueKeysWithValues: folders.map { ($0.persistentModelID, UUID().uuidString) })
        let reminders = try context.fetch(FetchDescriptor<Reminder>(sortBy: [SortDescriptor(\.createdAt)]))
        let groups = try context.fetch(FetchDescriptor<AlarmGroup>(sortBy: [SortDescriptor(\.name)]))

        let defaults = UserDefaults.standard
        var bools: [String: Bool] = [:]
        for key in boolKeys {
            if let value = defaults.object(forKey: key) as? Bool { bools[key] = value }
        }
        let token: ([String: Any]) -> String? = { destination in
            guard destination.count == 1, let entry = destination.first else { return nil }
            guard entry.key == "folder" else { return entry.key }
            guard let id = (entry.value as? [String: Any])?["_0"] else { return nil }
            for folder in folders {
                if let encoded = jsonObject(for: folder.persistentModelID), (encoded as AnyObject).isEqual(id),
                   let folderID = folderIDs[folder.persistentModelID] {
                    return "folder:\(folderID)"
                }
            }
            return nil
        }

        return DuewispBackup(
            folders: folders.map {
                Folder(id: folderIDs[$0.persistentModelID]!, name: $0.name, sortOrder: $0.sortOrder,
                       showsRemindersInline: $0.showsRemindersInline)
            },
            reminders: reminders.map { r in
                ReminderRecord(
                    title: r.title, folderID: r.folder.flatMap { folderIDs[$0.persistentModelID] },
                    dueDate: r.dueDate, isDateOnly: r.isDateOnly, deletedAt: r.deletedAt,
                    isCompleted: r.isCompleted, completedAt: r.completedAt,
                    calendarOccurrenceID: r.calendarOccurrenceID, createdAt: r.createdAt,
                    repeatMode: r.repeatMode, repeatUnit: r.repeatUnit, repeatInterval: r.repeatInterval,
                    repeatAnchor: r.repeatAnchor, repeatStartDate: r.repeatStartDate, repeatEndDate: r.repeatEndDate,
                    hasScheduledNextOccurrence: r.hasScheduledNextOccurrence,
                    scheduledOccurrenceID: r.scheduledOccurrenceID, generatedOccurrenceID: r.generatedOccurrenceID,
                    previousOccurrenceCompletedAt: r.previousOccurrenceCompletedAt,
                    generatedOccurrenceWasEdited: r.generatedOccurrenceWasEdited,
                    availableAt: r.availableAt, earlyCompletionUnlockAt: r.earlyCompletionUnlockAt,
                    alarmID: r.alarmID, alarmStopped: r.alarmStopped, alarmSnoozeMinutes: r.alarmSnoozeMinutes
                )
            },
            alarmGroups: groups.map { g in
                AlarmGroupRecord(
                    name: g.name, isEnabled: g.isEnabled, dateEnabled: g.dateEnabled, repeatDays: g.repeatDays,
                    sortOrder: g.sortOrder,
                    alarms: g.alarms.sorted { $0.date < $1.date }.map { .init(id: $0.id, date: $0.date, isEnabled: $0.isEnabled) }
                )
            },
            settings: AppSettings(
                bools: bools,
                homeView: defaults.string(forKey: homeViewKey),
                folderOrder: destinations(forKey: folderOrderKey)?.compactMap(token),
                expandedFolders: destinations(forKey: expandedFoldersKey)?.compactMap(token)
            )
        )
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    static func decode(_ data: Data) throws -> DuewispBackup {
        struct Header: Decodable { var formatVersion: Int }
        let version = try JSONDecoder().decode(Header.self, from: data).formatVersion
        guard version <= currentFormatVersion else { throw RestoreError.newerFormat(version) }
        return try JSONDecoder().decode(DuewispBackup.self, from: data)
    }

    // MARK: Restore

    /// Replaces everything in the store with the backup, then reschedules alerts and refreshes widgets.
    @MainActor
    func restore(into context: ModelContext) async throws {
        do {
            for reminder in try context.fetch(FetchDescriptor<Reminder>()) { context.delete(reminder) }
            for group in try context.fetch(FetchDescriptor<AlarmGroup>()) { context.delete(group) }
            for alarm in try context.fetch(FetchDescriptor<GroupedAlarm>()) { context.delete(alarm) }
            for folder in try context.fetch(FetchDescriptor<ReminderFolder>()) { context.delete(folder) }

            var newFolders: [String: ReminderFolder] = [:]
            for record in folders {
                let folder = ReminderFolder(name: record.name)
                folder.sortOrder = record.sortOrder
                folder.showsRemindersInline = record.showsRemindersInline
                context.insert(folder)
                newFolders[record.id] = folder
            }
            for r in reminders {
                let reminder = Reminder(title: r.title, dueDate: r.dueDate)
                context.insert(reminder)
                reminder.folder = r.folderID.flatMap { newFolders[$0] }
                reminder.isDateOnly = r.isDateOnly
                reminder.deletedAt = r.deletedAt
                reminder.isCompleted = r.isCompleted
                reminder.completedAt = r.completedAt
                reminder.calendarOccurrenceID = r.calendarOccurrenceID
                reminder.createdAt = r.createdAt
                reminder.repeatMode = r.repeatMode
                reminder.repeatUnit = r.repeatUnit
                reminder.repeatInterval = r.repeatInterval
                reminder.repeatAnchor = r.repeatAnchor
                reminder.repeatStartDate = r.repeatStartDate
                reminder.repeatEndDate = r.repeatEndDate
                reminder.hasScheduledNextOccurrence = r.hasScheduledNextOccurrence
                reminder.scheduledOccurrenceID = r.scheduledOccurrenceID
                reminder.generatedOccurrenceID = r.generatedOccurrenceID
                reminder.previousOccurrenceCompletedAt = r.previousOccurrenceCompletedAt
                reminder.generatedOccurrenceWasEdited = r.generatedOccurrenceWasEdited
                reminder.availableAt = r.availableAt
                reminder.earlyCompletionUnlockAt = r.earlyCompletionUnlockAt
                reminder.alarmID = r.alarmID
                reminder.alarmStopped = r.alarmStopped
                reminder.alarmSnoozeMinutes = r.alarmSnoozeMinutes
            }
            for g in alarmGroups {
                let group = AlarmGroup(name: g.name)
                context.insert(group)
                group.isEnabled = g.isEnabled
                group.dateEnabled = g.dateEnabled
                group.repeatDays = g.repeatDays
                group.sortOrder = g.sortOrder
                group.alarms = g.alarms.map { record in
                    let alarm = GroupedAlarm(date: record.date)
                    context.insert(alarm)
                    alarm.id = record.id
                    alarm.isEnabled = record.isEnabled
                    return alarm
                }
            }
            try context.save()

            // Folder identifiers only exist once the new folders are saved.
            let defaults = UserDefaults.standard
            for key in Self.boolKeys {
                if let value = settings.bools[key] { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
            defaults.set(settings.homeView ?? "", forKey: Self.homeViewKey)
            let destination: (String) -> [String: Any]? = { token in
                guard token.hasPrefix("folder:") else { return [token: [String: Any]()] }
                guard let folder = newFolders[String(token.dropFirst("folder:".count))],
                      let id = Self.jsonObject(for: folder.persistentModelID) else { return nil }
                return ["folder": ["_0": id]]
            }
            Self.setDestinations(settings.folderOrder?.compactMap(destination), forKey: Self.folderOrderKey)
            Self.setDestinations(settings.expandedFolders?.compactMap(destination), forKey: Self.expandedFoldersKey)
        } catch {
            context.rollback()
            throw error
        }

        TodayWidgetUpdates.refresh(from: context)
        let reminders = try context.fetch(FetchDescriptor<Reminder>(predicate: #Predicate { $0.deletedAt == nil }))
        let groups = try context.fetch(FetchDescriptor<AlarmGroup>())
        await ReminderNotifications.sync(
            reminders.compactMap(ReminderNotifications.Alert.init),
            groupedAlarms: groups.flatMap(\.schedule)
        )
    }

    // ContentView stores folder destinations as JSON-encoded enums that embed SwiftData identifiers,
    // which change on restore. These helpers translate them to and from portable tokens.

    private static func jsonObject(for id: PersistentIdentifier) -> Any? {
        guard let data = try? JSONEncoder().encode(id) else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    private static func destinations(forKey key: String) -> [[String: Any]]? {
        guard let data = UserDefaults.standard.data(forKey: key), !data.isEmpty else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]]
    }

    private static func setDestinations(_ destinations: [[String: Any]]?, forKey key: String) {
        guard let destinations, let data = try? JSONSerialization.data(withJSONObject: destinations) else {
            UserDefaults.standard.removeObject(forKey: key)
            return
        }
        UserDefaults.standard.set(data, forKey: key)
    }
}

struct DuewispBackupDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Settings section for exporting all data to a file and restoring from one.
struct BackupSettingsSection: View {
    @Environment(\.modelContext) private var modelContext
    @State private var exportDocument: DuewispBackupDocument?
    @State private var showingExporter = false
    @State private var showingImporter = false
    @State private var pendingRestore: DuewispBackup?
    @State private var isRestoring = false
    @State private var resultMessage: ResultMessage?

    private struct ResultMessage: Identifiable {
        let id = UUID()
        let title: String
        let message: String
    }

    private var defaultFilename: String {
        "Duewisp Backup \(Date.now.formatted(.iso8601.year().month().day()))"
    }

    var body: some View {
        Section {
            Button("Export Backup", systemImage: "square.and.arrow.up") {
                exportBackup()
            }
            .fileExporter(
                isPresented: $showingExporter, document: exportDocument, contentType: .json,
                defaultFilename: defaultFilename
            ) { result in
                exportDocument = nil
                if case .failure(let error) = result {
                    resultMessage = ResultMessage(title: String(localized: "Couldn’t Save Backup"), message: error.localizedDescription)
                }
            }

            Button("Restore from Backup", systemImage: "square.and.arrow.down") {
                showingImporter = true
            }
            .disabled(isRestoring)
            .fileImporter(isPresented: $showingImporter, allowedContentTypes: [.json]) { result in
                readBackup(result)
            }
        } header: {
            Text("Backup")
        } footer: {
            Text("Save all reminders, folders, alarm groups and settings to a file in Files, or replace everything with a saved backup.")
        }
        .confirmationDialog(
            "Replace All Data?",
            isPresented: Binding(get: { pendingRestore != nil }, set: { if !$0 { pendingRestore = nil } }),
            titleVisibility: .visible,
            presenting: pendingRestore
        ) { backup in
            Button("Replace All Data", role: .destructive) {
                restore(backup)
            }
            Button("Cancel", role: .cancel) {}
        } message: { backup in
            Text("Everything in Duewisp will be replaced with \(backup.summary) from \(backup.exportedAt.formatted(date: .abbreviated, time: .shortened)). This can’t be undone.")
        }
        .alert(
            resultMessage?.title ?? "",
            isPresented: Binding(get: { resultMessage != nil }, set: { if !$0 { resultMessage = nil } }),
            presenting: resultMessage
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { result in
            Text(result.message)
        }
    }

    private func exportBackup() {
        do {
            exportDocument = DuewispBackupDocument(data: try DuewispBackup.make(from: modelContext).encoded())
            showingExporter = true
        } catch {
            resultMessage = ResultMessage(title: String(localized: "Couldn’t Create Backup"), message: error.localizedDescription)
        }
    }

    private func readBackup(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            pendingRestore = try DuewispBackup.decode(Data(contentsOf: url))
        } catch let error as DuewispBackup.RestoreError {
            resultMessage = ResultMessage(title: String(localized: "Couldn’t Open Backup"), message: error.localizedDescription)
        } catch is DecodingError {
            resultMessage = ResultMessage(title: String(localized: "Couldn’t Open Backup"), message: String(localized: "This file isn’t a Duewisp backup."))
        } catch {
            resultMessage = ResultMessage(title: String(localized: "Couldn’t Open Backup"), message: error.localizedDescription)
        }
    }

    private func restore(_ backup: DuewispBackup) {
        isRestoring = true
        Task {
            defer { isRestoring = false }
            do {
                try await backup.restore(into: modelContext)
                resultMessage = ResultMessage(title: String(localized: "Backup Restored"), message: backup.summary)
            } catch {
                resultMessage = ResultMessage(title: String(localized: "Couldn’t Restore Backup"), message: error.localizedDescription)
            }
        }
    }
}
