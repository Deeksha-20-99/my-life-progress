import SwiftUI

enum Priority: String, Codable, CaseIterable, Identifiable {
    case low = "Low", normal = "Normal", high = "High", urgent = "Urgent"
    var id: Self { self }
    var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

enum TaskFilter: String, CaseIterable, Identifiable {
    case pending = "Pending", overdue = "Overdue", completed = "Completed", all = "All"
    var id: Self { self }
}

struct WorkTask: PlannerRecord {
    static let kind = "task"
    var id = UUID()
    var title = ""
    var notes = ""
    var priority: Priority = .normal
    var category = ""
    var tags = ""
    var createdAt = Date.now
    var due: Date?
    var muteReminder: Bool?
    var completedAt: Date?
    var estimatedMinutes: Double = 0
    var actualMinutes: Double = 0
    var repeatRule: RepeatRule = .never
    var checklist: [CheckItem] = []
    var parentID: UUID?
    var goalID: UUID?
    var projectID: UUID?
    var researchItemID: UUID?
    var calendarID: UUID?
    var previousOccurrenceID: UUID?
    var plannerDay: Date?
    var plannerSection: PlannerSection?
    var planHistory: [TaskPlanRevision]?
    var subjectID: UUID?
    var academic: Bool?
    var startedWorkAt: Date?

    var completed: Bool { completedAt != nil }
    var activityCategory: ActivityCategory {
        projectID != nil || subjectID != nil || ["Study", "Study revision", "Paper reading"].contains(category) ? .study : .work
    }

    func overdue(at date: Date) -> Bool { !completed && (due.map { $0 < date } ?? false) }

    func includes(_ filter: TaskFilter, at date: Date) -> Bool {
        switch filter {
        case .pending: !completed
        case .overdue: overdue(at: date)
        case .completed: completed
        case .all: true
        }
    }

    static func ordered(_ lhs: Self, _ rhs: Self) -> Bool {
        if lhs.priority != rhs.priority { return lhs.priority.rank > rhs.priority.rank }
        return (lhs.due ?? .distantFuture, lhs.title, lhs.id.uuidString)
            < (rhs.due ?? .distantFuture, rhs.title, rhs.id.uuidString)
    }
}

enum GoalHorizon: String, Codable, CaseIterable, Identifiable {
    case short = "Short-term", long = "Long-term"
    var id: Self { self }
}

struct GoalMilestone: Codable, Equatable, Identifiable {
    var id = UUID()
    var title = ""
    var due: Date?
    var complete = false
}

enum GoalCadence: String, Codable, CaseIterable, Identifiable {
    case daily = "Daily", weekly = "Weekly", monthly = "Monthly", quarterly = "Quarterly", yearly = "Yearly"
    var id: Self { self }

    func interval(at date: Date) -> DateInterval {
        switch self {
        case .daily: return CalendarScale.day.interval(around: date)
        case .weekly: return CalendarScale.week.interval(around: date)
        case .monthly: return CalendarScale.month.interval(around: date)
        case .yearly: return CalendarScale.year.interval(around: date)
        case .quarterly:
            let month = CalendarScale.month.interval(around: date).start
            let offset = (Calendar.current.component(.month, from: month) - 1) % 3
            let start = month.adding(.month, -offset)
            return DateInterval(start: start, end: start.adding(.month, 3))
        }
    }
}

struct GoalPeriodProgress: Codable, Equatable {
    var startsAt: Date
    var endsAt: Date
    var milestones: [GoalMilestone]
    var completedAt: Date?
}

struct GoalProgressChange: Codable, Equatable, Identifiable {
    var id = UUID()
    var date = Date.now
    var outcome: Double?
    var periodStart: Date?
}

struct PersonalGoal: PlannerRecord {
    static let kind = "goal"
    var id = UUID()
    var title = ""
    var horizon: GoalHorizon = .short
    var createdAt = Date.now
    var due: Date?
    var completedAt: Date?
    var notes = ""
    var milestones: [GoalMilestone] = []
    var category: String?
    var projectID: UUID?
    var cadence: GoalCadence?
    var recurring: Bool?
    var periods: [GoalPeriodProgress]?
    var progressHistory: [GoalProgressChange]?

