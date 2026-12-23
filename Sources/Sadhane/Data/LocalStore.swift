import Foundation
import Observation
import SwiftData

protocol PlannerRecord: Codable, Identifiable, Equatable where ID == UUID {
    static var kind: String { get }
    var isValidRecord: Bool { get }
}

extension PlannerRecord {
    var isValidRecord: Bool { true }
}

struct RecordSnapshot: Codable, Equatable {
    var id: UUID
    var kind: String
    var payload: Data

    init<T: PlannerRecord>(_ value: T) throws {
        id = value.id
        kind = T.kind
        payload = try JSONEncoder().encode(value)
    }

    func decode<T: PlannerRecord>(_ type: T.Type) throws -> T {
        let value = try JSONDecoder().decode(type, from: payload)
        guard kind == T.kind, value.id == id, value.isValidRecord else { throw StoreError.invalidRecord }
        return value
    }
}

// Use the public SwiftData backing APIs so the model also builds with Command Line Tools.
final class StoredRecord: PersistentModel {
    static var schemaMetadata: [Schema.PropertyMetadata] {
        [
            .init(name: "recordID", keypath: \StoredRecord.recordID, metadata: Schema.Attribute(.unique)),
            .init(name: "kind", keypath: \StoredRecord.kind),
            .init(name: "payload", keypath: \StoredRecord.payload)
        ]
    }

    // Initialize backing storage for both newly created rows and rows SwiftData faults in.
    var persistentBackingData: any BackingData<StoredRecord> = StoredRecord.createBackingData()

    init(backingData: any BackingData<StoredRecord>) {
        persistentBackingData = backingData
    }

    init(_ snapshot: RecordSnapshot) {
        recordID = snapshot.id
        kind = snapshot.kind
        payload = snapshot.payload
    }

    var recordID: UUID {
        get { persistentBackingData.getValue(forKey: \.recordID) }
        set { persistentBackingData.setValue(forKey: \.recordID, to: newValue) }
    }

    var kind: String {
        get { persistentBackingData.getValue(forKey: \.kind) }
        set { persistentBackingData.setValue(forKey: \.kind, to: newValue) }
    }

    var payload: Data {
        get { persistentBackingData.getValue(forKey: \.payload) }
        set { persistentBackingData.setValue(forKey: \.payload, to: newValue) }
    }

    var snapshot: RecordSnapshot {
        RecordSnapshot(id: recordID, kind: kind, payload: payload)
    }
}

extension RecordSnapshot {
    fileprivate init(id: UUID, kind: String, payload: Data) {
        self.id = id
        self.kind = kind
        self.payload = payload
    }
}

enum StoreError: LocalizedError {
    case invalidRecord, unsupportedBackup, duplicateID

    var errorDescription: String? {
        switch self {
        case .invalidRecord: "This file contains an invalid planner record."
        case .unsupportedBackup: "This backup uses an unsupported format."
        case .duplicateID: "Two records in this file share an identifier."
        }
    }
}

@MainActor @Observable
final class LocalStore {
    private static let schema = Schema([StoredRecord.self])
    private let container: ModelContainer
    private let context: ModelContext
    var waterUndo: [WaterChange] = []
    private var records: [UUID: StoredRecord] = [:]
    private var values: [String: [UUID: any PlannerRecord]] = [:]
    var errorMessage: String?

    init(inMemory: Bool = false, url: URL? = nil, applicationSupport: URL = .applicationSupportDirectory) throws {
        let schema = Self.schema
        let configuration: ModelConfiguration
        if let url {
            configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        } else if inMemory {
            configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        } else {
            let destination = try SadhaneStorage.prepareStore(in: applicationSupport) { snapshot in
                let copiedStore = ModelConfiguration(schema: schema, url: snapshot, cloudKitDatabase: .none)
                let staged = try ModelContainer(for: schema, configurations: copiedStore)
                for row in try staged.mainContext.fetch(FetchDescriptor<StoredRecord>()) {
                    _ = try Self.decode(row.snapshot)
                }
            }
            configuration = ModelConfiguration(schema: schema, url: destination, cloudKitDatabase: .none)
        }
        container = try ModelContainer(for: schema, configurations: configuration)
        context = container.mainContext
        context.autosaveEnabled = false
        for row in try context.fetch(FetchDescriptor<StoredRecord>()) {
            let snapshot = row.snapshot
            let value = try Self.decode(snapshot)
            records[row.recordID] = row
            values[row.kind, default: [:]][row.recordID] = value
        }
    }

    func all<T: PlannerRecord>(_ type: T.Type) -> [T] {
        values[T.kind, default: [:]].values.compactMap { $0 as? T }
    }

    func get<T: PlannerRecord>(_ type: T.Type, _ id: UUID?) -> T? {
        guard let id else { return nil }
        return values[T.kind]?[id] as? T
    }

    @discardableResult
    func put<T: PlannerRecord>(_ value: T) -> Bool {
        save {
            if var updated = value as? Preferences {
                let previous = preferences
                let oldGoal = previous.water?.goal ?? WaterSettings().goal
                if oldGoal != (updated.water?.goal ?? WaterSettings().goal),
                   previous.waterGoalHistory?.last?.until.sameDay(as: .now) != true {
                    updated.waterGoalHistory = (previous.waterGoalHistory ?? []) + [WaterGoalPeriod(until: .now.day, goal: oldGoal)]
                }
                try apply([RecordSnapshot(updated)], deleting: [])
            } else {
                try apply([RecordSnapshot(value)], deleting: [])
            }
        }
    }

    @discardableResult
    func remove<T: PlannerRecord>(_ value: T) -> Bool {
        save { try apply([], deleting: [value.id]) }
    }

