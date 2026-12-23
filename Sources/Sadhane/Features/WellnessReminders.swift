import SwiftUI
import UserNotifications

struct HydrationReminder: Codable, Equatable {
    var enabled = false
    var intervals = true
    var start = 8 * 60
    var end = 20 * 60
    var everyMinutes = 120
    var times = [9 * 60, 12 * 60, 15 * 60]
    var days = Set(1...7)
    var sound = true
    var message = ""
    var snoozeMinutes = 15
    var stopAtGoal = true
    var pausedUntil: Date?
    var presetMilliliters: Double = 240

    var isValid: Bool {
        (0..<1440).contains(start) && (start..<1440).contains(end)
            && (5...720).contains(everyMinutes) && times.allSatisfy { (0..<1440).contains($0) }
            && (1...180).contains(snoozeMinutes) && days.allSatisfy { (1...7).contains($0) }
            && presetMilliliters.isPositiveAmount && presetMilliliters <= 100_000
    }

    var clocks: [Int] {
        guard isValid else { return [] }
        return intervals ? Array(stride(from: start, through: end, by: everyMinutes)) : Array(Set(times)).sorted()
    }
}

struct RoutineReminder: Codable, Equatable {
    var enabled = false
    var clock: Int
    var days = Set(1...7)
    var sound = true
    var message = ""
    var snoozeMinutes = 15

    var isValid: Bool {
        (0..<1440).contains(clock) && (1...180).contains(snoozeMinutes) && days.allSatisfy { (1...7).contains($0) }
    }
}

struct SupplementReminders: Codable, Equatable {
    var morning = RoutineReminder(clock: SupplementRoutine.morning.clock)
    var afternoon = RoutineReminder(clock: SupplementRoutine.afternoon.clock)

    func rule(_ routine: SupplementRoutine) -> RoutineReminder { routine == .morning ? morning : afternoon }
    var isValid: Bool { morning.isValid && afternoon.isValid }
}

enum WellnessReminderAction: Codable, Equatable {
    case water
    case supplements(routine: SupplementRoutine, ids: [UUID], day: Date)

    var category: String {
        switch self {
        case .water: "sadhane.water"
        case .supplements: "sadhane.supplements"
        }
    }
}

struct WellnessSnooze: Codable, Equatable {
    var id: String
    var action: WellnessReminderAction
    var at: Date
}

extension LocalStore {
    var hydrationReminder: HydrationReminder { preferences.hydrationReminder ?? HydrationReminder() }
    var supplementReminders: SupplementReminders { preferences.supplementReminders ?? SupplementReminders() }

    func wellnessNotificationSpecs(now: Date = .now) -> [NotificationSpec] {
        guard reminderSettings.enabled else { return [] }
        let calendar = Calendar.current
        let range = DateInterval(start: now.day, end: now.day.adding(.day, 14))
        let doses = all(FoodEntry.self).filter { $0.dose != nil }
        let waterTotals = Dictionary(grouping: waterEntries(in: range), by: { $0.date.wellnessDayKey })
            .mapValues { $0.reduce(0) { $0 + $1.milliliters } }
        let snoozes = (preferences.reminderSnoozes ?? []).filter { $0.at > now }
        var water: [NotificationSpec] = []
        var supplements: [NotificationSpec] = []
        let waterRule = hydrationReminder

        for day in range.days {
            let weekday = calendar.component(.weekday, from: day)
            if waterRule.enabled && waterRule.days.contains(weekday) {
                let dates = Set(waterRule.clocks.map { day.atClock($0) })
                for date in dates {
                    let snoozed = snoozes.contains { $0.action == .water && $0.at.sameDay(as: day) && date <= $0.at }
                    if !snoozed,
                       let spec = waterSpec(at: date, id: "water.\(day.wellnessDayKey).\(date.wallClockMinutes)",
                                            total: waterTotals[day.wellnessDayKey, default: 0], now: now) {
                        water.append(spec)
                    }
                }
            }
            let occurrences = supplementOccurrences(on: day, doses: doses)
            for routine in SupplementRoutine.allCases {
                let rule = supplementReminders.rule(routine)
                guard rule.enabled, rule.days.contains(weekday) else { continue }
                let pending = occurrences.filter { $0.schedule.routine == routine && $0.status == .pending && !$0.schedule.muteReminder }
                let groups = Dictionary(grouping: pending, by: { day.atClock($0.schedule.reminderClock ?? rule.clock) })
                for (date, rows) in groups {
                    let blocked = snoozes.flatMap { snooze -> [UUID] in
                        if case .supplements(_, let ids, let scheduled) = snooze.action,
                           scheduled.sameDay(as: day), date <= snooze.at { return ids }
                        return []
                    }
                    let ids = rows.map(\.planID).filter { !blocked.contains($0) }
                    if let spec = supplementSpec(routine, ids: ids, day: day, at: date, occurrences: rows,
                                                 id: "dose.\(routine.rawValue).\(day.wellnessDayKey).\(date.wallClockMinutes)", now: now) {
                        supplements.append(spec)
                    }
                }
            }
        }
        for snooze in snoozes {
            switch snooze.action {
            case .water:
                if let spec = waterSpec(at: snooze.at, id: snooze.id,
                                        total: waterTotals[snooze.at.wellnessDayKey, default: 0], now: now) {
                    water.append(spec)
                }
            case .supplements(let routine, let ids, let day):
                if let spec = supplementSpec(routine, ids: ids, day: day, at: snooze.at,
                                             occurrences: supplementOccurrences(on: day, doses: doses), id: snooze.id, now: now) {
                    supplements.append(spec)
                }
            }
        }
        let waterSorted = water.sorted { ($0.fireDate ?? .distantFuture) < ($1.fireDate ?? .distantFuture) }
        let supplementsSorted = supplements.sorted { ($0.fireDate ?? .distantFuture) < ($1.fireDate ?? .distantFuture) }
        return Array(waterSorted.prefix(24)) + Array(supplementsSorted.prefix(24))
    }