    func progress(tasks: [WorkTask]) -> Double? {
        if completedAt != nil { return 1 }
        let linked = tasks.filter { $0.goalID == id }
        let count = milestones.count + linked.count
        guard count > 0 else { return nil }
        return Double(milestones.filter(\.complete).count + linked.filter(\.completed).count) / Double(count)
    }

    func period(at date: Date) -> GoalPeriodProgress? {
        if let saved = periods?.last(where: { $0.startsAt <= date && date < $0.endsAt }) { return saved }
        guard recurring == true, let cadence else { return nil }
        let interval = cadence.interval(at: date)
        return GoalPeriodProgress(startsAt: interval.start, endsAt: interval.end, milestones: milestones.map {
                var item = $0
                item.complete = false
                return item
            })
    }

    func recordingPeriodIfNeeded(at date: Date) -> Self? {
        guard let period = period(at: date), periods?.contains(where: { $0.startsAt == period.startsAt }) != true else { return nil }
        var updated = self
        updated.periods = (periods ?? []) + [period]
        return updated
    }

    func progress(tasks: [WorkTask], at date: Date) -> Double? {
        guard let period = period(at: date) else {
            return recurring == true ? nil : progress(tasks: tasks)
        }
        if period.completedAt != nil { return 1 }
        let interval = DateInterval(start: period.startsAt, end: period.endsAt)
        let linked = tasks.filter { task in
            guard task.goalID == id else { return false }
            let assigned = task.plannerDay ?? task.due ?? task.createdAt
            return interval.includes(assigned)
        }
        let count = period.milestones.count + linked.count
        guard count > 0 else { return nil }
        return Double(period.milestones.filter(\.complete).count + linked.filter {
            $0.completedAt.map(interval.includes) ?? false
        }.count) / Double(count)
    }

    mutating func updatePeriod(_ period: GoalPeriodProgress) {
        var updated = periods ?? []
        if let index = updated.firstIndex(where: { $0.startsAt == period.startsAt }) { updated[index] = period }
        else { updated.append(period) }
        periods = updated
    }
}

extension LocalStore {
    func taskBlock(_ task: WorkTask) -> CalendarBlock? {
        guard let block = get(CalendarBlock.self, task.calendarID), !block.cancelled else { return nil }
        return block
    }

    func plannerDate(for task: WorkTask) -> Date? {
        taskBlock(task)?.start ?? task.plannerDay ?? task.due
    }