    @discardableResult
    func save(_ operation: () throws -> Void) -> Bool {
        do {
            try operation()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func putTogether(_ values: [any PlannerRecord]) -> Bool {
        save { try apply(values.map { try RecordSnapshot($0) }, deleting: []) }
    }

    func removeCalendarSeries(_ block: CalendarBlock) -> Bool {
        let ids = all(CalendarBlock.self).filter { $0.seriesID == block.id }.map(\.id) + [block.id]
        return save { try apply([], deleting: Set(ids)) }
    }

    func removeTask(_ task: WorkTask) {
        let children = all(WorkTask.self).filter { $0.parentID == task.id }
        save { try apply([], deleting: Set(children.map(\.id) + [task.id])) }
    }

    func removeHabit(_ habit: Habit) -> Bool {
        var updated = habit
        updated.deletedAt = .now
        return put(updated)
    }

    private func apply(_ snapshots: [RecordSnapshot], deleting ids: Set<UUID>) throws {
        let decoded = try snapshots.map(Self.decode)
        guard Set(snapshots.map(\.id)).count == snapshots.count else { throw StoreError.duplicateID }
        if decoded.contains(where: { ($0 as? FoodEntry)?.dose != nil || ($0 as? WaterEntry)?.notificationID != nil }) {
            try validateIntakeKeys(decoded, deleting: ids)
        }
        var nextRecords = records
        var nextValues = values
        for id in ids {
            if let row = nextRecords.removeValue(forKey: id) {
                nextValues[row.kind]?[id] = nil
                context.delete(row)
            }
        }
        do {
            for (snapshot, value) in zip(snapshots, decoded) {
                if let row = nextRecords[snapshot.id] {
                    guard row.kind == snapshot.kind else { throw StoreError.duplicateID }
                    row.payload = snapshot.payload
                } else {
                    let row = StoredRecord(snapshot)
                    context.insert(row)
                    nextRecords[snapshot.id] = row
                }
                nextValues[snapshot.kind, default: [:]][snapshot.id] = value
            }
            try context.save()
            records = nextRecords
            values = nextValues
        } catch {
            context.rollback()
            throw error
        }
    }

    private func validateIntakeKeys(_ decoded: [any PlannerRecord], deleting ids: Set<UUID>) throws {
        let replaced = ids.union(decoded.map { $0.id })
        let retained = all(FoodEntry.self).filter { $0.dose != nil && !replaced.contains($0.id) }
        let doses = retained + decoded.compactMap { $0 as? FoodEntry }
        let keys = doses.compactMap { row in row.dose.map { "\($0.planID.uuidString):\($0.dayKey)" } }
        guard Set(keys).count == keys.count else { throw StoreError.duplicateID }

        let drinks = all(WaterEntry.self).filter { !replaced.contains($0.id) } + decoded.compactMap { $0 as? WaterEntry }
        let notifications = drinks.compactMap(\.notificationID)
        guard Set(notifications).count == notifications.count else { throw StoreError.duplicateID }
    }

    private struct Backup: Codable {
        var version: Int
        var exportedAt: Date
        var records: [RecordSnapshot]
    }

    func exportData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(Backup(
            version: 1, exportedAt: .now,
            records: records.values.map(\.snapshot).sorted { $0.id.uuidString < $1.id.uuidString }
        ))
    }

    func importData(_ data: Data, replace: Bool) throws {
        let backup = try JSONDecoder().decode(Backup.self, from: data)
        guard backup.version == 1 else { throw StoreError.unsupportedBackup }
        let importedIDs = Set(backup.records.map(\.id))
        let deleting = replace ? Set(records.keys).subtracting(importedIDs) : []
        try apply(backup.records, deleting: deleting)
        waterUndo.removeAll()
    }

    private static func decode(_ snapshot: RecordSnapshot) throws -> any PlannerRecord {
        switch snapshot.kind {
        case Preferences.kind: try snapshot.decode(Preferences.self)
        case CalendarBlock.kind: try snapshot.decode(CalendarBlock.self)
        case PlanningNote.kind: try snapshot.decode(PlanningNote.self)
        case WaterEntry.kind: try snapshot.decode(WaterEntry.self)
        case Food.kind: try snapshot.decode(Food.self)
        case RecipeVersion.kind: try snapshot.decode(RecipeVersion.self)
        case SupplementPlan.kind: try snapshot.decode(SupplementPlan.self)
        case FoodEntry.kind: try snapshot.decode(FoodEntry.self)
        case DailyThought.kind: try snapshot.decode(DailyThought.self)
        case HabitRoutine.kind: try snapshot.decode(HabitRoutine.self)
        case Habit.kind: try snapshot.decode(Habit.self)
        case HabitLog.kind: try snapshot.decode(HabitLog.self)
        case StudySubject.kind: try snapshot.decode(StudySubject.self)
        case HandbookTemplate.kind: try snapshot.decode(HandbookTemplate.self)
        case LiteratureMatrix.kind: try snapshot.decode(LiteratureMatrix.self)
        case ResearchGap.kind: try snapshot.decode(ResearchGap.self)
        case ResearchProject.kind: try snapshot.decode(ResearchProject.self)
        case ResearchItem.kind: try snapshot.decode(ResearchItem.self)
        case StudySession.kind: try snapshot.decode(StudySession.self)
        case FocusState.kind: try snapshot.decode(FocusState.self)
        case WorkTask.kind: try snapshot.decode(WorkTask.self)
        case PersonalGoal.kind: try snapshot.decode(PersonalGoal.self)
        case JournalEntry.kind: try snapshot.decode(JournalEntry.self)
        case JournalPrompt.kind: try snapshot.decode(JournalPrompt.self)
        case ReminderRule.kind: try snapshot.decode(ReminderRule.self)
        default: throw StoreError.invalidRecord
        }
    }
}