    private func waterSpec(at date: Date, id: String, total: Double, now: Date) -> NotificationSpec? {
        let rule = hydrationReminder
        guard date > now, rule.enabled, rule.isValid, date >= (rule.pausedUntil ?? .distantPast),
              !reminderSettings.muted.contains(.water), !reminderSettings.isQuiet(date.wallClockMinutes),
              !rule.stopAtGoal || total < waterSettings.goal else { return nil }
        return NotificationSpec(id: id, title: reminderSettings.privateText ? AppBrand.name : "Drink water",
                                body: message(rule.message, fallback: "Time for a drink of water."),
                                sound: rule.sound, timing: .date(date), action: .water,
                                actionDetail: reminderSettings.privateText ? nil : "Quick log \(waterSettings.unit.label(rule.presetMilliliters))")
    }

    private func supplementSpec(_ routine: SupplementRoutine, ids: [UUID], day: Date, at date: Date,
                                occurrences: [SupplementOccurrence], id: String, now: Date) -> NotificationSpec? {
        let rule = supplementReminders.rule(routine)
        guard rule.enabled, rule.isValid, date > now, date.sameDay(as: day),
              !reminderSettings.muted.contains(.supplements), !reminderSettings.isQuiet(date.wallClockMinutes) else { return nil }
        let remaining = occurrences.filter {
            ids.contains($0.planID) && $0.logged?.dose?.status != .taken && $0.logged?.dose?.status != .skipped
                && $0.logged?.dose?.status != .missed && $0.schedule.routine == routine && !$0.schedule.muteReminder
        }
        guard !remaining.isEmpty else { return nil }
        return NotificationSpec(id: id, title: reminderSettings.privateText ? AppBrand.name : "\(routine.rawValue) supplements",
                                body: message(rule.message, fallback: remaining.map { $0.schedule.title }.joined(separator: ", ")),
                                sound: rule.sound, timing: .date(date),
                                action: .supplements(routine: routine, ids: remaining.map(\.planID).sorted { $0.uuidString < $1.uuidString }, day: day.day))
    }

    private func message(_ custom: String, fallback: String) -> String {
        if reminderSettings.privateText { return "You have a scheduled reminder." }
        return custom.trimmed.isEmpty ? fallback : custom
    }

