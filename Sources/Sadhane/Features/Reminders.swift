import SwiftUI
import UserNotifications

enum ReminderCategory: String, Codable, CaseIterable, Identifiable {
    case water = "Water", meals = "Meals", supplements = "Supplements", habits = "Habits & routines"
    case tasks = "Tasks", deadlines = "Deadlines", study = "Study", journal = "Journal", custom = "Custom"
    var id: Self { self }

    var icon: String {
        switch self {
        case .water: "drop"
        case .meals: "fork.knife"
        case .supplements: "pills"
        case .habits: "repeat"
        case .tasks: "checklist"
        case .deadlines: "flag"
        case .study: "timer"
        case .journal: "book.closed"
        case .custom: "bell"
        }
    }
}

enum ReminderRepeat: String, Codable, CaseIterable, Identifiable {
    case once = "Once", daily = "Daily", weekdays = "Selected weekdays", interval = "Every few hours"
    var id: Self { self }
}

struct ReminderRule: PlannerRecord {
    static let kind = "reminder"
    var id = UUID()
    var title = ""
    var category: ReminderCategory = .custom
    var enabled = true
    var sound = true
    var repeatMode: ReminderRepeat = .daily
    var date = Date.now.atHour(9)
    var days: Set<Int> = [2, 3, 4, 5, 6]
    var everyHours = 2
    var throughHour = 18

    var isValidRecord: Bool {
        (0...23).contains(throughHour) && (1...23).contains(everyHours) && days.allSatisfy { (1...7).contains($0) }
    }
}

struct ReminderSettings: Codable, Equatable {
    var enabled = false
    var muted: Set<ReminderCategory> = []
    var quiet = false
    var quietFrom = 22 * 60
    var quietUntil = 7 * 60
    var privateText = true
    var useDueDates = true
    var leadMinutes = 30

    var isValid: Bool {
        (0...1439).contains(quietFrom) && (0...1439).contains(quietUntil) && (0...10_080).contains(leadMinutes)
    }

    func isQuiet(_ clock: Int) -> Bool {
        guard quiet, quietFrom != quietUntil else { return false }
        if quietFrom < quietUntil { return quietFrom <= clock && clock < quietUntil }
        return quietFrom <= clock || clock < quietUntil
    }
}

struct NotificationSpec: Equatable, Identifiable {
    enum Timing: Equatable {
        case date(Date)
        case clock(hour: Int, minute: Int, weekday: Int?)
    }

    var id: String
    var title: String
    var body: String
    var sound: Bool
    var timing: Timing
    var action: WellnessReminderAction?
    var actionDetail: String?
    var handbookAction: HandbookReminderAction?

    var fireDate: Date? {
        if case .date(let date) = timing { return date }
        return trigger().nextTriggerDate()
    }

    var fingerprint: String {
        let time: String
        switch timing {
        case .date(let date): time = String(date.timeIntervalSinceReferenceDate)
        case .clock(let hour, let minute, let weekday): time = "\(hour)-\(minute)-\(weekday ?? 0)"
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let encodedAction = action.flatMap { try? encoder.encode($0).base64EncodedString() } ?? ""
        let academic = handbookAction.flatMap { try? encoder.encode($0).base64EncodedString() } ?? ""
        return "\(academic)|\(time)|\(sound)|\(title.count):\(title)\(body)|\(encodedAction)|\(actionDetail ?? "")"
    }

    func trigger() -> UNCalendarNotificationTrigger {
        switch timing {
        case .date(let date):
            let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
            return UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        case .clock(let hour, let minute, let weekday):
            var components = DateComponents(hour: hour, minute: minute, second: 0)
            components.weekday = weekday
            return UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        }
    }
}

extension Date {
    var wallClockMinutes: Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: self)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    func atClock(_ minutes: Int) -> Date {
        Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day) ?? day
    }
}

