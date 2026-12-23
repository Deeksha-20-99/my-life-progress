import SwiftUI

struct AcademicHandbook: View {
    @Environment(LocalStore.self) private var store
    @State private var chapter = HandbookChapter.study
    @State private var search = ""
    @State private var settings = false
    @State private var bookmarks = false
    @State private var reminders = false
    @State private var archived = false
    @State private var subject: StudySubject?
    @State private var notebook: ResearchProject?
    @State private var item: ResearchItem?
    @State private var session: StudySession?
    @State private var task: WorkTask?
    @State private var status = AcademicTaskStatus.all
    @State private var sort = AcademicSort.deadline
    @State private var taskQuery = ""
    @State private var selectedNotebook: UUID?

    var body: some View {
        let appearance = store.handbookStyle
        let current = store.handbookContents.first { $0.chapter == chapter } ?? chapter.setting
        WellnessPage(title: "Academic Handbook", appearance: appearance) {
            Button("Handbook settings", systemImage: "paintpalette") { settings = true }.font(.body)
        } content: {
            contents
            HStack {
                TextField("Search Academic Handbook", text: $search).textFieldStyle(.roundedBorder)
                Toggle("Bookmarks", isOn: $bookmarks).toggleStyle(.button)
                Toggle("Show archived", isOn: $archived)
            }
            if !search.trimmed.isEmpty || bookmarks { results }
            else {
                WellnessSection(heading: current.heading, appearance: appearance) {
                    switch chapter {
                    case .study: study
                    case .research: research
                    case .papers: PaperLibraryView(edit: { item = $0 }, showArchived: archived)
                    case .manuscripts: register(kind: [.manuscript], new: .manuscript)
                    case .tasks: tasks
                    case .deadlines: deadlines
                    case .meetings: register(kind: [.meeting], new: .meeting)
                    }
                }
            }
        }
        .sheet(item: $subject) { SubjectEditor(subject: $0) }
        .sheet(item: $notebook) { ResearchNotebookEditor(project: $0) }
        .sheet(item: $item) { AcademicRecordEditor(item: $0) }
        .sheet(item: $session) { StudyEditor(session: $0) }
        .sheet(item: $task) { TaskEditor(task: $0) }
        .sheet(isPresented: $settings) {
            HandbookSettings(chapters: store.handbookContents, appearance: appearance)
        }
        .sheet(isPresented: $reminders) { AcademicReminderPanel() }
    }

