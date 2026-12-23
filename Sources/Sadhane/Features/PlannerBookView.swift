import SwiftUI

enum PlannerWorkspace: String, CaseIterable, Identifiable {
    case book = "Daily book"
    case calendar = "Calendar"
    case tasks = "All tasks"
    case journal = "Journal page"

    var id: Self { self }
}

enum PlannerTaskDrag {
    private static let prefix = "sadhane-task:"

    static func identifier(_ task: WorkTask) -> String { prefix + task.id.uuidString }

    static func taskID(in value: String) -> UUID? {
        guard value.hasPrefix(prefix) else { return nil }
        return UUID(uuidString: String(value.dropFirst(prefix.count)))
    }
}

struct PlannerWorkspaceView: View {
    @Environment(LocalStore.self) private var store
    @Binding var workspace: PlannerWorkspace
    @Binding var date: Date
    @Binding var goalFilter: UUID?
    @State private var appearanceEditor = false
    @State private var formattingSession = DiaryFormattingSession()

    var body: some View {
        VStack(spacing: 0) {
            Picker("Planner workspace", selection: $workspace) {
                ForEach(PlannerWorkspace.allCases.filter {
                    $0 != .journal || (store.preferences.bookAppearance ?? BookAppearance()).longJournalPage || workspace == .journal
                }) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 460)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)

            switch workspace {
            case .book:
                PlannerBookView(date: $date)
            case .calendar:
                PlannerView(date: $date)
            case .tasks:
                TasksView(scope: .tasks, selectedDate: date, goalFilter: goalFilter, clearGoalFilter: {
                    goalFilter = nil
                })
            case .journal:
                JournalView(date: $date)
            }
        }
        .environment(formattingSession)
        .background(Color.paper)
        .toolbar {
            if workspace == .book || workspace == .journal {
                DiaryFormattingToolbar(session: formattingSession)
            }
            Button("Book appearance", systemImage: "paintpalette") { appearanceEditor = true }
        }
        .onChange(of: workspace) { _, _ in formattingSession.clear() }
        .sheet(isPresented: $appearanceEditor) {
            BookAppearanceEditor(appearance: store.preferences.bookAppearance ?? BookAppearance())
        }
    }
}

private struct PlannerBookView: View {
    @Environment(LocalStore.self) private var store
    @Binding var date: Date
    @State private var showJournal = false
    @State private var journalPeriod: JournalPeriod = .daily
    @State private var task: WorkTask?
    @State private var reschedule: WorkTask?
    @State private var agenda: AgendaEntry?
    @State private var meal: FoodEntry?
    @State private var editBlock: CalendarBlock?
    @State private var showInbox = false
    @State private var prompts = false
    @State private var journalHistory = false
    @State private var search = ""

