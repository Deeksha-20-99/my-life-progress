import Charts
import SwiftUI

enum HabitTab: String, CaseIterable, Identifiable {
    case tracker = "Habit Tracker", routines = "My Routines", details = "Habit Details"
    var id: Self { self }
}

struct HabitAlertRule: Codable, Equatable, Identifiable {
    var id = UUID()
    var clock = 480
    var enabled = true
    var days = Set(1...7)
    var sound = true
    var message = ""
    var snooze = 15
}

struct HabitsView: View {
    @Environment(LocalStore.self) private var store
    @State private var view = HabitTab.tracker
    @State private var date = Date.now
    @State private var scale = CalendarScale.week
    @State private var detailScale = CalendarScale.month
    @State private var selection: UUID?
    @State private var query = ""
    @State private var archived = false
    @State private var collapsed: Set<String> = []
    @State private var edit: Habit?
    @State private var log: HabitLog?
    @State private var routine: HabitRoutine?
    @State private var appearance = false
    @State private var reminders = false

    private let matrixHeading = BookHeading(id: "habits.matrix", title: "Tracking matrix", color: BookColor(0xCBE5FA))
    private let todayHeading = BookHeading(id: "habits.today", title: "Today's habits", color: BookColor(0xD4EDC3))
    private let historyHeading = BookHeading(id: "habits.history", title: "Habit history", color: BookColor(0xE5D6FA))
    private var style: BookAppearance {
        store.preferences.habitAppearance ?? BookAppearance(paper: BookColor(0xFFFCF5))
    }
    private var records: [Habit] {
        store.all(Habit.self).filter {
            (archived || ($0.archivedAt == nil && $0.deletedAt == nil))
                && "\($0.title) \($0.category) \($0.description ?? "")".matches(query)
        }.sorted { ($0.routineOrder ?? Int.max, $0.title, $0.id.uuidString) < ($1.routineOrder ?? Int.max, $1.title, $1.id.uuidString) }
    }
    private var customRoutines: [HabitRoutine] { store.all(HabitRoutine.self).sorted { $0.title < $1.title } }

    var body: some View {
        let history = store.habitHistory
        WellnessPage(title: "Habits & Routines", appearance: style) {
            Button("Reminders", systemImage: "bell") { reminders = true }.font(.body)
        } content: {
            Picker("Habits workspace", selection: $view) {
                ForEach(HabitTab.allCases) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 470).font(.body)
            HStack {
                TextField("Search habits and categories", text: $query).textFieldStyle(.roundedBorder)
                Toggle("Show archived", isOn: $archived)
            }
            switch view {
            case .tracker: tracker(history)
            case .routines: routines(history)
            case .details: details(history)
            }
        }
        .toolbar {
            Button("New habit", systemImage: "plus") { edit = Habit() }.keyboardShortcut("n", modifiers: .command)
            Button("Habit appearance", systemImage: "paintpalette") { appearance = true }
        }
        .sheet(item: $edit) { HabitEditor(habit: $0) }
        .sheet(item: $log) { value in
            if let habit = store.get(Habit.self, value.habitID) { HabitLogEditor(habit: habit, log: value) }
        }
        .sheet(item: $routine) { RoutineEditor(routine: $0) }
        .sheet(isPresented: $appearance) {
            ModuleAppearanceEditor(title: "Habit appearance", appearance: style,
                                   headings: [matrixHeading, todayHeading, historyHeading] + Routine.allCases.map { heading($0) }) {
                var prefs = store.preferences
                prefs.habitAppearance = $0
                return store.put(prefs)
            }
        }
        .sheet(isPresented: $reminders) { HabitReminderPanel(habits: records) }
    }

