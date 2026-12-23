import SwiftUI

enum Routine: String, Codable, CaseIterable, Identifiable {
    case morning = "Morning", afternoon = "Afternoon", evening = "Evening", night = "Night", anytime = "Anytime"
    var id: Self { self }
    var hour: Int {
        switch self {
        case .morning: 8
        case .afternoon: 13
        case .evening: 19
        case .night: 21
        case .anytime: 12
        }
    }
    var icon: String {
        switch self {
        case .morning: "sunrise"
        case .afternoon: "sun.max"
        case .evening: "moon.stars"
        case .night: "moon.zzz"
        case .anytime: "clock"
        }
    }
}

enum HabitMeasure: String, Codable, CaseIterable, Identifiable {
    case check = "Yes / no", quantity = "Quantity", frequency = "Frequency", duration = "Duration"
    var id: Self { self }
}

enum HabitFrequency: String, Codable, CaseIterable, Identifiable {
    case daily = "Daily", weekly = "Weekly", monthly = "Monthly", custom = "Selected weekdays", interval = "Every few days"
    var id: Self { self }
}

enum HabitStatus: String, Codable, CaseIterable, Identifiable {
    case complete = "Completed", partial = "Partial", skipped = "Skipped", missed = "Missed"
    case pending = "Pending", unscheduled = "Not scheduled", future = "Future"
    var id: Self { self }

    var symbol: String {
        switch self {
        case .complete: "checkmark.circle.fill"
        case .partial: "circle.lefthalf.filled"
        case .skipped: "forward.circle"
        case .missed: "xmark.circle"
        case .pending: "circle"
        case .unscheduled: "minus"
        case .future: "calendar"
        }
    }

    var tint: Color {
        switch self {
        case .complete: .pine
        case .partial: .orange
        case .missed: .red
        default: .secondary
        }
    }
}

struct HabitSchedule: Codable, Equatable {
    var frequency: HabitFrequency = .daily
    var weekdays: Set<Int> = [2]
    var from: Date
    var startsOn: Date?
    var endsOn: Date?
    var intervalDays: Int?
    var monthDay: Int?

    func includes(_ day: Date) -> Bool {
        let anchor = (startsOn ?? from).day
        guard day.day >= max(from.day, anchor), day.day <= (endsOn?.day ?? .distantFuture) else { return false }
        let calendar = Calendar.current
        switch frequency {
        case .daily: return true
        case .weekly, .custom: return weekdays.contains(calendar.component(.weekday, from: day))
        case .monthly:
            let last = calendar.range(of: .day, in: .month, for: day)?.count ?? 31
            return calendar.component(.day, from: day) == min(last, monthDay ?? calendar.component(.day, from: anchor))
        case .interval:
            let offset = calendar.dateComponents([.day], from: anchor, to: day.day).day ?? 0
            return offset.isMultiple(of: max(1, intervalDays ?? 2))
        }
    }
}

struct HabitReminder: Codable, Equatable {
    var clock: Int
    var sound = true
}

enum HabitLink: String, Codable, CaseIterable, Identifiable {
    case water = "Hydration goal", morning = "Morning supplements", afternoon = "Afternoon supplements"
    case study = "Study minutes", reflection = "Daily reflection", papers = "Paper reading minutes"
    var id: Self { self }
    var measure: HabitMeasure { self == .study || self == .papers ? .duration : .check }
}

struct HabitTracking: Codable, Equatable {
    var measure: HabitMeasure
    var target: Double
    var unit: String
    var link: HabitLink?
    var goal: Double { measure == .check ? 1 : target }
}

struct HabitTrackingRevision: Codable, Equatable {
    var until: Date
    var value: HabitTracking
}

struct HabitPause: Codable, Equatable {
    var start: Date
    var end: Date
}

struct HabitRoutine: PlannerRecord {
    static let kind = "habit-routine"
    var id = UUID()
    var title = ""
    var time = Routine.anytime
    var color = BookColor(0xD4EDC3)
}

struct Habit: PlannerRecord {
    static let kind = "habit"
    var id = UUID()
    var title = ""
    var category = ""
    var routine: Routine = .morning
    var measure: HabitMeasure = .check
    var target: Double = 1
    var unit = ""
    var schedule = HabitSchedule(from: Date.now.day)
    var priorSchedules: [HabitSchedule] = []
    var reminder: HabitReminder?
    var archivedAt: Date?
    var notes = ""
    var notesFormatting: Data?
    var description: String?
    var markerColor: BookColor?
    var iconName: String?
    var routineID: UUID?
    var routineOrder: Int?
    var link: HabitLink?
    var trackingHistory: [HabitTrackingRevision]?
    var pausedAt: Date?
    var inactive: [HabitPause]?
    var deletedAt: Date?
    var reminders: [HabitAlertRule]?
    var reminderPausedUntil: Date?