    private var contents: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(store.handbookContents) { setting in
                    Button {
                        chapter = setting.chapter
                        search = ""
                        bookmarks = false
                    } label: {
                        Text(setting.title).padding(.horizontal, 8).padding(.vertical, 5)
                            .background(setting.color.color.opacity(chapter == setting.chapter ? 0.85 : 0.35),
                                        in: RoundedRectangle(cornerRadius: 4))
                    }.buttonStyle(.plain)
                        .accessibilityAddTraits(chapter == setting.chapter ? .isSelected : [])
                }
            }
        }.accessibilityLabel("Table of contents")
    }

    private var results: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(store.all(StudySubject.self).filter {
                ("\($0.title) \($0.pages.map(\.searchable).joined(separator: " "))").matches(search)
                    && (!bookmarks || $0.pages.contains(where: \.bookmarked))
            }) { value in Button(value.title, systemImage: "book") { subject = value } }
            ForEach(store.all(ResearchProject.self).filter {
                ("\($0.title) \($0.notes) \($0.notebook?.pages.map(\.searchable).joined(separator: " ") ?? "")").matches(search)
                    && (!bookmarks || $0.notebook?.bookmarked == true || $0.notebook?.pages.contains(where: \.bookmarked) == true)
            }) { value in Button(value.title, systemImage: "book.closed") { notebook = value } }
            ForEach(store.all(ResearchItem.self).filter {
                $0.academicSearchText.matches(search)
                    && (!bookmarks || $0.academic?.bookmarked == true || $0.academic?.pages.contains(where: \.bookmarked) == true)
            }) { value in Button(value.title, systemImage: value.kind.icon) { item = value } }
            if !bookmarks {
                ForEach(academicTasks.filter { "\($0.title) \($0.notes) \($0.tags)".matches(search) }) {
                    value in Button(value.title, systemImage: "checklist") { task = value }
                }
            }
        }.buttonStyle(.borderless)
    }

    private var study: some View {
        let subjects = store.all(StudySubject.self).filter { archived || !$0.archived }.sorted { $0.title < $1.title }
        let sessions = store.all(StudySession.self).filter(\.isStudy)
            .sorted { $0.startedAt > $1.startedAt }
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button("New subject", systemImage: "plus") { subject = StudySubject() }
                Button("Log study session", systemImage: "clock") { session = StudySession() }
                Button("Schedule study", systemImage: "calendar.badge.plus") { task = WorkTask(category: "Study", academic: true) }
            }
            ForEach(subjects) { value in
                HStack {
                    Button(value.title, systemImage: "book") { subject = value }.foregroundStyle(value.color.color)
                    Spacer()
                    if let progress = value.progress {
                        ProgressView(value: progress).frame(maxWidth: 155)
                        Text("\(number(progress * 100))%")
                    }
                    if let due = value.revisionDate { Text(due.formatted(date: .abbreviated, time: .omitted)).foregroundStyle(.secondary) }
                }.buttonStyle(.borderless)
            }
            DisclosureGroup("Focus and Pomodoro timer") { FocusTimerView() }
            DisclosureGroup("Study history") {
                ForEach(sessions) { value in
                    HStack {
                        Button(value.title) { session = value }.buttonStyle(.borderless)
                        Spacer()
                        Text(value.startedAt.formatted(date: .abbreviated, time: .shortened))
                        Text("\(number(value.minutes)) min")
                        if let estimate = value.estimatedMinutes { Text("\(number(estimate)) planned").foregroundStyle(.secondary) }
                        DeleteButton(title: value.title) { store.remove(value) }
                    }
                }
            }
        }
    }

    private var research: some View {
        let projects = store.all(ResearchProject.self).filter { archived || $0.notebookStage != .archived }.sorted { $0.title < $1.title }
        let entries = store.all(ResearchItem.self).filter { value in
            [.milestone, .experiment, .review, .coding].contains(value.kind)
                && (archived || value.academic?.archived != true)
                && (selectedNotebook == nil || value.projectID == selectedNotebook)
        }.sorted { $0.title < $1.title }
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button("New research notebook", systemImage: "plus") {
                    notebook = ResearchProject(notebook: ResearchNotebookData(stage: .idea))
                }
                Menu("Add research entry", systemImage: "plus") {
                    ForEach([ResearchKind.milestone, .experiment, .review, .coding]) { kind in
                        Button(kind.rawValue) { item = ResearchItem(projectID: selectedNotebook, kind: kind) }
                    }
                }
                Button("Log research session", systemImage: "clock") { session = StudySession(projectID: selectedNotebook) }
                    .disabled(selectedNotebook == nil)
            }
            Picker("Notebook", selection: $selectedNotebook) {
                Text("All").tag(UUID?.none)
                ForEach(projects) { Text($0.title).tag(Optional($0.id)) }
            }
            ForEach(projects) { project in
                HStack {
                    Button(project.title, systemImage: "book.closed") { notebook = project }.buttonStyle(.borderless).bold()
                    Spacer()
                    Text(project.notebookStage.rawValue).foregroundStyle(.secondary)
                }
            }
            Divider()
            recordRows(entries)
            DisclosureGroup("Research sessions") {
                ForEach(store.all(StudySession.self).filter { $0.isResearch
                    && (selectedNotebook == nil || $0.projectID == selectedNotebook) }.sorted { $0.startedAt > $1.startedAt }) { value in
                    HStack {
                        Button(value.title) { session = value }.buttonStyle(.borderless)
                        Text(value.startedAt.formatted(date: .abbreviated, time: .shortened))
                        Spacer()
                        Text("\(number(value.minutes)) min")
                        DeleteButton(title: value.title) { store.remove(value) }
                    }
                }
            }
        }
    }

    private func register(kind: [ResearchKind], new: ResearchKind) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Button("Add \(new.rawValue.lowercased())", systemImage: "plus") { item = ResearchItem(kind: new) }
            recordRows(sorted(store.all(ResearchItem.self).filter { kind.contains($0.kind) && (archived || $0.academic?.archived != true) }))
        }
    }

    private func recordRows(_ values: [ResearchItem]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(values) { value in
                HStack {
                    Button(value.title, systemImage: value.kind.icon) { item = value }.buttonStyle(.borderless)
                    Spacer()
                    if let progress = value.academic?.manuscript?.progress {
                        ProgressView(value: progress, total: 100).frame(maxWidth: 115)
                    }
                    if let date = value.academic?.meeting?.date ?? value.due {
                        Text(date.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.secondary)
                    }
                    Text(value.status.rawValue)
                }
                Divider()
            }
        }
    }

    private var deadlines: some View {
        let values = sorted(store.all(ResearchItem.self).filter {
            [.conference, .submission].contains($0.kind) && (archived || $0.academic?.archived != true)
        })
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button("Add deadline", systemImage: "plus") { item = ResearchItem(kind: .submission) }
                Button("Reminders", systemImage: "bell") { reminders = true }
                sortPicker
            }
            TextField("Filter by deadline or venue", text: $deadlineQuery).textFieldStyle(.roundedBorder)
            deadlineGroup("Upcoming and overdue", values.filter { $0.status != .done && deadlineMatches($0) })
            deadlineGroup("Completed submissions", values.filter { $0.status == .done && deadlineMatches($0) })
        }
    }

    @State private var deadlineQuery = ""
    private func deadlineMatches(_ item: ResearchItem) -> Bool {
        "\(item.title) \(item.academic?.deadline?.venue ?? "") \(item.academic?.deadline?.status.rawValue ?? "")"
            .matches(deadlineQuery)
    }

    private func deadlineGroup(_ title: String, _ values: [ResearchItem]) -> some View {
        DisclosureGroup(title) {
            ForEach(values) { value in
                let deadline = value.academic?.deadline
                let zone = deadline.flatMap { TimeZone(identifier: $0.zone) } ?? .current
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Button(value.title) { item = value }.buttonStyle(.borderless).bold()
                        Text([deadline?.venue, deadline?.type == .custom ? deadline?.customType : deadline?.type.rawValue,
                              deadline?.status.rawValue].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    }
                    Spacer()
                    if let due = value.due {
                        let seconds = due.timeIntervalSinceNow
                        let remaining = Int(ceil(abs(seconds) / 86400))
                        VStack(alignment: .trailing) {
                            Text(due.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, timeZone: zone)))
                            Text(zone.identifier).foregroundStyle(.secondary)
                            if value.status != .done {
                                Text(seconds < 0 ? "\(remaining) days overdue" : "\(remaining) days left")
                                    .foregroundStyle(seconds < 0 ? .red : (remaining <= 7 ? .orange : .secondary))
                            }
                        }
                    }
                }.foregroundStyle(deadline?.color.color ?? store.handbookStyle.ink.color)
                Divider()
            }
        }
    }

    private var academicTasks: [WorkTask] {
        store.all(WorkTask.self).filter { $0.academic == true || $0.projectID != nil || $0.researchItemID != nil || $0.subjectID != nil }
    }

    private var tasks: some View {
        let records = academicTasks.filter { status.matches($0) && "\($0.title) \($0.notes) \($0.tags)".matches(taskQuery) }
        let values = records.sorted { a, b in
            switch sort {
            case .title: return a.title.localizedStandardCompare(b.title) == .orderedAscending
            case .date: return a.createdAt > b.createdAt
            case .deadline: return WorkTask.ordered(a, b)
            }
        }
        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Button("New academic task", systemImage: "plus") { task = WorkTask(academic: true) }
                Picker("Status", selection: $status) { ForEach(AcademicTaskStatus.allCases) { Text($0.rawValue).tag($0) } }
                sortPicker
            }
            TextField("Search academic tasks", text: $taskQuery).textFieldStyle(.roundedBorder)
            ForEach(values) { value in
                ViewThatFits(in: .horizontal) {
                    HStack { taskActions(value); Spacer(); taskInformation(value) }
                    VStack(alignment: .leading, spacing: 4) { taskActions(value); taskInformation(value) }
                }.buttonStyle(.borderless)
                Divider()
            }
        }
    }

    private func taskActions(_ value: WorkTask) -> some View {
        HStack {
            Button(value.completed ? "Reopen" : "Complete", systemImage: value.completed ? "checkmark.square.fill" : "square") {
                store.toggleTask(value)
            }.labelStyle(.iconOnly)
            Button(value.title) { task = value }.strikethrough(value.completed)
            if !value.checklist.isEmpty { Text("\(value.checklist.filter(\.complete).count)/\(value.checklist.count)") }
            if value.parentID == nil {
                Button("Subtask", systemImage: "plus.square.on.square") {
                    task = WorkTask(priority: value.priority, parentID: value.id, goalID: value.goalID, projectID: value.projectID,
                                    researchItemID: value.researchItemID, subjectID: value.subjectID, academic: true)
                }.labelStyle(.iconOnly)
            }
        }
    }

    private func taskInformation(_ value: WorkTask) -> some View {
        Text([value.priority.rawValue, AcademicTaskStatus.label(value),
              value.due?.formatted(date: .abbreviated, time: .shortened) ?? "",
              "\(number(value.estimatedMinutes)) / \(number(value.actualMinutes)) min"].filter { !$0.isEmpty }.joined(separator: " · "))
            .foregroundStyle(.secondary)
    }

    private var sortPicker: some View {
        Picker("Sort", selection: $sort) { ForEach(AcademicSort.allCases) { Text($0.rawValue).tag($0) } }
    }

    private func sorted(_ records: [ResearchItem]) -> [ResearchItem] {
        records.sorted {
            switch sort {
            case .title: $0.title.localizedStandardCompare($1.title) == .orderedAscending
            case .date: $0.createdAt > $1.createdAt
            case .deadline: ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture)
            }
        }
    }
}