func reminderSpecs(_ rule: ReminderRule, settings: ReminderSettings, now: Date = .now) -> [NotificationSpec] {
    guard rule.enabled && !settings.muted.contains(rule.category) else { return [] }
    let title = settings.privateText ? AppBrand.name : rule.title
    let body = settings.privateText ? "You have a scheduled reminder." : rule.category.rawValue
    let clock = rule.date.wallClockMinutes

    func repeating(_ at: Int, weekday: Int? = nil) -> NotificationSpec? {
        guard !settings.isQuiet(at) else { return nil }
        return NotificationSpec(id: "rule.\(rule.id).\(weekday ?? 0).\(at)", title: title, body: body, sound: rule.sound,
                                timing: .clock(hour: at / 60, minute: at % 60, weekday: weekday))
    }

    switch rule.repeatMode {
    case .once:
        guard rule.date > now, !settings.isQuiet(clock) else { return [] }
        return [NotificationSpec(id: "rule.\(rule.id)", title: title, body: body, sound: rule.sound, timing: .date(rule.date))]
    case .daily:
        return repeating(clock).map { [$0] } ?? []
    case .weekdays:
        return rule.days.filter { (1...7).contains($0) }.sorted().compactMap { repeating(clock, weekday: $0) }
    case .interval:
        let end = min(23 * 60 + 59, rule.throughHour * 60 + clock % 60)
        guard clock <= end else { return [] }
        return stride(from: clock, through: end, by: max(1, rule.everyHours) * 60).compactMap { repeating($0) }
    }
}

@MainActor @Observable
final class ReminderDelivery {
    static let shared = ReminderDelivery()
    var permission: UNAuthorizationStatus = .notDetermined
    private var revision = 0

    var available: Bool { Bundle.main.bundleIdentifier != nil }

    func refresh() async {
        guard available else { return }
        permission = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    func scheduledDates(for category: String) async -> [Date] {
        guard available, permission == .authorized || permission == .provisional else { return [] }
        return await UNUserNotificationCenter.current().pendingNotificationRequests()
            .filter { $0.content.categoryIdentifier == category }
            .compactMap { ($0.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() }
            .sorted()
    }

    func requestPermission() async throws -> Bool {
        guard available else { return false }
        let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        await refresh()
        return granted
    }

    func reconcile(_ specs: [NotificationSpec], store: LocalStore) async {
        guard available else { return }
        revision += 1
        let generation = revision
        await refresh()
        guard generation == revision, !Task.isCancelled else { return }
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        guard generation == revision, !Task.isCancelled else { return }
        let authorized = permission == .authorized || permission == .provisional
        let desired = Dictionary(uniqueKeysWithValues: (authorized ? specs : []).map { ("life.\($0.id)", $0) })
        let managed = pending.filter { $0.identifier.hasPrefix("life.") }
        let removals = managed.filter { desired[$0.identifier] == nil }.map(\.identifier)
        center.removePendingNotificationRequests(withIdentifiers: removals)
        let existing = Dictionary(uniqueKeysWithValues: managed.map { ($0.identifier, $0.content.userInfo["fingerprint"] as? String) })
        for (id, spec) in desired.sorted(by: { $0.key < $1.key }) {
            guard generation == revision, !Task.isCancelled else { return }
            if existing[id] ?? nil == spec.fingerprint { continue }
            let content = UNMutableNotificationContent()
            content.title = spec.title
            content.body = spec.body
            content.subtitle = spec.actionDetail ?? ""
            content.sound = spec.sound ? .default : nil
            content.userInfo = ["fingerprint": spec.fingerprint]
            if let action = spec.action, let payload = try? JSONEncoder().encode(action) {
                content.categoryIdentifier = action.category
                content.userInfo["wellnessAction"] = payload
            } else if let action = spec.handbookAction, let payload = try? JSONEncoder().encode(action) {
                content.categoryIdentifier = action.category
                content.userInfo["handbookAction"] = payload
            }
            do {
                try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: spec.trigger()))
            } catch {
                guard generation == revision, !Task.isCancelled else { return }
                store.errorMessage = "Couldn't schedule a reminder. \(error.localizedDescription)"
            }
        }
    }
}

extension LocalStore {
    var reminderSettings: ReminderSettings { preferences.reminders ?? ReminderSettings() }