    private var appearance: BookAppearance { store.preferences.bookAppearance ?? BookAppearance() }
    private var day: DateInterval { CalendarScale.day.interval(around: date) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                dateControls
                if appearance.layout == .spread {
                    ViewThatFits(in: .horizontal) {
                        BookPaper(appearance: appearance) {
                            BookSpreadLayout {
                                planningPage
                                journalPage
                            }
                            .overlay {
                                LinearGradient(colors: [.clear, Color.black.opacity(0.13), .clear],
                                               startPoint: .leading, endPoint: .trailing)
                                    .frame(width: 22)
                                    .allowsHitTesting(false)
                                    .accessibilityHidden(true)
                            }
                        }
                        singlePage
                    }
                } else {
                    singlePage
                }
            }
            .frame(maxWidth: 1260)
            .padding(.horizontal, 24)
            .padding(.bottom, 34)
            .frame(maxWidth: .infinity)
        }
        .toolbar {
            Button("New task", systemImage: "plus") { newTask(in: .main) }.keyboardShortcut("n", modifiers: .command)
            Button("Plan meal", systemImage: "fork.knife") {
                meal = FoodEntry(date: date.atHour(12), meal: .lunch, planned: 1)
            }
        }
        .sheet(item: $task) { TaskEditor(task: $0) }
        .sheet(item: $reschedule) { item in
            TaskSchedulingEditor(task: item, date: store.plannerDate(for: item) ?? date.atHour(9))
        }
        .sheet(item: $agenda) { AgendaEditor(row: $0) }
        .sheet(item: $meal) { FoodEntryEditor(entry: $0) }
        .sheet(item: $editBlock) { BlockEditor(block: $0) }
        .sheet(isPresented: $prompts) { JournalPromptsView() }
        .sheet(isPresented: $journalHistory) { JournalHistorySheet(date: $date, period: $journalPeriod) }
    }

    private var dateControls: some View {
        VStack(alignment: .leading, spacing: 9) {
            ViewThatFits(in: .horizontal) {
                HStack { dateNavigation; Spacer(); taskSearch }
                VStack(alignment: .leading) { dateNavigation; taskSearch }
            }
            let days = CalendarScale.week.interval(around: date).days
            HStack(spacing: 5) {
                ForEach(days, id: \.self) { day in
                    Button { date = day } label: {
                        VStack(spacing: 3) {
                            Text(day.formatted(.dateTime.weekday(.abbreviated))).font(.caption)
                            Text(day.formatted(.dateTime.day())).fontWeight(day.sameDay(as: date) ? .bold : .regular)
                        }.frame(maxWidth: .infinity).padding(.vertical, 5)
                    }.buttonStyle(.plain)
                        .background(day.sameDay(as: date) ? Color.pine.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 8))
                        .accessibilityLabel(day.formatted(date: .abbreviated, time: .omitted))
                        .accessibilityAddTraits(day.sameDay(as: date) ? .isSelected : [])
                        .dropDestination(for: String.self) { values, _ in return move(values, to: day) }
                }
            }
        }
    }

    private var dateNavigation: some View {
        HStack {
            Button("Previous day", systemImage: "chevron.left") { date = date.adding(.day, -1) }.labelStyle(.iconOnly)
            Button("Today") { date = .now }
            Button("Next day", systemImage: "chevron.right") { date = date.adding(.day, 1) }.labelStyle(.iconOnly)
            DatePicker("Planner date", selection: $date, displayedComponents: .date).labelsHidden()
        }
    }

    private var taskSearch: some View {
        TextField("Find tasks on this page", text: $search).textFieldStyle(.roundedBorder).frame(maxWidth: 260)
    }

    private var singlePage: some View {
        VStack(alignment: .leading, spacing: 9) {
            Picker("Book page", selection: $showJournal) {
                Text("Daily plan").tag(false)
                Text("Reflections").tag(true)
            }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 240)
            BookPaper(appearance: appearance) {
                if showJournal { journalPage } else { planningPage }
            }
        }
    }

    private var planningPage: some View {
        let all = store.all(WorkTask.self)
        let tasks = all.filter {
            "\($0.title) \($0.notes) \($0.category) \($0.tags)".matches(search)
        }.sorted(by: WorkTask.ordered)
        return VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 5) {
                Text(date.formatted(.dateTime.weekday(.wide)))
                    .font(appearance.textFont(.title))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(date.formatted(.dateTime.month(.wide).day().year())).foregroundStyle(.secondary)
            }
            DayBookNotes(note: store.planningNote(for: date, weekly: false), appearance: appearance, priorities: true)
                .id(date.day)
            ForEach(PlannerSection.allCases) { section in
                taskSection(section, tasks: tasks.filter { belongs($0, in: section) })
            }
            BookDisclosure(heading: .inbox, appearance: appearance, isExpanded: $showInbox) {
                let inbox = tasks.filter { !$0.completed && store.plannerDate(for: $0) == nil }
                ForEach(inbox) { taskRow($0) }
                Button(inbox.isEmpty ? "Add an unscheduled task…" : "Add a task…") { task = WorkTask() }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
            linkedActivities
            DayBookNotes(note: store.planningNote(for: date, weekly: false), appearance: appearance, priorities: false)
                .id(date.day)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var journalPage: some View {
        let anchor = journalPeriod.scale.interval(around: date).start
        return JournalPage(draft: store.journal(for: date, period: journalPeriod), appearance: appearance) {
            ViewThatFits(in: .horizontal) {
                HStack { journalPeriodPicker; Spacer(minLength: 8); journalActions }
                VStack(alignment: .leading, spacing: 6) { journalPeriodPicker; journalActions }
            }
        }
        .id("\(journalPeriod.rawValue)-\(anchor.timeIntervalSinceReferenceDate)")
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var journalPeriodPicker: some View {
        Picker("Reflection period", selection: $journalPeriod) {
            ForEach(JournalPeriod.allCases) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 235)
    }

    private var journalActions: some View {
        HStack(spacing: 10) {
            Button("Search history", systemImage: "clock.arrow.circlepath") { journalHistory = true }
            Button("Prompts", systemImage: "questionmark.bubble") { prompts = true }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
    }

    private var linkedActivities: some View {
        let taskBlocks = Set(store.all(WorkTask.self).compactMap(\.calendarID))
        let blocks = store.occurrences(in: day).filter { !taskBlocks.contains($0.block.id) }
        let agenda = store.linkedAgenda(in: day).filter {
            if case .task = $0.source { return false }
            return true
        }
        return VStack(alignment: .leading, spacing: 7) {
            BookSectionHeading(heading: .activities, appearance: appearance)
            if blocks.isEmpty && agenda.isEmpty { Text("No linked activities.").foregroundStyle(.secondary) }
            ForEach(blocks) { event in
                HStack(alignment: .firstTextBaseline) {
                    Button(event.block.completed ? "Mark planned" : "Complete",
                           systemImage: event.block.completed ? "checkmark.circle.fill" : "circle") {
                        var changed = event.editable()
                        changed.completed.toggle()
                        store.saveBlock(changed)
                    }.labelStyle(.iconOnly).buttonStyle(.borderless)
                    Button { editBlock = event.editable() } label: {
                        Text(event.block.title).strikethrough(event.block.completed)
                    }.buttonStyle(.plain)
                    Spacer(minLength: 3)
                    Text(event.start.formatted(date: .omitted, time: .shortened))
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(agenda, id: \.occurrenceKey) { entry in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if isRecorded(entry) {
                        Image(systemName: "checkmark.circle.fill").accessibilityLabel("Recorded")
                    } else if entry.canToggle {
                        Button(entry.done ? "Reopen \(entry.name)" : "Complete \(entry.name)",
                               systemImage: entry.done ? "checkmark.circle.fill" : "circle") {
                            store.toggleAgendaCompletion(entry)
                        }.labelStyle(.iconOnly).buttonStyle(.borderless)
                    }
                    Button { self.agenda = entry } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.name).strikethrough(entry.done)
                            Text(entry.label).foregroundStyle(.secondary)
                        }
                    }.buttonStyle(.plain)
                    Spacer(minLength: 3)
                }
            }
        }
    }

    private func isRecorded(_ entry: AgendaEntry) -> Bool {
        switch entry.source {
        case .session: true
        case .meal: entry.done
        default: false
        }
    }

    private func taskSection(_ section: PlannerSection, tasks: [WorkTask]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                BookSectionHeading(heading: .tasks(section), appearance: appearance)
                Spacer(minLength: 4)
                Button("New task in \(section.rawValue)", systemImage: "plus") { newTask(in: section) }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .frame(width: 24, height: 24)
            }
            if tasks.isEmpty {
                Button("Add a task…") { newTask(in: section) }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
            ForEach(tasks) { taskRow($0) }
        }
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { values, _ in return move(values, to: date, section: section) }
    }

    private func taskRow(_ item: WorkTask) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Button {
                store.toggleTask(item)
            } label: {
                Image(systemName: item.completed ? "checkmark.square.fill" : "square")
                    .font(.system(size: 15))
                    .frame(width: 21, height: 21)
            }.buttonStyle(.plain)
                .accessibilityLabel(item.completed ? "Reopen \(item.title)" : "Complete \(item.title)")

            Button { task = item } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .strikethrough(item.completed)
                        .fixedSize(horizontal: false, vertical: true)
                    if let due = item.due {
                        Text("Due \(due.formatted(date: .abbreviated, time: .shortened))")
                            .foregroundStyle(item.overdue(at: .now) ? Color.red : Color.secondary)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.buttonStyle(.plain)

            Menu {
                Button("Edit task") { task = item }
                Button("Reschedule") { reschedule = item }
                if item.parentID == nil {
                    Button("Add subtask") {
                        task = WorkTask(parentID: item.id, goalID: item.goalID, projectID: item.projectID,
                                        plannerDay: store.plannerDate(for: item)?.day, plannerSection: item.plannerSection)
                    }
                }
                if !item.completed {
                    Button("Plan for this day") { store.moveTask(item.id, to: date, section: .remaining) }
                    Button("Carry forward to tomorrow") { store.moveTask(item.id, to: date.adding(.day, 1)) }
                }
            } label: { Label("Actions for \(item.title)", systemImage: "ellipsis").labelStyle(.iconOnly) }
                .menuStyle(.borderlessButton).fixedSize()
            DeleteButton(title: item.title) { store.removeTask(item) }
        }
        .padding(.leading, item.parentID == nil ? 0 : 10)
        .draggable(PlannerTaskDrag.identifier(item))
    }

    private func belongs(_ task: WorkTask, in section: PlannerSection) -> Bool {
        guard let plannedDate = store.plannerDate(for: task) else {
            return task.completedAt?.sameDay(as: date) == true && section == .remaining
        }
        if !plannedDate.sameDay(as: date) {
            return section == .remaining && !task.completed && plannedDate.day < date.day
        }
        if let explicit = task.plannerSection { return explicit == section }
        if let start = store.taskBlock(task)?.start { return PlannerSection.forTime(start) == section }
        return section == .main
    }

    private func newTask(in section: PlannerSection) {
        task = WorkTask(plannerDay: date.day, plannerSection: section)
    }

    private func move(_ values: [String], to day: Date, section: PlannerSection? = nil) -> Bool {
        guard let value = values.first, let id = PlannerTaskDrag.taskID(in: value) else { return false }
        return store.moveTask(id, to: day, section: section)
    }
}

