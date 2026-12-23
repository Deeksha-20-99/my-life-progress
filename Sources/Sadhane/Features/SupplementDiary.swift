import SwiftUI

struct SupplementDiary: View {
    @Environment(LocalStore.self) private var store
    @Binding var date: Date
    var appearance: BookAppearance
    @State private var editing: SupplementPlan?
    @State private var dose: SupplementOccurrence?
    @State private var reminders = false
    @State private var manage = false

    var body: some View {
        let rows = store.supplementOccurrences(on: date)
        let taken = rows.filter { $0.status == .taken }.count
        let prefs = store.supplementReminders
        let globallyEnabled = store.reminderSettings.enabled && !store.reminderSettings.muted.contains(.supplements)
        let active = globallyEnabled && (prefs.morning.enabled || prefs.afternoon.enabled)
        ViewThatFits(in: .horizontal) {
            HStack { actions(active: active); Spacer(); WellnessDatePicker(date: $date) }
            VStack(alignment: .leading) { actions(active: active); WellnessDatePicker(date: $date) }
        }.font(.body)
        if !rows.isEmpty {
            ProgressView(value: Double(taken), total: Double(rows.count)) {
                Text("\(taken) of \(rows.count) supplements taken").bold()
            }.tint(.pine)
        }
        ForEach(SupplementRoutine.allCases) { routine in
            routineSection(routine, rows: rows.filter { $0.schedule.routine == routine })
        }
        history
        .sheet(item: $editing) { SupplementPlanEditor(plan: $0) }
        .sheet(item: $dose) { DoseEditor(row: $0) }
        .sheet(isPresented: $manage) { ManageSupplements() }
        .sheet(isPresented: $reminders) { SupplementReminderEditor(rules: prefs) }
    }

    private func actions(active: Bool) -> some View {
        HStack {
            Button("Reminders · \(active ? "On" : "Off")", systemImage: active ? "bell.fill" : "bell.slash") {
                reminders = true
            }.buttonStyle(.bordered)
            Button("Add supplement", systemImage: "plus") {
                editing = SupplementPlan(schedule: SupplementSchedule(starts: date.day))
            }
            Button("Manage", systemImage: "list.bullet") { manage = true }
        }
    }

    private func routineSection(_ routine: SupplementRoutine, rows: [SupplementOccurrence]) -> some View {
        WellnessSection(heading: routine.heading, appearance: appearance) {
            if rows.isEmpty { Text("No supplements scheduled.").foregroundStyle(.secondary) }
            ForEach(rows) { row in
                HStack(alignment: .top, spacing: 10) {
                    Button(row.status == .taken ? "Mark pending" : "Mark taken",
                           systemImage: row.status == .taken ? "checkmark.square.fill" : "square") {
                        _ = store.recordSupplements([row], status: row.status == .taken ? .pending : .taken)
                    }.labelStyle(.iconOnly).help(row.status == .taken ? "Mark pending" : "Mark taken")
                    VStack(alignment: .leading, spacing: 3) {
                        Text(row.schedule.title).bold()
                        Text([row.schedule.brand, row.logged?.serving ?? row.schedule.amount, row.schedule.instructions]
                            .filter { !$0.trimmed.isEmpty }.joined(separator: " · ")).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        dose = row
                    } label: {
                        Text([row.status.rawValue, row.logged?.dose?.takenAt?.formatted(date: .omitted, time: .shortened)]
                            .compactMap { $0 }.joined(separator: " · "))
                    }
                    Button("Edit supplement", systemImage: "pencil") {
                        editing = store.get(SupplementPlan.self, row.planID)
                    }.labelStyle(.iconOnly)
                }.buttonStyle(.borderless)
            }
            if rows.contains(where: { $0.status == .pending || $0.status == .missed }) {
                Button("Complete \(routine.rawValue.lowercased()) routine", systemImage: "checkmark.circle") {
                    _ = store.recordSupplements(rows.filter { $0.status == .pending || $0.status == .missed }, status: .taken)
                }.buttonStyle(.bordered)
            }
        }
    }

    private var history: some View {
        let logs = store.all(FoodEntry.self).filter { $0.dose != nil }.sorted { $0.date > $1.date }
        return DisclosureGroup("Recorded supplement history") {
            if logs.isEmpty { Text("No supplement status changes recorded yet.").foregroundStyle(.secondary) }
            ForEach(logs) { log in
                HStack {
                    Text(log.diaryDate.formatted(date: .abbreviated, time: .shortened))
                    Text(log.title)
                    Spacer()
                    Text(log.dose?.status.rawValue ?? "")
                    Button("Show date") { date = log.diaryDate }
                }
            }
        }
    }
}

struct DoseEditor: View {
    @Environment(LocalStore.self) private var store
    var row: SupplementOccurrence
    @State private var status: DoseStatus
    @State private var time: Date

