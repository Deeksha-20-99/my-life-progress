import Foundation

enum SupplementRoutine: String, Codable, CaseIterable, Identifiable {
    case morning = "Morning", afternoon = "Afternoon"
    var id: Self { self }
    var clock: Int { self == .morning ? 8 * 60 : 13 * 60 }
}

enum DoseStatus: String, Codable, CaseIterable, Identifiable {
    case pending = "Pending", taken = "Taken", skipped = "Skipped", missed = "Missed"
    var id: Self { self }
}

enum SupplementFrequency: String, Codable, CaseIterable, Identifiable {
    case daily = "Daily", weekdays = "Selected weekdays", interval = "Every few days"
    var id: Self { self }
}

struct SupplementSchedule: Codable, Equatable {
    var title = ""
    var brand = ""
    var dosage: Double?
    var unit = ""
    var count: Double = 1
    var form = "capsule"
    var facts = NutritionFacts()
    var routine: SupplementRoutine = .morning
    var frequency: SupplementFrequency = .daily
    var weekdays: Set<Int> = [2, 3, 4, 5, 6]
    var everyDays = 2
    var starts = Date.now.day
    var ends: Date?
    var instructions = ""
    var reminderClock: Int?
    var muteReminder = false

    var amount: String {
        let strength = dosage.map { "\(number($0, digits: 2)) \(unit)" }
        return ["\(number(count, digits: 2)) \(form)", strength].compactMap { $0 }.joined(separator: " · ")
    }

    var isValid: Bool {
        !title.trimmed.isEmpty && count.isPositiveAmount && (dosage?.isPositiveAmount ?? true)
            && everyDays > 0 && weekdays.allSatisfy { (1...7).contains($0) }
            && (ends?.day ?? .distantFuture) >= starts.day
            && (reminderClock.map { (0..<1440).contains($0) } ?? true)
    }

    func occurs(on date: Date) -> Bool {
        guard starts.day <= date.day, date.day <= (ends?.day ?? .distantFuture) else { return false }
        let calendar = Calendar.current
        switch frequency {
        case .daily: return true
        case .weekdays: return weekdays.contains(calendar.component(.weekday, from: date))
        case .interval:
            let days = calendar.dateComponents([.day], from: starts.day, to: date.day).day ?? 0
            return days.isMultiple(of: max(1, everyDays))
        }
    }
}

struct SupplementScheduleVersion: Codable, Equatable {
    var until: Date
    var schedule: SupplementSchedule
}

struct SupplementInactivePeriod: Codable, Equatable {
    var from: Date
    var until: Date
}

struct SupplementPlan: PlannerRecord {
    static let kind = "supplement-plan"
    var id = UUID()
    var schedule = SupplementSchedule()
    var archivedAt: Date?
    var deletedAt: Date?
    var inactivePeriods: [SupplementInactivePeriod]?
    var revisions: [SupplementScheduleVersion] = []

    var isValidRecord: Bool { schedule.isValid && revisions.allSatisfy { $0.schedule.isValid } }

    mutating func toggleArchive(now: Date = .now) {
        if let archivedAt {
            var periods = inactivePeriods ?? []
            if archivedAt.day < now.day {
                periods.append(SupplementInactivePeriod(from: archivedAt.day, until: now.day))
            }
            inactivePeriods = periods
            self.archivedAt = nil
        } else {
            archivedAt = now
        }
    }

    func schedule(on date: Date) -> SupplementSchedule? {
        if let end = archivedAt ?? deletedAt, date.day >= end.day { return nil }
        if (inactivePeriods ?? []).contains(where: { $0.from.day <= date.day && date.day < $0.until.day }) { return nil }
        let version = revisions.first { date.day < $0.until.day }?.schedule ?? schedule
        return version.occurs(on: date) ? version : nil
    }
}

struct SupplementDose: Codable, Equatable {
    var planID: UUID
    var dayKey: String
    var routine: SupplementRoutine
    var scheduledAt: Date
    var status: DoseStatus
    var takenAt: Date?
    var localClock: Int?

    var diaryDate: Date {
        let fields = dayKey.split(separator: "-").compactMap { Int($0) }
        guard fields.count == 3 else { return takenAt ?? scheduledAt }
        let calendar = Calendar(identifier: .gregorian)
        let day = calendar.date(from: DateComponents(year: fields[0], month: fields[1], day: fields[2]))
        return day?.atClock(localClock ?? (takenAt ?? scheduledAt).wallClockMinutes) ?? takenAt ?? scheduledAt
    }
}

struct SupplementOccurrence: Identifiable {
    var planID: UUID
    var day: Date
    var schedule: SupplementSchedule
    var logged: FoodEntry?
    var id: UUID { planID }

    var status: DoseStatus { logged?.dose?.status ?? (day < Date.now.day ? .missed : .pending) }
}

extension Date {
    var wellnessDayKey: String {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: self)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }
}

extension LocalStore {
    func saveSupplement(_ plan: SupplementPlan, now: Date = .now) -> Bool {
        var updated = plan
        if let previous = get(SupplementPlan.self, plan.id), previous.schedule != plan.schedule,
           previous.revisions.last?.until.sameDay(as: now) != true {
            updated.revisions.append(SupplementScheduleVersion(until: now.day, schedule: previous.schedule))
        }
        return put(updated)
    }

    func supplementOccurrences(on date: Date, doses: [FoodEntry]? = nil) -> [SupplementOccurrence] {
        let records = (doses ?? all(FoodEntry.self)).filter { $0.dose?.dayKey == date.wellnessDayKey }
        return all(SupplementPlan.self).compactMap { plan in
            let logged = records.first { $0.dose?.planID == plan.id }
            guard var schedule = plan.schedule(on: date) ?? (logged == nil ? nil : plan.schedule) else { return nil }
            if let logged, let dose = logged.dose {
                schedule.title = logged.title
                schedule.facts = logged.facts
                schedule.routine = dose.routine
            }
            return SupplementOccurrence(planID: plan.id, day: date.day, schedule: schedule, logged: logged)
        }.sorted { $0.schedule.title.localizedStandardCompare($1.schedule.title) == .orderedAscending }
    }

    func recordSupplements(
        _ occurrences: [SupplementOccurrence], status: DoseStatus, takenAt: Date? = nil
    ) -> Bool {
        var changes: [FoodEntry] = []
        for row in occurrences {
            let key = row.day.wellnessDayKey
            let current = all(FoodEntry.self).first { $0.dose?.planID == row.planID && $0.dose?.dayKey == key }
            guard current?.dose?.status != status || takenAt != nil else { continue }
            let scheduledAt = current?.dose?.scheduledAt ?? row.day.atClock(
                row.schedule.reminderClock ?? supplementReminders.rule(row.schedule.routine).clock
            )
            let time = status == .taken ? (takenAt ?? Date.now.movingTime(to: row.day)) : nil
            guard time?.wellnessDayKey == nil || time?.wellnessDayKey == key else {
                errorMessage = "Use a time on the selected diary date."
                return false
            }
            var entry = current ?? FoodEntry(title: row.schedule.title, serving: row.schedule.amount,
                                             facts: row.schedule.facts, meal: .supplement,
                                             muteReminder: true, sourceKind: .supplement)
            entry.date = time ?? scheduledAt
            entry.actual = status == .taken ? 1 : nil
            entry.dose = SupplementDose(planID: row.planID, dayKey: key, routine: row.schedule.routine,
                                        scheduledAt: scheduledAt, status: status, takenAt: time, localClock: entry.date.wallClockMinutes)
            changes.append(entry)
        }
        return changes.isEmpty || putTogether(changes)
    }
}