    func reminderPlan(now: Date = .now) -> [NotificationSpec] {
        let settings = reminderSettings
        guard settings.enabled else { return [] }
        let specialized = Set<ReminderCategory>([
            hydrationReminder.enabled ? .water : nil,
            (supplementReminders.morning.enabled || supplementReminders.afternoon.enabled) ? .supplements : nil
        ].compactMap { $0 })
        var specs = all(ReminderRule.self).filter { !specialized.contains($0.category) }
            .flatMap { reminderSpecs($0, settings: settings, now: now) }
        specs.append(contentsOf: wellnessNotificationSpecs(now: now))

        func add(_ id: String, title: String, date: Date, category: ReminderCategory, lead: Bool = true) {
            guard !settings.muted.contains(category), date > now else { return }
            let earlier = date.addingTimeInterval(Double(-settings.leadMinutes) * 60)
            let notify = lead ? earlier : date
            guard notify > now, !settings.isQuiet(notify.wallClockMinutes) else { return }
            specs.append(NotificationSpec(
                id: id, title: settings.privateText ? AppBrand.name : title,
                body: settings.privateText ? "You have a scheduled reminder." : category.rawValue,
                sound: true, timing: .date(notify)
            ))
        }

        specs.append(contentsOf: handbookNotificationSpecs(now: now))
        if settings.useDueDates {
            for task in all(WorkTask.self) where !task.completed && task.muteReminder != true {
                if let due = task.due { add("task.\(task.id)", title: task.title, date: due, category: .tasks) }
            }
            for item in all(ResearchItem.self) where item.status != .done && item.muteReminder != true
                && item.academic?.archived != true && item.academic?.deadline?.alerts.isEmpty != false && !duplicateDeadline(item) {
                if let due = item.due { add("research.\(item.id)", title: item.title, date: due, category: .deadlines) }
            }
            for project in all(ResearchProject.self) where project.status != .done && project.notebookStage != .archived {
                if let due = project.due { add("project.\(project.id)", title: project.title, date: due.atHour(9), category: .deadlines) }
            }
            let ahead = DateInterval(start: now, end: now.day.adding(.day, 15))
            for event in occurrences(in: ahead) where !event.block.completed {
                switch event.block.category {
                case .deadline: add("event.\(event.id)", title: event.block.title, date: event.start, category: .deadlines)
                case .study: add("event.\(event.id)", title: event.block.title, date: event.start, category: .study)
                default: break
                }
            }
            for item in foodEntries(in: ahead) where item.planned != nil && item.actual == nil && item.muteReminder != true {
                add("meal.\(item.id)", title: item.title, date: item.date,
                    category: item.meal == .supplement ? .supplements : .meals, lead: false)
            }
        }
        if let end = focusState.end {
            add("focus", title: "\(focusState.phase.rawValue) complete", date: end, category: .study, lead: false)
        }
        return specs.sorted { $0.id < $1.id }
    }
}

struct RemindersView: View {
    @Environment(LocalStore.self) private var store
    @Environment(ReminderDelivery.self) private var delivery
    @State private var editing: ReminderRule?
    @State private var configuring = false

