import SwiftUI
import UserNotifications

enum HandbookReminderAction: Codable, Equatable {
    case habit(id: UUID, day: Date, rule: UUID?, manual: Bool)
    case deadline(id: UUID, rule: UUID)
    var category: String {
        switch self {
        case .habit(_, _, _, true): "sadhane.habit"
        case .habit: "sadhane.habit.linked"
        case .deadline: "sadhane.deadline"
        }
    }
}

struct HandbookSnooze: Codable, Equatable {
    var id: String
    var action: HandbookReminderAction
    var at: Date
}

extension Habit {
    var alertRules: [HabitAlertRule] {
        reminders ?? reminder.map { [HabitAlertRule(id: id, clock: $0.clock, sound: $0.sound)] } ?? []
    }
}

extension LocalStore {
    func handbookNotificationSpecs(now: Date = .now) -> [NotificationSpec] {
        let preferences = reminderSettings
        guard preferences.enabled else { return [] }
        let history = habitHistory
        let calendar = Calendar.current
        let days = DateInterval(start: now.day, end: now.day.adding(.day, 14)).days
        let snoozes = (self.preferences.handbookSnoozes ?? []).filter { $0.at > now }
        var result: [NotificationSpec] = []

        func append(_ id: String, title: String, message: String, sound: Bool, date: Date, action: HandbookReminderAction) {
            guard date > now, !preferences.isQuiet(date.wallClockMinutes) else { return }
            result.append(NotificationSpec(id: id, title: preferences.privateText ? AppBrand.name : title,
                                           body: preferences.privateText ? "You have a scheduled reminder." : message,
                                           sound: sound, timing: .date(date), handbookAction: action))
        }

        if !preferences.muted.contains(.habits) {
            for habit in all(Habit.self) where habit.deletedAt == nil && habit.archivedAt == nil && habit.pausedAt == nil {
                let rules = habit.alertRules.filter(\.enabled).sorted { $0.id.uuidString < $1.id.uuidString }
                guard !rules.isEmpty else { continue }
                for day in days where habit.scheduled(on: day) {
                    let status = history.status(habit, on: day, today: now)
                    guard status != .complete && status != .skipped else { continue }
                    let weekday = calendar.component(.weekday, from: day)
                    var times: Set<Date> = []
                    for rule in rules where (0..<1440).contains(rule.clock) && rule.days.contains(weekday) {
                        let date = day.atClock(rule.clock)
                        let action = HandbookReminderAction.habit(id: habit.id, day: day,
                                                                 rule: rule.id, manual: habit.tracking(on: day).link == nil)
                        guard date >= (habit.reminderPausedUntil ?? .distantPast), times.insert(date).inserted,
                              !snoozes.contains(where: { $0.action == action && date <= $0.at }) else { continue }
                        append("habit.\(habit.id).\(day.wellnessDayKey).\(date.wallClockMinutes)", title: habit.title,
                               message: rule.message.trimmed.isEmpty ? "Habit reminder" : rule.message,
                               sound: rule.sound, date: date, action: action)
                    }
                }
            }
        }
        if !preferences.muted.contains(.deadlines) {
            for item in all(ResearchItem.self) where item.status != .done && item.muteReminder != true && item.academic?.archived != true {
                guard let settings = item.academic?.deadline else { continue }
                var times: Set<Date> = []
                for rule in settings.alerts.sorted(by: { $0.id.uuidString < $1.id.uuidString }) {
                    let action = HandbookReminderAction.deadline(id: item.id, rule: rule.id)
                    guard times.insert(rule.date).inserted,
                          !snoozes.contains(where: { $0.action == action && rule.date <= $0.at }) else { continue }
                    append("academic.deadline.\(item.id).\(rule.id)", title: item.title,
                           message: rule.message.trimmed.isEmpty ? "Paper deadline" : rule.message,
                           sound: rule.sound, date: rule.date, action: action)
                }
            }
        }
        for snooze in snoozes {
            switch snooze.action {
            case .habit(let id, let day, let ruleID, _):
                guard !preferences.muted.contains(.habits), let habit = get(Habit.self, id), habit.scheduled(on: day),
                      let rule = habit.alertRules.first(where: { $0.id == ruleID && $0.enabled }),
                      snooze.at >= (habit.reminderPausedUntil ?? .distantPast),
                      history.status(habit, on: day, today: now) != .complete,
                      history.status(habit, on: day, today: now) != .skipped else { continue }
                append(snooze.id, title: habit.title, message: rule.message.isEmpty ? "Habit reminder" : rule.message,
                       sound: rule.sound, date: snooze.at, action: snooze.action)
            case .deadline(let id, let ruleID):
                guard !preferences.muted.contains(.deadlines), let item = get(ResearchItem.self, id), item.status != .done,
                      item.muteReminder != true, item.academic?.archived != true,
                      let rule = item.academic?.deadline?.alerts.first(where: { $0.id == ruleID }) else { continue }
                append(snooze.id, title: item.title, message: rule.message.isEmpty ? "Paper deadline" : rule.message,
                       sound: rule.sound, date: snooze.at, action: snooze.action)
            }
        }
        let ordered = result.sorted { ($0.fireDate ?? .distantFuture) < ($1.fireDate ?? .distantFuture) }
        let habits = ordered.filter { $0.handbookAction?.category != "sadhane.deadline" }
        let deadlines = ordered.filter { $0.handbookAction?.category == "sadhane.deadline" }
        return Array(habits.prefix(24)) + Array(deadlines.prefix(24))
    }