    @ViewBuilder private func tracker(_ history: HabitHistory) -> some View {
        WellnessSection(heading: matrixHeading, appearance: style) {
            periodBar(scale: $scale, options: [.week, .month])
            matrix(records, days: scale.interval(around: date).days, history: history)
            legend
            let week = history.totals(records, days: CalendarScale.week.interval(around: date).days)
            let month = history.totals(records, days: CalendarScale.month.interval(around: date).days)
            Text("Week \(percent(week)) · Month \(percent(month))")
        }
        WellnessSection(heading: todayHeading, appearance: style) {
            let current = records.filter { $0.scheduled(on: .now) }
            Text(percent(history.totals(current, days: [.now]))).bold()
            if current.isEmpty { Text("No habits scheduled today.").foregroundStyle(.secondary) }
            ForEach(current) { row($0, day: .now, history: history) }
        }
    }

    private func periodBar(scale: Binding<CalendarScale>, options: [CalendarScale]) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack { periodNavigation(scale); periodPicker(scale, options) }
            VStack(alignment: .leading) { periodNavigation(scale); periodPicker(scale, options) }
        }.font(.body)
    }

    private func periodNavigation(_ scale: Binding<CalendarScale>) -> some View {
        HStack {
            Button("Previous period", systemImage: "chevron.left") { movePeriod(scale.wrappedValue, by: -1) }.labelStyle(.iconOnly)
            DatePicker("Selected date", selection: $date, displayedComponents: .date).labelsHidden()
            Button("Next period", systemImage: "chevron.right") { movePeriod(scale.wrappedValue, by: 1) }.labelStyle(.iconOnly)
            Button("Today") { date = .now }
        }
    }

    private func periodPicker(_ scale: Binding<CalendarScale>, _ options: [CalendarScale]) -> some View {
        Picker("Period", selection: scale) {
            ForEach(options) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.segmented).labelsHidden().fixedSize()
    }

    private func movePeriod(_ scale: CalendarScale, by step: Int) {
        switch scale {
        case .day: date = date.adding(.day, step)
        case .week: date = date.adding(.day, step * 7)
        case .month: date = date.adding(.month, step)
        case .year: date = date.adding(.year, step)
        }
    }

    private func matrix(_ habits: [Habit], days: [Date], history: HabitHistory) -> some View {
        ScrollView(.horizontal) {
            Grid(alignment: .leading, horizontalSpacing: 6, verticalSpacing: 7) {
                GridRow {
                    Text("Habit").bold().frame(width: 132, alignment: .leading)
                    ForEach(days, id: \.self) { day in
                        Text(day.formatted(.dateTime.day())).monospacedDigit()
                            .frame(width: 24, height: 24)
                            .background(day.sameDay(as: .now) ? BookColor(0xFFF0A8).color : .clear, in: Circle())
                    }
                }
                ForEach(habits) { habit in
                    GridRow {
                        Button { show(habit) } label: {
                            Label(habit.title, systemImage: habit.icon).lineLimit(1)
                        }.buttonStyle(.plain).frame(width: 132, alignment: .leading).help(habit.title)
                        ForEach(days, id: \.self) { day in cell(habit, day, history) }
                    }
                }
            }.padding(.vertical, 4)
        }
    }

    private func cell(_ habit: Habit, _ day: Date, _ history: HabitHistory) -> some View {
        let status = history.status(habit, on: day)
        return Button { editLog(habit, day: day, history: history) } label: {
            Image(systemName: status.symbol)
                .foregroundStyle(status == .complete || status == .partial ? habit.color : status.tint)
                .frame(width: 24, height: 24)
                .background(status == .complete || status == .partial ? habit.color.opacity(0.18) : .clear,
                            in: RoundedRectangle(cornerRadius: 4))
        }
        .buttonStyle(.plain)
        .disabled(status == .future || status == .unscheduled || habit.tracking(on: day).link != nil)
        .accessibilityLabel("\(habit.title), \(day.formatted(date: .abbreviated, time: .omitted)), \(status.rawValue)")
        .help(status.rawValue)
    }

    private var legend: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 122), alignment: .leading)], alignment: .leading) {
            ForEach(HabitStatus.allCases) { Label($0.rawValue, systemImage: $0.symbol).foregroundStyle($0.tint) }
        }
    }

    private func routines(_ history: HabitHistory) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            WellnessDatePicker(date: $date)
            Button("New routine", systemImage: "plus") { routine = HabitRoutine() }
            ForEach(Routine.allCases) { time in
                routineSection(heading(time), time: time, custom: nil,
                               habits: records.filter { $0.routineID == nil && $0.routine == time }, history: history)
            }
            ForEach(customRoutines) { item in
                routineSection(BookHeading(id: item.id.uuidString, title: item.title, color: item.color),
                               time: item.time, custom: item, habits: records.filter { $0.routineID == item.id }, history: history)
            }
        }
    }

    private func heading(_ time: Routine) -> BookHeading {
        BookHeading(id: "habits.\(time.rawValue)", title: time.rawValue,
                    color: BookColor([0xFFF0A8, 0xD4EDC3, 0xCBE5FA, 0xE5D6FA, 0xBDE7DF][Routine.allCases.firstIndex(of: time) ?? 0]))
    }

    private func routineSection(_ heading: BookHeading, time: Routine, custom: HabitRoutine?,
                                habits: [Habit], history: HabitHistory) -> some View {
        let open = Binding(get: { !collapsed.contains(heading.id) },
                           set: { if $0 { collapsed.remove(heading.id) } else { collapsed.insert(heading.id) } })
        return BookDisclosure(heading: heading, appearance: style, isExpanded: open) {
            HStack {
                Text(percent(history.totals(habits, days: [date])))
                Spacer()
                if let custom { Button("Edit routine", systemImage: "pencil") { routine = custom }.labelStyle(.iconOnly) }
                Button("Add habit", systemImage: "plus") { edit = Habit(routine: time, routineID: custom?.id) }.labelStyle(.iconOnly)
            }.dropDestination(for: String.self) { items, _ in
                return moveHabit(items, before: nil, time: time, custom: custom, rows: habits)
            }
            ForEach(habits) { habit in
                row(habit, day: date, history: history)
                    .draggable(habit.id.uuidString)
                    .dropDestination(for: String.self) { items, _ in
                        return moveHabit(items, before: habit.id, time: time, custom: custom, rows: habits)
                    }
            }
        }
    }

    private func moveHabit(_ inputs: [String], before: UUID?, time: Routine, custom: HabitRoutine?, rows: [Habit]) -> Bool {
        guard let id = inputs.first.flatMap(UUID.init(uuidString:)), let habit = store.get(Habit.self, id), id != before else { return false }
        var order = rows.filter { $0.id != id }
        let index = order.firstIndex { $0.id == before } ?? order.count
        order.insert(habit, at: index)
        return store.putTogether(order.enumerated().map { index, record in
            var value = record
            value.routine = time
            value.routineID = custom?.id
            value.routineOrder = index
            return value
        })
    }

    private func row(_ habit: Habit, day: Date, history: HabitHistory) -> some View {
        let status = history.status(habit, on: day)
        let link = habit.tracking(on: day).link
        return HStack(spacing: 10) {
            Button(status.rawValue, systemImage: status.symbol) {
                if habit.tracking(on: day).measure == .check { store.toggleHabit(habit, on: day) }
                else { editLog(habit, day: day, history: history) }
            }.labelStyle(.iconOnly).foregroundStyle(habit.color)
                .disabled(status == .future || status == .unscheduled || link != nil)
            Button { show(habit) } label: { Label(habit.title, systemImage: habit.icon) }.foregroundStyle(habit.color)
            Spacer()
            Text(link?.rawValue ?? status.rawValue).foregroundStyle(.secondary)
            Button("Edit log", systemImage: "square.and.pencil") { editLog(habit, day: day, history: history) }
                .labelStyle(.iconOnly).disabled(status == .future || status == .unscheduled || link != nil)
            Button("Settings", systemImage: "slider.horizontal.3") { edit = habit }.labelStyle(.iconOnly)
        }.buttonStyle(.borderless)
    }

    private func details(_ history: HabitHistory) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Habit", selection: $selection) {
                Text("Select…").tag(UUID?.none)
                ForEach(records) { Text($0.title).tag(Optional($0.id)) }
            }
            if let habit = records.first(where: { $0.id == selection }) {
                let allDays = habit.firstDay <= Date.now.day ? DateInterval(start: habit.firstDay, end: Date.now.day.adding(.day, 1)).days : []
                let days = detailScale.interval(around: date).days
                Label(habit.title, systemImage: habit.icon).font(style.textFont(.title)).foregroundStyle(habit.color)
                Text(habit.link?.rawValue ?? "Target \(number(habit.goal, digits: 2)) \(habit.units)")
                Text("Current streak \(history.streak(habit)) · Longest \(history.longest(habit))")
                let all = history.totals([habit], days: allDays)
                Text("\(all.completed) completed · \(percent(all))")
                Text("Skipped days preserve a streak. Partial and missed days break it. Scheduled skipped, partial, missed and pending days count toward the completion rate.")
                    .foregroundStyle(.secondary)
                HStack {
                    Button("Edit habit", systemImage: "pencil") { edit = habit }
                    Button("Duplicate", systemImage: "plus.square.on.square") {
                        var copy = habit
                        copy.id = UUID()
                        copy.title += " copy"
                        copy.schedule.from = .now.day
                        copy.priorSchedules = []
                        copy.trackingHistory = nil
                        copy.archivedAt = nil
                        copy.pausedAt = nil
                        copy.deletedAt = nil
                        copy.inactive = nil
                        edit = copy
                    }
                }
                if let info = habit.description, !info.isEmpty { Text(info) }
                if !habit.notes.isEmpty { Text(habit.notes).textSelection(.enabled) }
                WellnessSection(heading: historyHeading, appearance: style) {
                    periodBar(scale: $detailScale, options: [.week, .month, .year])
                    Text(percent(history.totals([habit], days: days)))
                    ScrollView(.horizontal) {
                        LazyVGrid(columns: Array(repeating: GridItem(.fixed(24), spacing: 5), count: detailScale == .year ? 28 : 7),
                                  alignment: .leading, spacing: 5) {
                            ForEach(days, id: \.self) { cell(habit, $0, history) }
                        }
                    }
                    if habit.measure != .check {
                        Chart(days, id: \.self) { day in
                            if let amount = history.amount(habit, on: day) {
                                BarMark(x: .value("Day", day, unit: .day), y: .value(habit.units, amount)).foregroundStyle(habit.color)
                            }
                        }.frame(height: 150)
                    }
                    ForEach(days.filter { history.log(habit, on: $0) != nil }.reversed(), id: \.self) { day in
                        Button("\(day.formatted(date: .abbreviated, time: .omitted)) · \(history.status(habit, on: day).rawValue)") {
                            editLog(habit, day: day, history: history)
                        }
                        if let note = history.log(habit, on: day)?.notes, !note.isEmpty { Text(note).foregroundStyle(.secondary) }
                    }
                }
            }
        }
    }

    private func show(_ habit: Habit) { selection = habit.id; view = .details }

    private func editLog(_ habit: Habit, day: Date, history: HabitHistory) {
        guard habit.tracking(on: day).link == nil, day.day <= Date.now.day else { return }
        log = history.log(habit, on: day) ?? HabitLog(habitID: habit.id, day: day.day)
    }

    private func percent(_ totals: (completed: Int, expected: Int)) -> String {
        guard totals.expected > 0 else { return "No scheduled days" }
        return "\(totals.completed)/\(totals.expected) complete · \(number(Double(totals.completed) / Double(totals.expected) * 100))%"
    }
}