private struct DayBookNotes: View {
    @Environment(LocalStore.self) private var store
    @Environment(DiaryFormattingSession.self) private var formattingSession
    @SwiftUI.FocusState private var priorityIsFocused: Bool
    @State var note: PlanningNote
    var appearance: BookAppearance
    var priorities: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if priorities {
                BookSectionHeading(heading: .priorities, appearance: appearance)
                TextField("Write a priority…", text: $note.priorities, axis: .vertical)
                    .textFieldStyle(.plain)
                    .accessibilityLabel("Main priorities")
                    .fixedSize(horizontal: false, vertical: true)
                    .focused($priorityIsFocused)
                    .onChange(of: priorityIsFocused) { _, focused in
                        if focused { formattingSession.clear() }
                    }
            } else {
                BookSectionHeading(heading: .notes, appearance: appearance)
                DiaryTextEditor(title: "Daily notes", text: $note.notes, formatting: $note.notesFormatting,
                                appearance: appearance)
            }
        }
        .onChange(of: note) { _, changed in
            var current = store.planningNote(for: changed.date, weekly: false)
            if priorities {
                current.priorities = changed.priorities
            } else {
                current.notes = changed.notes
                current.notesFormatting = changed.notesFormatting
            }
            store.put(current)
        }
    }
}