    @discardableResult
    func respondToHandbookReminder(_ action: HandbookReminderAction, response: String, id: String, now: Date = .now) -> Bool {
        guard reminderSettings.enabled else { return false }
        let snooze: Int
        switch action {
        case .habit(let habitID, let day, let ruleID, let manual):
            guard !reminderSettings.muted.contains(.habits), let habit = get(Habit.self, habitID),
                  habit.scheduled(on: day), let rule = habit.alertRules.first(where: { $0.id == ruleID && $0.enabled }) else { return false }
            let history = habitHistory
            let status = history.status(habit, on: day, today: now)
            if status == .complete { return true }
            guard status != .skipped else { return false }
            if response == "record", manual, habit.tracking(on: day).link == nil {
                var log = history.log(habit, on: day) ?? HabitLog(habitID: habit.id, day: day.day)
                log.amount = habit.tracking(on: day).goal
                log.override = nil
                return saveHabitLog(log)
            }
            snooze = rule.snooze
        case .deadline(let deadlineID, let ruleID):
            guard !reminderSettings.muted.contains(.deadlines), let deadline = get(ResearchItem.self, deadlineID),
                  deadline.status != .done, deadline.muteReminder != true,
                  let rule = deadline.academic?.deadline?.alerts.first(where: { $0.id == ruleID }) else { return false }
            snooze = rule.snooze
        }
        guard response == "snooze" else { return false }
        let date = now.addingTimeInterval(Double(max(1, snooze) * 60))
        guard !reminderSettings.isQuiet(date.wallClockMinutes) else { return false }
        var prefs = preferences
        let identity = id.hasPrefix("life.snooze.handbook.") ? String(id.dropFirst(5)) : "snooze.handbook.\(id)"
        var list = (prefs.handbookSnoozes ?? []).filter { $0.at > now && $0.id != identity }
        list.append(HandbookSnooze(id: identity, action: action, at: date))
        prefs.handbookSnoozes = list
        return put(prefs)
    }
}

struct HabitReminderPanel: View {
    @Environment(LocalStore.self) private var store
    @Environment(ReminderDelivery.self) private var delivery
    @Environment(\.dismiss) private var dismiss
    var habits: [Habit]
    @State private var habit: Habit?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Habit reminders").font(.title2.bold())
            AcademicUpcoming(categories: ["sadhane.habit", "sadhane.habit.linked"])
            List(habits) { value in
                Button("\(value.title) · \(store.get(Habit.self, value.id)?.alertRules.filter(\.enabled).count ?? 0) enabled") {
                    habit = store.get(Habit.self, value.id)
                }.buttonStyle(.plain)
            }
            HStack { Spacer(); Button("Done") { dismiss() } }
        }.padding(18).frame(width: 540, height: 410)
            .sheet(item: $habit) { HabitReminderEditor(habit: $0) }
    }
}

private struct HabitReminderEditor: View {
    @Environment(LocalStore.self) private var store
    @Environment(ReminderDelivery.self) private var delivery
    var habit: Habit
    @State private var rules: [HabitAlertRule]
    @State private var paused: Date?

    init(habit: Habit) {
        self.habit = habit
        _rules = State(initialValue: habit.alertRules)
        _paused = State(initialValue: habit.reminderPausedUntil)
    }