    init(row: SupplementOccurrence) {
        self.row = row
        _status = State(initialValue: row.status)
        _time = State(initialValue: row.logged?.dose?.takenAt ?? Date.now.movingTime(to: row.day))
    }

    var body: some View {
        EditSheet(title: row.schedule.title) {
            store.recordSupplements([row], status: status, takenAt: status == .taken ? time : nil)
        } content: {
            LabeledContent("Date", value: row.day.formatted(date: .abbreviated, time: .omitted))
            Picker("Status", selection: $status) { ForEach(DoseStatus.allCases) { Text($0.rawValue).tag($0) } }
            if status == .taken {
                DatePicker("Actual time taken", selection: $time, displayedComponents: .hourAndMinute)
            }
        }
    }
}

private struct ManageSupplements: View {
    @Environment(LocalStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var editing: SupplementPlan?

    var body: some View {
        let plans = store.all(SupplementPlan.self).filter { $0.deletedAt == nil }.sorted { $0.schedule.title < $1.schedule.title }
        VStack(alignment: .leading) {
            Text("Manage supplements").font(.title2.bold())
            List(plans) { plan in
                HStack {
                    Text(plan.schedule.title)
                    if plan.archivedAt != nil { Text("Archived").foregroundStyle(.secondary) }
                    Spacer()
                    Button(plan.archivedAt == nil ? "Archive" : "Unarchive") {
                        var updated = plan
                        updated.toggleArchive()
                        store.put(updated)
                    }
                    Button("Edit", systemImage: "pencil") { editing = plan }.labelStyle(.iconOnly)
                    DeleteButton(title: plan.schedule.title) {
                        var updated = plan
                        updated.deletedAt = .now
                        store.put(updated)
                    }
                }.buttonStyle(.borderless)
            }
            HStack {
                Button("Add supplement", systemImage: "plus") { editing = SupplementPlan() }
                Spacer()
                Button("Done") { dismiss() }
            }
        }
        .padding(18)
        .frame(width: 560, height: 420)
        .sheet(item: $editing) { SupplementPlanEditor(plan: $0) }
    }
}

private struct SupplementPlanEditor: View {
    @Environment(LocalStore.self) private var store
    @State var plan: SupplementPlan

    var body: some View {
        EditSheet(title: "Supplement", valid: plan.isValidRecord) {
            store.saveSupplement(plan)
        } content: {
            TextField("Name", text: $plan.schedule.title)
            TextField("Brand", text: $plan.schedule.brand)
            TextField("Dosage", value: $plan.schedule.dosage, format: .number)
            TextField("Dosage unit", text: $plan.schedule.unit)
            TextField("Quantity taken per dose", value: $plan.schedule.count, format: .number)
            TextField("Form", text: $plan.schedule.form, prompt: Text("Tablets, capsules, or scoops"))
            Picker("Routine", selection: $plan.schedule.routine) {
                ForEach(SupplementRoutine.allCases) { Text($0.rawValue).tag($0) }
            }
            Picker("Frequency", selection: $plan.schedule.frequency) {
                ForEach(SupplementFrequency.allCases) { Text($0.rawValue).tag($0) }
            }
            if plan.schedule.frequency == .weekdays { ReminderWeekdays(days: $plan.schedule.weekdays) }
            if plan.schedule.frequency == .interval {
                Stepper("Every \(plan.schedule.everyDays) days", value: $plan.schedule.everyDays, in: 1...365)
            }
            DatePicker("Starts", selection: $plan.schedule.starts, displayedComponents: .date)
            Toggle("Set end date", isOn: Binding(get: { plan.schedule.ends != nil },
                                                set: { plan.schedule.ends = $0 ? max(.now, plan.schedule.starts) : nil }))
            if plan.schedule.ends != nil {
                DatePicker("Ends", selection: Binding(get: { plan.schedule.ends ?? plan.schedule.starts },
                                                      set: { plan.schedule.ends = $0 }), displayedComponents: .date)
            }
            NotesField(title: "Instructions", text: $plan.schedule.instructions)
            Toggle("Mute this supplement's reminder", isOn: $plan.schedule.muteReminder)
            Toggle("Override routine reminder time", isOn: Binding(
                get: { plan.schedule.reminderClock != nil },
                set: { plan.schedule.reminderClock = $0 ? plan.schedule.routine.clock : nil }
            ))
            if plan.schedule.reminderClock != nil {
                ClockField("Reminder time", clock: Binding(get: { plan.schedule.reminderClock ?? plan.schedule.routine.clock },
                                                          set: { plan.schedule.reminderClock = $0 }))
            }
            DisclosureGroup("Nutrition per complete dose") {
                Text("Enter the nutrients for the full quantity taken. Leave unknown values blank.")
                NutrientFields(facts: $plan.schedule.facts)
            }
        }
    }
}