    @discardableResult
    func saveTask(_ task: WorkTask, replacementBlock: CalendarBlock? = nil) -> Bool {
        let original = get(WorkTask.self, task.id)
        let sharedBlock = task.calendarID.map { id in
            all(WorkTask.self).contains { $0.id != task.id && $0.calendarID == id }
        } ?? false
        if sharedBlock && (original?.calendarID != task.calendarID || original?.completed != task.completed || replacementBlock != nil) {
            errorMessage = "This time block is linked to more than one task. Choose a separate block first."
            return false
        }
        var task = task
        var block = replacementBlock ?? taskBlock(task)
        if let block { task.plannerDay = block.start.day }
        let previousBlock = original.flatMap(taskBlock)
        if !sharedBlock, let original, block?.id == previousBlock?.id, block != nil {
            if task.title != original.title, block?.title == original.title { block?.title = task.title }
            let originalCategory = original.activityCategory
            if task.activityCategory != originalCategory, block?.category == originalCategory {
                block?.category = task.activityCategory
            }
        }
        if let original {
            let prior = TaskPlanState(task: original, block: previousBlock)
            let current = TaskPlanState(task: task, block: block)
            task.planHistory = original.planHistory
            if prior != current {
                task.planHistory = (task.planHistory ?? []) + [TaskPlanRevision(previous: prior)]
            }
        }
        if !sharedBlock && block?.recurrence == .never { block?.completed = task.completed }
        var values: [any PlannerRecord] = [task]
        if let block, block != previousBlock { values.append(block) }

        if task.completed, original?.completed != true, task.repeatRule != .never,
           !all(WorkTask.self).contains(where: { $0.previousOccurrenceID == task.id }) {
            let nextStart = block.flatMap { task.repeatRule.next(after: $0.start) }
            let nextDay = task.plannerDay.flatMap { task.repeatRule.next(after: $0) }
            let nextDue = task.due.flatMap { task.repeatRule.next(after: $0) }
            if nextStart != nil || nextDay != nil || nextDue != nil {
                var next = task
                next.id = UUID()
                next.previousOccurrenceID = task.id
                next.createdAt = task.completedAt ?? .now
                next.completedAt = nil
                next.startedWorkAt = nil
                next.actualMinutes = 0
                next.due = nextDue
                next.plannerDay = nextDay
                next.planHistory = nil
                next.calendarID = nil
                next.checklist = task.checklist.map { CheckItem(title: $0.title) }
                if let nextStart, let block {
                    let nextBlock = CalendarBlock(title: next.title, start: nextStart,
                                                  minutes: block.minutes, category: block.category,
                                                  customCategory: block.customCategory, notes: block.notes)
                    next.calendarID = nextBlock.id
                    values.append(nextBlock)
                }
                values.append(next)
            }
        }
        let goalIDs = Set([original?.goalID, task.goalID].compactMap { $0 })
        if !goalIDs.isEmpty {
            let current = all(WorkTask.self)
            let projected = current.filter { $0.id != task.id } + values.compactMap { $0 as? WorkTask }
            for id in goalIDs {
                guard let goal = get(PersonalGoal.self, id) else { continue }
                let date = task.plannerDay ?? task.due ?? task.completedAt ?? .now
                var revised = goal.recordingPeriodIfNeeded(at: date) ?? goal
                let before = goal.progress(tasks: current, at: date)
                let after = revised.progress(tasks: projected, at: date)
                if before != after {
                    revised.progressHistory = (revised.progressHistory ?? []) + [
                        GoalProgressChange(outcome: after, periodStart: revised.period(at: date)?.startsAt)
                    ]
                }
                if revised != goal { values.append(revised) }
            }
        }
        return putTogether(values)
    }

    func toggleTask(_ task: WorkTask, at date: Date = .now) {
        var changed = get(WorkTask.self, task.id) ?? task
        changed.completedAt = changed.completed ? nil : date
        saveTask(changed)
    }

    @discardableResult
    func scheduleTask(_ task: WorkTask, at date: Date) -> Bool {
        if var block = taskBlock(task) {
            block.start = date
            return saveTask(task, replacementBlock: block)
        }
        let minutes = task.estimatedMinutes > 0 ? Int(min(task.estimatedMinutes, 1440).rounded(.up)) : 30
        let block = CalendarBlock(title: task.title, start: date, minutes: minutes,
                                  category: task.activityCategory, completed: task.completed)
        var changed = task
        changed.calendarID = block.id
        return saveTask(changed, replacementBlock: block)
    }

    @discardableResult
    func saveGoal(_ value: PersonalGoal, at date: Date = .now) -> Bool {
        var value = value
        if let original = get(PersonalGoal.self, value.id) {
            let tasks = all(WorkTask.self)
            let before = original.progress(tasks: tasks, at: date)
            let after = value.progress(tasks: tasks, at: date)
            if before != after {
                value.progressHistory = (original.progressHistory ?? []) + [
                    GoalProgressChange(outcome: after, periodStart: value.period(at: date)?.startsAt)
                ]
            }
        }
        return put(value)
    }

    @discardableResult
    func moveTask(_ id: UUID, to day: Date, section: PlannerSection? = nil) -> Bool {
        guard var task = get(WorkTask.self, id) else { return false }
        task.plannerDay = day.day
        if let section { task.plannerSection = section }
        var block = taskBlock(task)
        if let oldStart = block?.start { block?.start = oldStart.movingTime(to: day) }
        return saveTask(task, replacementBlock: block)
    }