    var body: some View {
        EditSheet(title: "\(habit.title) reminders") {
            var revised = store.get(Habit.self, habit.id) ?? habit
            revised.reminders = rules
            revised.reminderPausedUntil = paused
            var prefs = store.preferences
            var global = store.reminderSettings
            if rules.contains(where: \.enabled) { global.enabled = true; global.muted.remove(.habits) }
            prefs.reminders = global
            let saved = store.putTogether([revised, prefs])
            if saved && global.enabled { updateAcademicPermission(delivery, store: store) }
            return saved
        } content: {
            OptionalDateField(title: "Pause reminders until", date: $paused, includesTime: true)
            ForEach($rules) { $rule in
                Section {
                    Toggle("Enabled", isOn: $rule.enabled)
                    ClockField("Reminder time", clock: $rule.clock)
                    ReminderWeekdays(days: $rule.days)
                    Toggle("Play sound", isOn: $rule.sound)
                    TextField("Custom message", text: $rule.message)
                    Stepper("Snooze \(rule.snooze) min", value: $rule.snooze, in: 1...180)
                    DeleteButton(title: "reminder") { rules.removeAll { $0.id == rule.id } }
                }
            }
            Button("Add reminder", systemImage: "plus") { rules.append(HabitAlertRule(clock: habit.routine.hour * 60)) }
        }
    }
}

struct DeadlineAlertFields: View {
    @Environment(LocalStore.self) private var store
    @Environment(ReminderDelivery.self) private var delivery
    @Binding var alerts: [AcademicAlert]
    var zone: TimeZone
    var deadline: Date?
    @Binding var muted: Bool

    var body: some View {
        DisclosureGroup("Reminders") {
            Toggle("Mute this deadline", isOn: $muted)
            ForEach($alerts) { $alert in
                DatePicker("Reminder date and time", selection: $alert.date).environment(\.timeZone, zone)
                TextField("Message", text: $alert.message)
                Toggle("Play sound", isOn: $alert.sound)
                Stepper("Snooze \(alert.snooze) min", value: $alert.snooze, in: 1...180)
                DeleteButton(title: "reminder") { alerts.removeAll { $0.id == alert.id } }
            }
            Button("Add reminder", systemImage: "bell.badge") {
                alerts.append(AcademicAlert(date: deadline.map { $0.addingTimeInterval(-3600) } ?? .now.addingTimeInterval(3600)))
                var prefs = store.preferences
                var global = store.reminderSettings
                global.enabled = true
                global.muted.remove(.deadlines)
                prefs.reminders = global
                if store.put(prefs) { updateAcademicPermission(delivery, store: store) }
            }
        }
    }
}

struct AcademicReminderPanel: View {
    @Environment(LocalStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var item: ResearchItem?

    var body: some View {
        VStack(alignment: .leading) {
            Text("Paper deadline reminders").font(.title2.bold())
            AcademicUpcoming(categories: ["sadhane.deadline"])
            List(store.all(ResearchItem.self).filter { [.submission, .conference].contains($0.kind) }) { value in
                Button(value.title, systemImage: "bell") { item = value }.buttonStyle(.plain)
            }
            HStack { Spacer(); Button("Done") { dismiss() } }
        }.padding(18).frame(width: 540, height: 410)
            .sheet(item: $item) { AcademicRecordEditor(item: $0) }
    }
}

private struct AcademicUpcoming: View {
    @Environment(ReminderDelivery.self) private var delivery
    var categories: [String]
    @State private var dates: [Date] = []

    var body: some View {
        VStack(alignment: .leading) {
            if delivery.permission == .denied { Text("Allow Sadhane notifications in macOS System Settings.") }
            else if dates.isEmpty { Text("No upcoming notifications.") }
            else {
                Text("Upcoming").bold()
                ForEach(Array(dates.prefix(5).enumerated()), id: \.offset) { _, date in
                    Text(date.formatted(date: .abbreviated, time: .shortened))
                }
            }
        }.task {
            await delivery.refresh()
            while !Task.isCancelled {
                var scheduled: [Date] = []
                for category in categories { scheduled += await delivery.scheduledDates(for: category) }
                dates = scheduled.sorted()
                do { try await Task.sleep(for: .seconds(15)) } catch { break }
            }
        }
    }
}

@MainActor
private func updateAcademicPermission(_ delivery: ReminderDelivery, store: LocalStore) {
    Task {
        do {
            await delivery.refresh()
            if delivery.permission == .notDetermined { _ = try await delivery.requestPermission() }
            await delivery.reconcile(store.reminderPlan(), store: store)
        } catch { store.errorMessage = error.localizedDescription }
    }
}