struct HabitEditor: View {
    @Environment(LocalStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var habit: Habit

    var body: some View {
        EditSheet(title: "Habit", valid: !habit.title.trimmed.isEmpty && habit.goal.isPositiveAmount) { store.saveHabit(habit) } content: {
            TextField("Name", text: $habit.title)
            TextField("Description", text: Binding(get: { habit.description ?? "" }, set: { habit.description = $0 }))
            TextField("Custom category", text: $habit.category)
            TextField("SF Symbol icon", text: Binding(get: { habit.iconName ?? "" }, set: { habit.iconName = $0 }))
            ColorPicker("Habit color", selection: Binding(get: { habit.color }, set: { habit.markerColor = BookColor($0) }), supportsOpacity: false)
            Picker("Routine", selection: routineSelection) {
                ForEach(Routine.allCases) { Text($0.rawValue).tag($0.rawValue) }
                ForEach(store.all(HabitRoutine.self)) { Text($0.title).tag($0.id.uuidString) }
            }
            Picker("Track from", selection: $habit.link) {
                Text("Manual").tag(HabitLink?.none)
                ForEach(HabitLink.allCases) { Text($0.rawValue).tag(Optional($0)) }
            }.onChange(of: habit.link) { _, link in if let link { habit.measure = link.measure } }
            if habit.link == nil {
                Picker("Tracking type", selection: $habit.measure) { ForEach(HabitMeasure.allCases) { Text($0.rawValue).tag($0) } }
            }
            if habit.measure != .check { TextField("Target", value: $habit.target, format: .number) }
            if habit.measure == .quantity { TextField("Units", text: $habit.unit) }
            if habit.measure == .duration {
                Picker("Duration unit", selection: $habit.unit) {
                    Text("Minutes").tag(""); Text("Hours").tag("h")
                }
            }
            DatePicker("Starts", selection: Binding(get: { habit.schedule.startsOn ?? habit.schedule.from },
                                                  set: { habit.schedule.startsOn = $0; habit.schedule.from = $0 }),
                       displayedComponents: .date)
            OptionalDateField(title: "Ends", date: $habit.schedule.endsOn)
            Picker("Repeat", selection: $habit.schedule.frequency) {
                ForEach(HabitFrequency.allCases) { Text($0.rawValue).tag($0) }
            }
            if habit.schedule.frequency == .weekly || habit.schedule.frequency == .custom { WeekdayPicker(days: $habit.schedule.weekdays) }
            if habit.schedule.frequency == .monthly {
                Stepper("Day \(habit.schedule.monthDay ?? 1)", value: Binding(get: { habit.schedule.monthDay ?? 1 },
                                                                             set: { habit.schedule.monthDay = $0 }), in: 1...31)
            }
            if habit.schedule.frequency == .interval {
                Stepper("Every \(habit.schedule.intervalDays ?? 2) days", value: Binding(get: { habit.schedule.intervalDays ?? 2 },
                                                                                         set: { habit.schedule.intervalDays = $0 }), in: 1...365)
            }
            ModuleRichNotes(title: "Personal notes and reflections",
                            appearance: store.preferences.habitAppearance ?? BookAppearance(),
                            text: $habit.notes, formatting: $habit.notesFormatting)
            if store.get(Habit.self, habit.id) != nil {
                Toggle("Paused", isOn: Binding(get: { habit.pausedAt != nil }, set: { habit.pausedAt = $0 ? .now : nil }))
                Toggle("Archived", isOn: Binding(get: { habit.archivedAt != nil }, set: { habit.archivedAt = $0 ? .now : nil }))
                if habit.deletedAt != nil {
                    Button("Restore habit") { habit.deletedAt = nil }
                } else {
                    DeleteButton(title: habit.title) { if store.removeHabit(habit) { dismiss() } }
                }
            }
        }
    }

    private var routineSelection: Binding<String> {
        Binding(get: { habit.routineID?.uuidString ?? habit.routine.rawValue }, set: { value in
            if let time = Routine(rawValue: value) { habit.routineID = nil; habit.routine = time }
            else if let item = store.get(HabitRoutine.self, UUID(uuidString: value)) { habit.routineID = item.id; habit.routine = item.time }
        })
    }
}

private struct RoutineEditor: View {
    @Environment(LocalStore.self) private var store
    @State var routine: HabitRoutine

    var body: some View {
        EditSheet(title: "Routine", valid: !routine.title.trimmed.isEmpty) { store.put(routine) } content: {
            TextField("Name", text: $routine.title)
            Picker("Time of day", selection: $routine.time) { ForEach(Routine.allCases) { Text($0.rawValue).tag($0) } }
            ColorPicker("Routine color", selection: Binding(get: { routine.color.color }, set: { routine.color = BookColor($0) }),
                        supportsOpacity: false)
        }
    }
}