private enum AcademicSort: String, CaseIterable, Identifiable {
    case deadline = "Deadline", title = "Title", date = "Date added"
    var id: Self { self }
}

private enum AcademicTaskStatus: String, CaseIterable, Identifiable {
    case all = "All", pending = "Pending", active = "In progress", complete = "Completed", overdue = "Overdue"
    case unscheduled = "Unscheduled"
    var id: Self { self }
    func matches(_ task: WorkTask) -> Bool {
        switch self {
        case .all: true
        case .pending: !task.completed && task.startedWorkAt == nil
        case .active: !task.completed && task.startedWorkAt != nil
        case .complete: task.completed
        case .overdue: task.overdue(at: .now)
        case .unscheduled: !task.completed && task.calendarID == nil && task.plannerDay == nil && task.due == nil
        }
    }
    static func label(_ task: WorkTask) -> String {
        [Self.complete, .overdue, .active, .unscheduled, .pending].first { $0.matches(task) }?.rawValue ?? ""
    }
}

private struct HandbookSettings: View {
    @Environment(LocalStore.self) private var store
    @State var chapters: [HandbookChapterSetting]
    @State var appearance: BookAppearance

    var body: some View {
        EditSheet(title: "Academic Handbook settings", valid: chapters.allSatisfy { !$0.title.trimmed.isEmpty }) {
            var prefs = store.preferences
            prefs.handbookChapters = chapters
            prefs.handbookAppearance = appearance
            return store.put(prefs)
        } content: {
            Section("Chapters") {
                ForEach($chapters) { chapter in
                    HStack {
                        TextField(chapter.wrappedValue.chapter.rawValue, text: chapter.title)
                        ColorPicker("Color", selection: Binding(get: { chapter.wrappedValue.color.color },
                                    set: { chapter.wrappedValue.color = BookColor($0) }), supportsOpacity: false)
                        Button("Move up", systemImage: "chevron.up") { move(chapter.id, -1) }.labelStyle(.iconOnly)
                        Button("Move down", systemImage: "chevron.down") { move(chapter.id, 1) }.labelStyle(.iconOnly)
                    }
                }
            }
            WellnessAppearanceFields(appearance: $appearance, headings: chapters.map(\.heading) + [NotebookPages.heading])
        }
    }

    private func move(_ chapter: HandbookChapter, _ amount: Int) {
        guard let index = chapters.firstIndex(where: { $0.id == chapter }), chapters.indices.contains(index + amount) else { return }
        chapters.swapAt(index, index + amount)
    }
}