    func respondToWellnessReminder(
        _ action: WellnessReminderAction, response: String, identifier: String, now: Date = .now
    ) -> Bool {
        guard reminderSettings.enabled else { return false }
        let minutes: Int
        switch action {
        case .water:
            let rule = hydrationReminder
            guard rule.enabled, rule.isValid, !reminderSettings.muted.contains(.water) else { return false }
            if response == "record" {
                guard !all(WaterEntry.self).contains(where: { $0.notificationID == identifier }) else { return true }
                return saveWater(WaterEntry(date: now, milliliters: rule.presetMilliliters,
                                            vessel: "Reminder", notificationID: identifier))
            }
            minutes = rule.snoozeMinutes
        case .supplements(let routine, let ids, let day):
            let rule = supplementReminders.rule(routine)
            guard rule.enabled, rule.isValid, !reminderSettings.muted.contains(.supplements) else { return false }
            let rows = supplementOccurrences(on: day).filter {
                ids.contains($0.planID) && $0.schedule.routine == routine && !$0.schedule.muteReminder
                    && ($0.logged?.dose?.status == nil || $0.logged?.dose?.status == .pending)
            }
            if response == "record" { return recordSupplements(rows, status: .taken, takenAt: now.sameDay(as: day) ? now : nil) }
            guard !rows.isEmpty else { return false }
            minutes = rule.snoozeMinutes
        }
        guard response == "snooze" else { return false }
        let at = Date(timeIntervalSince1970: ceil(now.timeIntervalSince1970) + Double(minutes * 60))
        guard !reminderSettings.isQuiet(at.wallClockMinutes) else { return false }
        if case .supplements(_, _, let day) = action, !at.sameDay(as: day) { return false }
        var settings = preferences
        let id = identifier.hasPrefix("life.snooze.") ? String(identifier.dropFirst(5)) : "snooze.\(identifier)"
        settings.reminderSnoozes = (settings.reminderSnoozes ?? []).filter { $0.at > now && $0.id != id }
        settings.reminderSnoozes?.append(WellnessSnooze(id: id, action: action, at: at))
        return put(settings)
    }
}

struct HydrationReminderEditor: View {
    @Environment(LocalStore.self) private var store
    @Environment(ReminderDelivery.self) private var delivery
    @State var rule: HydrationReminder

    var body: some View {
        EditSheet(title: "Hydration reminders", valid: rule.isValid && (!rule.enabled || !rule.clocks.isEmpty)) {
            var prefs = store.preferences
            prefs.hydrationReminder = rule
            var global = store.reminderSettings
            if rule.enabled { global.enabled = true; global.muted.remove(.water) }
            prefs.reminders = global
            let saved = store.put(prefs)
            if saved && rule.enabled { requestWellnessPermission(delivery, store: store) }
            return saved
        } content: {
            WellnessReminderStatus(category: "sadhane.water")
            Toggle("Enable hydration reminders", isOn: $rule.enabled)
            Picker("Schedule", selection: $rule.intervals) {
                Text("Interval").tag(true)
                Text("Specific times").tag(false)
            }
            if rule.intervals {
                ClockField("Start", clock: $rule.start)
                ClockField("End", clock: $rule.end)
                Stepper("Every \(rule.everyMinutes) minutes", value: $rule.everyMinutes, in: 5...720, step: 5)
            } else {
                ForEach(rule.times.indices, id: \.self) { index in
                    HStack {
                        ClockField("Time \(index + 1)", clock: $rule.times[index])
                        Button("Remove time", systemImage: "minus.circle") { rule.times.remove(at: index) }.labelStyle(.iconOnly)
                    }
                }
                Button("Add time", systemImage: "plus") { rule.times.append(12 * 60) }
            }
            ReminderWeekdays(days: $rule.days)
            ReminderMessage(sound: $rule.sound, message: $rule.message, snooze: $rule.snoozeMinutes)
            TextField("Notification quick log (mL)", value: $rule.presetMilliliters, format: .number)
            Toggle("Stop once today's goal is reached", isOn: $rule.stopAtGoal)
            Toggle("Temporarily pause", isOn: Binding(
                get: { (rule.pausedUntil ?? .distantPast) > .now },
                set: { rule.pausedUntil = $0 ? .now.addingTimeInterval(3600) : nil }
            ))
            if let pause = rule.pausedUntil, pause > .now {
                DatePicker("Pause until", selection: Binding(get: { rule.pausedUntil ?? .now },
                                                            set: { rule.pausedUntil = $0 }), in: Date.now...)
            }
        }
    }
}

struct SupplementReminderEditor: View {
    @Environment(LocalStore.self) private var store
    @Environment(ReminderDelivery.self) private var delivery
    @State var rules: SupplementReminders