    @discardableResult
    func saveBlock(_ block: CalendarBlock) -> Bool {
        let tasks = all(WorkTask.self).filter { $0.calendarID == block.id }
        guard let task = tasks.first else { return put(block) }
        guard tasks.count == 1, block.recurrence == .never else {
            errorMessage = "A task time block must belong to one task and cannot recur independently."
            return false
        }
        var updated = task
        if task.completed != block.completed { updated.completedAt = block.completed ? .now : nil }
        return saveTask(updated, replacementBlock: block)
    }

}

struct TasksView: View {
    enum Scope { case tasks, goals }
    var scope: Scope = .tasks
    var selectedDate: Date = .now
    var goalFilter: UUID?
    var clearGoalFilter: () -> Void = {}
    var openGoalTasks: (UUID) -> Void = { _ in }

    @Environment(LocalStore.self) private var store
    @State private var query = ""
    @State private var filter: TaskFilter = .pending
    @State private var priority: Priority?
    @State private var category = ""
    @State private var goalDate = Date.now
    @State private var task: WorkTask?
    @State private var goal: PersonalGoal?
    @State private var reschedule: WorkTask?

    var body: some View {
        let tasks = store.all(WorkTask.self)
        let goals = store.all(PersonalGoal.self).filter { "\($0.title) \($0.notes)".matches(query) }
            .sorted { ($0.due ?? .distantFuture, $0.title) < ($1.due ?? .distantFuture, $1.title) }
        let visible = tasks.filter {
            (goalFilter == nil || $0.goalID == goalFilter)
            && $0.includes(filter, at: .now) && (priority == nil || $0.priority == priority)
            && (category.isEmpty || $0.category == category)
            && "\($0.title) \($0.notes) \($0.category) \($0.tags)".matches(query)
        }.sorted(by: WorkTask.ordered)
        ModulePage(title: scope == .goals ? "Goals" : "Planner tasks",
                   subtitle: scope == .goals ? "Track milestones and progress." : "Search, filter, and schedule tasks.") {
            TextField("Search titles, notes, and tags", text: $query).textFieldStyle(.roundedBorder)
            if scope == .goals {
                DatePicker("Progress date", selection: $goalDate, displayedComponents: .date)
                goalList(goals, tasks: tasks)
            } else {
                if goalFilter != nil {
                    HStack {
                        Label(store.get(PersonalGoal.self, goalFilter)?.title ?? "Linked goal", systemImage: "target")
                        Button("Clear goal filter", action: clearGoalFilter)
                    }
                }
                taskList(visible, all: tasks)
            }
        }
        .toolbar {
            if scope == .goals {
                Button("New goal", systemImage: "target") { goal = PersonalGoal() }.keyboardShortcut("n", modifiers: .command)
            } else {
                Button("New task", systemImage: "plus") { task = WorkTask(goalID: goalFilter) }.keyboardShortcut("n", modifiers: .command)
            }
        }

        .sheet(item: $task) { TaskEditor(task: $0) }
        .sheet(item: $goal) { GoalEditor(goal: $0) }
        .sheet(item: $reschedule) {
            TaskSchedulingEditor(task: $0, date: store.plannerDate(for: $0) ?? selectedDate)
        }
    }

    private func taskList(_ tasks: [WorkTask], all: [WorkTask]) -> some View {
        let topIDs = Set(tasks.map(\.id))
        let results = tasks.filter { task in
            guard let parent = task.parentID else { return true }
            return !topIDs.contains(parent) || all.first(where: { $0.id == parent })?.parentID != nil
        }
        return Surface(title: "Tasks", icon: "checklist") {
            ViewThatFits(in: .horizontal) {
                HStack { filterPicker; Spacer(); taskFilters(all) }
                VStack(alignment: .leading) { filterPicker; taskFilters(all) }
            }
            if tasks.isEmpty { EmptyLine("No tasks match this view.") }
            ForEach(results) { row in
                taskRow(row, nested: false)
                ForEach(tasks.filter { $0.parentID == row.id && row.parentID == nil }) { child in
                    taskRow(child, nested: true)
                }
            }
        }
    }

    private var filterPicker: some View {
        Picker("Status", selection: $filter) {
            ForEach(TaskFilter.allCases) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.segmented).labelsHidden().frame(width: 275)
    }