    var color: Color { (markerColor ?? BookColor(0x3C806A)).color }
    var icon: String { iconName?.trimmed.isEmpty == false ? iconName ?? routine.icon : routine.icon }
    var tracking: HabitTracking { HabitTracking(measure: measure, target: target, unit: unit, link: link) }
    func tracking(on day: Date) -> HabitTracking {
        trackingHistory?.first(where: { day.day < $0.until.day })?.value ?? tracking
    }
    var firstDay: Date { ([schedule] + priorSchedules).map(\.from).min()?.day ?? schedule.from.day }

    var goal: Double { measure == .check ? 1 : target }
    var units: String {
        switch measure {
        case .check: ""
        case .quantity: unit
        case .frequency: "times"
        case .duration: unit == "h" ? "h" : "min"
        }
    }

    func scheduled(on day: Date) -> Bool {
        guard [archivedAt, pausedAt, deletedAt].compactMap({ $0?.day }).allSatisfy({ day.day < $0 }),
              !(inactive ?? []).contains(where: { $0.start.day <= day.day && day.day < $0.end.day }) else { return false }
        let effective = ([schedule] + priorSchedules)
            .filter { $0.from.day <= day.day }
            .max { $0.from < $1.from }
        return effective?.includes(day) ?? false
    }
}

struct HabitLog: PlannerRecord {
    static let kind = "habit-log"
    var id = UUID()
    var habitID: UUID
    var day: Date
    var amount: Double = 0
    var override: HabitStatus?
    var notes = ""
    var dayKey: String?
    var targetAtLogging: Double?
    var notesFormatting: Data?
}

struct HabitHistory {
    struct Key: Hashable {
        var habitID: UUID
        var day: String
    }

    var logs: [Key: HabitLog]
    var sources: HabitSources

    init(_ logs: [HabitLog], sources: HabitSources = HabitSources()) {
        self.sources = sources
        self.logs = Dictionary(logs.map { (Key(habitID: $0.habitID, day: $0.dayKey ?? $0.day.wellnessDayKey), $0) },
                               uniquingKeysWith: { lhs, rhs in lhs.id.uuidString < rhs.id.uuidString ? lhs : rhs })
    }

    func log(_ habit: Habit, on day: Date) -> HabitLog? {
        logs[Key(habitID: habit.id, day: day.wellnessDayKey)]
    }

    func amount(_ habit: Habit, on day: Date) -> Double? {
        let tracking = habit.tracking(on: day)
        if let link = tracking.link {
            let value = sources.value(link, on: day)
            return link.measure == .duration && tracking.unit == "h" ? value.map { $0 / 60 } : value
        }
        return log(habit, on: day)?.amount
    }

    func status(_ habit: Habit, on day: Date, today: Date = .now) -> HabitStatus {
        guard day.day <= today.day else { return .future }
        let tracking = habit.tracking(on: day)
        if tracking.link == nil, let override = log(habit, on: day)?.override { return override }
        guard habit.scheduled(on: day) || (tracking.link == nil && log(habit, on: day) != nil) else { return .unscheduled }
        if let amount = amount(habit, on: day) {
            let target = tracking.link == nil ? log(habit, on: day)?.targetAtLogging ?? tracking.goal : tracking.goal
            if amount >= target { return .complete }
            if amount > 0 { return .partial }
            if tracking.link == nil { return .missed }
        }
        return day.day < today.day ? .missed : .pending
    }

    func longest(_ habit: Habit, today: Date = .now) -> Int {
        guard habit.firstDay <= today.day else { return 0 }
        let days = DateInterval(start: habit.firstDay, end: today.day.adding(.day, 1)).days
        var running = 0
        var best = 0
        for day in days {
            switch status(habit, on: day, today: today) {
            case .complete: running += 1; best = max(best, running)
            case .missed, .partial: running = 0
            default: break
            }
        }
        return best
    }

    func streak(_ habit: Habit, today: Date = .now) -> Int {
        let start = habit.firstDay
        var consecutive = 0
        var date = today.day
        while date >= start {
            switch status(habit, on: date, today: today) {
            case .complete: consecutive += 1
            case .missed, .partial: return consecutive
            case .pending, .skipped, .unscheduled, .future: break
            }
            date = date.adding(.day, -1)
        }
        return consecutive
    }