    var body: some View {
        EditSheet(title: "Supplement reminders", valid: rules.isValid) {
            var prefs = store.preferences
            prefs.supplementReminders = rules
            var global = store.reminderSettings
            let enabled = rules.morning.enabled || rules.afternoon.enabled
            if enabled { global.enabled = true; global.muted.remove(.supplements) }
            prefs.reminders = global
            let saved = store.put(prefs)
            if saved && enabled { requestWellnessPermission(delivery, store: store) }
            return saved
        } content: {
            WellnessReminderStatus(category: "sadhane.supplements")
            fields(.morning, rule: $rules.morning)
            fields(.afternoon, rule: $rules.afternoon)
        }
    }

    private func fields(_ routine: SupplementRoutine, rule: Binding<RoutineReminder>) -> some View {
        Section(routine.rawValue) {
            Toggle("Enable \(routine.rawValue.lowercased()) reminders", isOn: rule.enabled)
            ClockField("Time", clock: rule.clock)
            ReminderWeekdays(days: rule.days)
            ReminderMessage(sound: rule.sound, message: rule.message, snooze: rule.snoozeMinutes)
        }
    }
}

struct ClockField: View {
    var title: String
    @Binding var clock: Int

    init(_ title: String, clock: Binding<Int>) {
        self.title = title
        _clock = clock
    }

    var body: some View {
        DatePicker(title, selection: Binding(get: { Date.now.atClock(clock) }, set: { clock = $0.wallClockMinutes }),
                   displayedComponents: .hourAndMinute)
    }
}

struct ReminderWeekdays: View {
    @Binding var days: Set<Int>

    var body: some View {
        let calendar = Calendar.current
        HStack {
            ForEach(0..<7) { offset in
                let weekday = (calendar.firstWeekday - 1 + offset) % 7 + 1
                Toggle(calendar.veryShortWeekdaySymbols[weekday - 1], isOn: Binding(
                    get: { days.contains(weekday) },
                    set: { active in if active { days.insert(weekday) } else { days.remove(weekday) } }
                )).toggleStyle(.button)
                    .accessibilityLabel(calendar.weekdaySymbols[weekday - 1])
            }
        }
    }
}

private struct ReminderMessage: View {
    @Binding var sound: Bool
    @Binding var message: String
    @Binding var snooze: Int

    var body: some View {
        Toggle("Play notification sound", isOn: $sound)
        TextField("Custom message", text: $message)
        Stepper("Snooze for \(snooze) minutes", value: $snooze, in: 1...180)
    }
}

private struct WellnessReminderStatus: View {
    @Environment(LocalStore.self) private var store
    @Environment(ReminderDelivery.self) private var delivery
    var category: String
    @State private var dates: [Date] = []

    var body: some View {
        Section("Notification delivery") {
            if delivery.permission == .denied {
                Text("Allow Sadhane notifications in macOS System Settings.")
            } else if delivery.permission == .notDetermined {
                Text("Save with reminders enabled to request notification permission.")
            }
            if store.reminderSettings.privateText { Text("Reminder details are hidden by your privacy setting.") }
            if store.reminderSettings.quiet { Text("Your global quiet hours apply.") }
            if let next = dates.first,
               delivery.permission == .authorized || delivery.permission == .provisional {
                LabeledContent("Next reminder", value: next.formatted(date: .abbreviated, time: .shortened))
                if category == "sadhane.supplements" {
                    ForEach(Array(dates.dropFirst().prefix(4).enumerated()), id: \.offset) { _, date in
                        Text(date.formatted(date: .abbreviated, time: .shortened))
                    }
                }
            } else {
                Text("No upcoming reminders")
            }
        }.task {
            await delivery.refresh()
            while !Task.isCancelled {
                dates = await delivery.scheduledDates(for: category)
                do { try await Task.sleep(for: .seconds(15)) } catch { break }
            }
        }
    }
}

@MainActor
private func requestWellnessPermission(_ delivery: ReminderDelivery, store: LocalStore) {
    Task {
        do {
            if delivery.permission == .notDetermined { _ = try await delivery.requestPermission() }
            await delivery.reconcile(store.reminderPlan(), store: store)
        } catch {
            store.errorMessage = error.localizedDescription
        }
    }
}