    private func taskFilters(_ tasks: [WorkTask]) -> some View {
        HStack {
            Picker("Priority", selection: $priority) {
                Text("Any").tag(Priority?.none)
                ForEach(Priority.allCases) { Text($0.rawValue).tag(Optional($0)) }
            }
            Picker("Category", selection: $category) {
                Text("All").tag("")
                ForEach(Set(tasks.map(\.category).filter { !$0.isEmpty }).sorted(), id: \.self) { Text($0).tag($0) }
            }
        }
    }

    private func taskRow(_ item: WorkTask, nested: Bool) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Button(item.completed ? "Reopen" : "Complete", systemImage: item.completed ? "checkmark.circle.fill" : "circle") {
                store.toggleTask(item)
            }.labelStyle(.iconOnly).buttonStyle(.borderless)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).font(.headline).strikethrough(item.completed)
                Text([item.priority.rawValue, item.category,
                      item.due?.formatted(date: .abbreviated, time: .shortened) ?? "",
                      item.checklist.isEmpty ? "" : "\(item.checklist.filter(\.complete).count)/\(item.checklist.count) checks"]
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .foregroundStyle(item.overdue(at: .now) ? Color.red : Color.secondary).font(.caption)
            }
            Spacer()
            Menu {
                Button("Edit") { task = item }
                if item.parentID == nil {
                    Button("Add subtask") {
                        task = WorkTask(parentID: item.id, goalID: item.goalID, projectID: item.projectID,
                                        plannerDay: store.plannerDate(for: item)?.day, plannerSection: item.plannerSection)
                    }
                }
                Button("Reschedule") { reschedule = item }
            } label: { Label("Task actions", systemImage: "ellipsis.circle").labelStyle(.iconOnly) }
            .menuStyle(.borderlessButton).fixedSize()
            DeleteButton(title: item.title) { store.removeTask(item) }
        }
        .padding(.leading, nested ? 20 : 0)
        .padding(.vertical, 3)
        .contextMenu {
            Button("Edit task") { task = item }
            Button("Reschedule") { reschedule = item }
        }
    }

    private func goalList(_ goals: [PersonalGoal], tasks: [WorkTask]) -> some View {
        Surface(title: "Goals", icon: "target") {
            if goals.isEmpty { EmptyLine("Create a short-term or long-term goal.") }
            ForEach(goals) { item in
                let period = item.period(at: goalDate)
                let milestones = period?.milestones ?? item.milestones
                let achieved = period == nil ? item.completedAt : period?.completedAt
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        VStack(alignment: .leading) {
                            Label(item.title, systemImage: achieved == nil ? "target" : "checkmark.seal.fill")
                                .font(.headline)
                            Text([item.category ?? "", item.horizon.rawValue, item.cadence?.rawValue ?? "",
                                  item.due?.formatted(date: .abbreviated, time: .omitted) ?? ""]
                                .filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Add linked task", systemImage: "plus") {
                            task = WorkTask(goalID: item.id, projectID: item.projectID,
                                            plannerDay: item.recurring == true ? goalDate.day : nil)
                        }.labelStyle(.iconOnly)
                        Button("View linked tasks in Planner", systemImage: "checklist") { openGoalTasks(item.id) }.labelStyle(.iconOnly)
                        Button("Edit goal", systemImage: "pencil") { goal = item }.labelStyle(.iconOnly)
                        DeleteButton(title: item.title) { store.remove(item) }
                    }
                    if let progress = item.progress(tasks: tasks, at: goalDate) {
                        ProgressView(value: progress).accessibilityLabel("Goal progress")
                    }
                    if let period {
                        Button(achieved == nil ? "Complete period" : "Reopen period") {
                            var revised = item
                            var updated = period
                            updated.completedAt = achieved == nil ? .now : nil
                            revised.updatePeriod(updated)
                            store.saveGoal(revised, at: goalDate)
                        }.buttonStyle(.borderless)
                    }
                    ForEach(milestones) { milestone in
                        Button(milestone.title, systemImage: milestone.complete ? "checkmark.circle.fill" : "circle") {
                            var revised = item
                            if var period, let index = period.milestones.firstIndex(where: { $0.id == milestone.id }) {
                                period.milestones[index].complete.toggle()
                                revised.updatePeriod(period)
                            } else if let index = revised.milestones.firstIndex(where: { $0.id == milestone.id }) {
                                revised.milestones[index].complete.toggle()
                            }
                            store.saveGoal(revised, at: goalDate)
                        }.buttonStyle(.plain)
                    }
                    if let history = item.progressHistory, !history.isEmpty {
                        DisclosureGroup("Progress history") {
                            ForEach(history.reversed()) { change in
                                HStack {
                                    Text(change.date.formatted(date: .abbreviated, time: .shortened))
                                    if let period = change.periodStart {
                                        Text(period.formatted(date: .abbreviated, time: .omitted))
                                    }
                                    Spacer()
                                    Text(change.outcome.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? "No progress measure")
                                }.font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Divider()
            }
        }
    }
}

struct TaskEditor: View {
    @Environment(LocalStore.self) private var store
    @State var task: WorkTask

    var body: some View {
        EditSheet(title: task.parentID == nil ? "Task" : "Subtask",
                  valid: !task.title.trimmed.isEmpty && task.estimatedMinutes.isFinite && task.actualMinutes.isFinite
                    && task.estimatedMinutes >= 0 && task.actualMinutes >= 0 && (task.repeatRule == .never || store.plannerDate(for: task) != nil)) {
            store.saveTask(task)
        } content: {
            TextField("Title", text: $task.title)
            Picker("Priority", selection: $task.priority) {
                ForEach(Priority.allCases) { Text($0.rawValue).tag($0) }
            }
            TextField("Category", text: $task.category)
            TextField("Tags", text: $task.tags, prompt: Text("Comma-separated"))
            OptionalDateField(title: "Due date", date: $task.due, includesTime: true)
            OptionalDateField(title: "Planner date", date: $task.plannerDay)
            Picker("Planner section", selection: $task.plannerSection) {
                Text("Automatic").tag(PlannerSection?.none)
                ForEach(PlannerSection.allCases) { Text($0.rawValue).tag(Optional($0)) }
            }
            if task.due != nil {
                Toggle("Notify for this deadline", isOn: Binding(
                    get: { task.muteReminder != true }, set: { task.muteReminder = !$0 }
                ))
            }
            Picker("Repeat", selection: $task.repeatRule) {
                ForEach(RepeatRule.allCases) { Text($0.rawValue).tag($0) }
            }
            TextField("Estimated minutes", value: $task.estimatedMinutes, format: .number)
            TextField("Actual minutes", value: $task.actualMinutes, format: .number)
            associations
            if task.academic == true {
                Toggle("In progress", isOn: Binding(get: { task.startedWorkAt != nil },
                                                    set: { task.startedWorkAt = $0 ? .now : nil }))
            }
            Toggle("Completed", isOn: Binding(
                get: { task.completed }, set: { task.completedAt = $0 ? (task.completedAt ?? .now) : nil }
            ))
            NotesField(title: "Notes", text: $task.notes)
            ChecklistEditor(title: "Checklist", items: $task.checklist)
            if let revisions = task.planHistory, !revisions.isEmpty {
                Section("Planning history") {
                    ForEach(revisions.reversed()) { revision in
                        let previous = revision.previous
                        VStack(alignment: .leading) {
                            Text(revision.recordedAt, format: .dateTime.month().day().hour().minute())
                            if let date = previous.placement {
                                Text("Planned \(date.formatted(date: .abbreviated, time: .shortened))")
                            }
                            Text("\(number(previous.plannedMinutes)) min planned · \(number(previous.actualMinutes)) min recorded")
                            if let completed = previous.completedAt {
                                Text("Completed \(completed.formatted(date: .abbreviated, time: .shortened))")
                            }
                        }.foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var associations: some View {
        Group {
            Picker("Goal", selection: $task.goalID) {
                Text("None").tag(UUID?.none)
                ForEach(store.all(PersonalGoal.self).sorted { $0.title < $1.title }) { Text($0.title).tag(Optional($0.id)) }
                if let id = task.goalID, store.get(PersonalGoal.self, id) == nil { Text("Deleted goal").tag(Optional(id)) }
            }
            ProjectPicker(projectID: $task.projectID)
            if task.academic == true {
                AcademicSubjectPicker(subjectID: $task.subjectID)
                Picker("Academic record", selection: $task.researchItemID) {
                    Text("None").tag(UUID?.none)
                    ForEach(store.all(ResearchItem.self).sorted { $0.title < $1.title }) { item in
                        Text(item.title).tag(Optional(item.id))
                    }
                }
            } else if let research = store.get(ResearchItem.self, task.researchItemID) {
                LabeledContent("Research item", value: research.title)
            }
            Picker("Calendar block", selection: $task.calendarID) {
                Text("None").tag(UUID?.none)
                ForEach(availableCalendarBlocks) {
                    Text("\($0.title) · \($0.start.formatted(date: .abbreviated, time: .shortened))").tag(Optional($0.id))
                }
                if let id = task.calendarID, store.get(CalendarBlock.self, id) == nil { Text("Deleted block").tag(Optional(id)) }
            }
        }
    }

    private var availableCalendarBlocks: [CalendarBlock] {
        let used = Set(store.all(WorkTask.self).filter { $0.id != task.id }.compactMap(\.calendarID))
        return store.all(CalendarBlock.self).filter {
            !$0.cancelled && $0.recurrence == .never && (!used.contains($0.id) || $0.id == task.calendarID)
        }.sorted { $0.start < $1.start }
    }

}

struct TaskSchedulingEditor: View {
    @Environment(LocalStore.self) private var store
    @State var task: WorkTask
    @State var date: Date
    @State private var action = false

    var body: some View {
        EditSheet(title: "Reschedule \(task.title)") {
            guard var updated = store.get(WorkTask.self, task.id) else { return false }
            if action { return store.scheduleTask(updated, at: date) }
            updated.due = date
            return store.saveTask(updated)
        } content: {
            DatePicker("New time", selection: $date)
            Picker("Change", selection: $action) {
                Text("Due date").tag(false)
                Text("Calendar time block").tag(true)
            }.pickerStyle(.segmented)
        }
    }
}

struct GoalEditor: View {
    @Environment(LocalStore.self) private var store
    @State var goal: PersonalGoal

    var body: some View {
        EditSheet(title: "Goal", valid: !goal.title.trimmed.isEmpty && (goal.recurring != true || goal.cadence != nil)
                  && goal.milestones.allSatisfy { !$0.title.trimmed.isEmpty }) {
            store.saveGoal(goal)
        } content: {
            TextField("Title", text: $goal.title)
            TextField("Category", text: Binding(get: { goal.category ?? "" }, set: { goal.category = $0 }))
            ProjectPicker(projectID: $goal.projectID)
            Picker("Period", selection: $goal.cadence) {
                Text("Unspecified").tag(GoalCadence?.none)
                ForEach(GoalCadence.allCases) { Text($0.rawValue).tag(Optional($0)) }
            }
            if goal.cadence != nil {
                Toggle("Repeat each period", isOn: Binding(get: { goal.recurring == true }, set: { goal.recurring = $0 }))
            }
            Picker("Horizon", selection: $goal.horizon) {
                ForEach(GoalHorizon.allCases) { Text($0.rawValue).tag($0) }
            }
            .onChange(of: goal.cadence) { _, newValue in
                if newValue == nil { goal.recurring = false }
            }
            OptionalDateField(title: "Target date", date: $goal.due)
            if goal.recurring != true || goal.cadence == nil {
                Toggle("Completed", isOn: Binding(
                    get: { goal.completedAt != nil }, set: { goal.completedAt = $0 ? (goal.completedAt ?? .now) : nil }
                ))
            }
            NotesField(title: "Notes", text: $goal.notes)
            Section("Milestones") {
                ForEach($goal.milestones) { $milestone in
                    VStack(alignment: .leading) {
                        HStack {
                            Toggle("Completed", isOn: $milestone.complete).labelsHidden()
                            TextField("Milestone", text: $milestone.title)
                            Button("Remove milestone", systemImage: "minus.circle") {
                                goal.milestones.removeAll { $0.id == milestone.id }
                            }.labelStyle(.iconOnly)
                        }
                        OptionalDateField(title: "Target date", date: $milestone.due)
                    }
                }
                Button("Add milestone", systemImage: "plus") { goal.milestones.append(GoalMilestone()) }
            }
        }
    }
}