    func totals(_ habits: [Habit], days: [Date], today: Date = .now) -> (completed: Int, expected: Int) {
        var completed = 0
        var expected = 0
        for day in days where day.day <= today.day {
            for habit in habits {
                switch status(habit, on: day, today: today) {
                case .complete: if habit.scheduled(on: day) { completed += 1; expected += 1 }
                case .partial, .missed, .skipped, .pending: if habit.scheduled(on: day) { expected += 1 }
                case .unscheduled, .future: break
                }
            }
        }
        return (completed, expected)
    }
}

extension LocalStore {
    var habitHistory: HabitHistory { HabitHistory(all(HabitLog.self), sources: HabitSources(store: self)) }

    func saveHabit(_ draft: Habit, now: Date = .now) -> Bool {
        var value = draft
        if let original = get(Habit.self, draft.id) {
            if original.schedule != draft.schedule && original.schedule.from.day < now.day {
                value.priorSchedules.append(original.schedule)
                value.schedule.startsOn = value.schedule.startsOn ?? value.schedule.from
                value.schedule.from = now.day
            }
            if original.tracking != draft.tracking, original.firstDay < now.day,
               original.trackingHistory?.last?.until.sameDay(as: now) != true {
                var versions = original.trackingHistory ?? []
                versions.append(HabitTrackingRevision(until: now.day, value: original.tracking))
                value.trackingHistory = versions
            }
            for previous in [original.pausedAt, original.archivedAt].compactMap({ $0 })
                where value.pausedAt == nil && value.archivedAt == nil && previous.day < now.day {
                value.inactive = (value.inactive ?? []) + [HabitPause(start: previous.day, end: now.day)]
            }
        }
        return put(value)
    }

    func saveHabitLog(_ draft: HabitLog) -> Bool {
        guard let habit = get(Habit.self, draft.habitID), habit.tracking(on: draft.day).link == nil,
              draft.day.day <= Date.now.day, draft.amount.isFinite, draft.amount >= 0 else { return false }
        var value = draft
        let original = HabitHistory(all(HabitLog.self)).log(habit, on: draft.day)
        value.id = original?.id ?? value.id
        value.targetAtLogging = original?.targetAtLogging ?? habit.tracking(on: draft.day).goal
        value.dayKey = draft.day.wellnessDayKey
        return put(value)
    }

    func toggleHabit(_ habit: Habit, on day: Date) {
        guard day.day <= Date.now.day, habit.tracking(on: day).link == nil else { return }
        let history = HabitHistory(all(HabitLog.self))
        if history.status(habit, on: day) == .complete, let log = history.log(habit, on: day) {
            remove(log)
        } else {
            var log = history.log(habit, on: day) ?? HabitLog(habitID: habit.id, day: day.day)
            log.amount = log.targetAtLogging ?? habit.tracking(on: day).goal
            log.override = nil
            _ = saveHabitLog(log)
        }
    }
}

struct WeekdayPicker: View {
    @Binding var days: Set<Int>

    var body: some View {
        HStack {
            ForEach(1...7, id: \.self) { index in
                Button(Calendar.current.veryShortWeekdaySymbols[index - 1]) {
                    if days.contains(index) { days.remove(index) } else { days.insert(index) }
                }.buttonStyle(.bordered).tint(days.contains(index) ? Color.pine : Color.secondary)
                    .accessibilityLabel(Calendar.current.weekdaySymbols[index - 1])
                    .accessibilityAddTraits(days.contains(index) ? .isSelected : [])
            }
        }
    }
}

struct HabitLogEditor: View {
    @Environment(LocalStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var habit: Habit
    @State var log: HabitLog

    var body: some View {
        EditSheet(title: habit.title, valid: log.amount.isFinite && log.amount >= 0) {
            store.saveHabitLog(log)
        } content: {
            LabeledContent("Date", value: log.day.formatted(date: .abbreviated, time: .omitted))
            Picker("Status", selection: $log.override) {
                Text("Use recorded amount").tag(HabitStatus?.none)
                ForEach([HabitStatus.complete, .partial, .skipped, .missed]) { status in
                    Text(status.rawValue).tag(Optional(status))
                }
            }
            if habit.tracking(on: log.day).measure != .check {
                TextField("Amount \(habit.units)", value: $log.amount, format: .number)
            } else {
                Toggle("Completed", isOn: Binding(get: { log.amount >= 1 }, set: { log.amount = $0 ? 1 : 0 }))
            }
            ModuleRichNotes(title: "Notes", appearance: store.preferences.habitAppearance ?? BookAppearance(),
                            text: $log.notes, formatting: $log.notesFormatting)
            if store.get(HabitLog.self, log.id) != nil {
                Button("Clear log", role: .destructive) { if store.remove(log) { dismiss() } }
            }
        }
    }
}