    var body: some View {
        let settings = store.reminderSettings
        let rules = store.all(ReminderRule.self).sorted { $0.title < $1.title }
        ModulePage(title: "Reminders", subtitle: "Schedule local notifications for your plans and routines.") {
            Surface(title: "Delivery", icon: "bell") {
                Toggle("Enable reminders", isOn: Binding(
                    get: { settings.enabled },
                    set: { enabled in
                        if enabled { enableNotifications() }
                        else { store.updatePreferences { $0.reminders = disabled(settings) } }
                    }
                ))
                Text(permissionText).foregroundStyle(.secondary)
                Button("Notification preferences", systemImage: "slider.horizontal.3") { configuring = true }
            }
            Surface(title: "Schedules", icon: "clock") {
                if rules.isEmpty { EmptyLine("Add a reminder for water, meals, a habit, or any other routine.") }
                ForEach(rules) { item in
                    HStack {
                        Image(systemName: item.category.icon).foregroundStyle(Color.pine).frame(width: 25)
                        VStack(alignment: .leading) {
                            Text(item.title).font(.headline)
                            Text(summary(item, settings: settings)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("Enabled", isOn: Binding(
                            get: { item.enabled },
                            set: { value in var update = item; update.enabled = value; store.put(update) }
                        )).labelsHidden().accessibilityLabel("Enable \(item.title)")
                        Button("Edit reminder", systemImage: "pencil") { editing = item }.buttonStyle(.borderless).labelStyle(.iconOnly)
                        DeleteButton(title: item.title) { store.remove(item) }
                    }
                }
                Button("New reminder", systemImage: "plus") { editing = ReminderRule() }
            }
            Surface(title: "Upcoming notifications", icon: "calendar.badge.clock") {
                let upcoming = store.reminderPlan().compactMap { spec in spec.trigger().nextTriggerDate().map { ($0, spec) } }
                    .sorted { $0.0 < $1.0 }
                if upcoming.isEmpty { EmptyLine("No notifications are scheduled.") }
                ForEach(Array(upcoming.prefix(10)), id: \.1.id) { date, spec in
                    HStack {
                        Text(spec.title)
                        Spacer()
                        Text(date.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .toolbar {
            Button("New reminder", systemImage: "plus") { editing = ReminderRule() }.keyboardShortcut("n", modifiers: .command)
        }
        .sheet(item: $editing) { ReminderEditor(rule: $0) }
        .sheet(isPresented: $configuring) { ReminderSettingsEditor(settings: settings) }
        .task { await delivery.refresh() }
    }

    private var permissionText: String {
        switch delivery.permission {
        case .authorized, .provisional: "macOS allows notifications for \(AppBrand.name)."
        case .denied: "Allow \(AppBrand.name) in System Settings → Notifications to receive alerts."
        case .notDetermined: "Enable reminders to ask macOS for notification permission."
        @unknown default: "Check notification permission in System Settings."
        }
    }

    private func summary(_ rule: ReminderRule, settings: ReminderSettings) -> String {
        let time = rule.date.formatted(date: rule.repeatMode == .once ? .abbreviated : .omitted, time: .shortened)
        let state = settings.muted.contains(rule.category) ? "Category muted" : rule.repeatMode.rawValue
        return "\(rule.category.rawValue) · \(state) · \(time)"
    }

    private func disabled(_ settings: ReminderSettings) -> ReminderSettings {
        var changed = settings
        changed.enabled = false
        return changed
    }

    private func enableNotifications() {
        Task {
            do {
                let allowed = try await delivery.requestPermission()
                if allowed {
                    var settings = store.reminderSettings
                    settings.enabled = true
                    store.updatePreferences { $0.reminders = settings }
                } else {
                    store.errorMessage = "Notifications are disabled for \(AppBrand.name) in macOS System Settings."
                }
            } catch {
                store.errorMessage = error.localizedDescription
            }
        }
    }
}

private struct ReminderEditor: View {
    @Environment(LocalStore.self) private var store
    @State var rule: ReminderRule

    var body: some View {
        EditSheet(title: "Reminder", valid: !rule.title.trimmed.isEmpty
                  && (rule.repeatMode != .weekdays || !rule.days.isEmpty)
                  && (rule.repeatMode != .interval || ((1...23).contains(rule.everyHours) && (0...23).contains(rule.throughHour)
                                                       && rule.throughHour >= rule.date.wallClockMinutes / 60))
                  && (rule.repeatMode != .once || rule.date > .now)) {
            store.put(rule)
        } content: {
            TextField("Title", text: $rule.title)
            Picker("Category", selection: $rule.category) {
                ForEach(ReminderCategory.allCases) { Text($0.rawValue).tag($0) }
            }
            Picker("Schedule", selection: $rule.repeatMode) {
                ForEach(ReminderRepeat.allCases) { Text($0.rawValue).tag($0) }
            }
            DatePicker("Time", selection: $rule.date, displayedComponents: rule.repeatMode == .once ? [.date, .hourAndMinute] : .hourAndMinute)
            if rule.repeatMode == .weekdays { WeekdayPicker(days: $rule.days) }
            if rule.repeatMode == .interval {
                TextField("Repeat every (hours)", value: $rule.everyHours, format: .number)
                TextField("Last hour (0–23)", value: $rule.throughHour, format: .number)
            }
            Toggle("Enabled", isOn: $rule.enabled)
            Toggle("Play sound", isOn: $rule.sound)
        }
    }
}

struct ReminderSettingsEditor: View {
    @Environment(LocalStore.self) private var store
    @State var settings: ReminderSettings

    var body: some View {
        EditSheet(title: "Notification preferences", valid: (0...10_080).contains(settings.leadMinutes)) {
            var preferences = store.preferences
            preferences.reminders = settings
            return store.put(preferences)
        } content: {
            Toggle("Hide reminder details in notifications", isOn: $settings.privateText)
            Toggle("Automatically remind me about scheduled items", isOn: $settings.useDueDates)
            TextField("Deadline lead time (minutes)", value: $settings.leadMinutes, format: .number)
            Section("Quiet hours") {
                Toggle("Skip alerts during quiet hours", isOn: $settings.quiet)
                if settings.quiet {
                    DatePicker("From", selection: quietBinding(\.quietFrom), displayedComponents: .hourAndMinute)
                    DatePicker("Until", selection: quietBinding(\.quietUntil), displayedComponents: .hourAndMinute)
                }
            }
            Section("Categories") {
                ForEach(ReminderCategory.allCases) { category in
                    Toggle(category.rawValue, isOn: Binding(
                        get: { !settings.muted.contains(category) },
                        set: { value in if value { settings.muted.remove(category) } else { settings.muted.insert(category) } }
                    ))
                }
            }
        }
    }

    private func quietBinding(_ keyPath: WritableKeyPath<ReminderSettings, Int>) -> Binding<Date> {
        Binding(
            get: { Date.now.atClock(settings[keyPath: keyPath]) },
            set: { settings[keyPath: keyPath] = $0.wallClockMinutes }
        )
    }
}
