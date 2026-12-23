import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct AcademicSubjectPicker: View {
    @Environment(LocalStore.self) private var store
    @Binding var subjectID: UUID?
    var topicID: Binding<UUID?>?

    var body: some View {
        Picker("Subject", selection: $subjectID) {
            Text("None").tag(UUID?.none)
            ForEach(store.all(StudySubject.self).sorted { $0.title < $1.title }) { Text($0.title).tag(Optional($0.id)) }
        }.onChange(of: subjectID) { _, _ in topicID?.wrappedValue = nil }
        if let topicID, let subject = store.get(StudySubject.self, subjectID) {
            Picker("Topic", selection: topicID) {
                Text("None").tag(UUID?.none)
                ForEach(subject.topics) { Text($0.title).tag(Optional($0.id)) }
            }
        }
    }
}

struct AcademicItemPicker: View {
    @Environment(LocalStore.self) private var store
    var title: String
    var kind: ResearchKind
    @Binding var selected: UUID?

    var body: some View {
        Picker(title, selection: $selected) {
            Text("None").tag(UUID?.none)
            ForEach(store.all(ResearchItem.self).filter { $0.kind == kind }.sorted { $0.title < $1.title }) {
                Text($0.title).tag(Optional($0.id))
            }
        }
    }
}

struct SubjectEditor: View {
    @Environment(LocalStore.self) private var store
    @State var subject: StudySubject
    @State private var task: WorkTask?

    var body: some View {
        HandbookEditSheet(title: "Study subject", valid: valid, save: { store.put(subject) }) {
            TextField("Name or course", text: $subject.title)
            ColorPicker("Subject color", selection: Binding(get: { subject.color.color },
                                                           set: { subject.color = BookColor($0) }), supportsOpacity: false)
            Toggle("Archived", isOn: $subject.archived)
            ForEach($subject.topics) { $topic in
                DisclosureGroup(topic.title.isEmpty ? "New topic" : topic.title) {
                    TextField("Topic", text: $topic.title)
                    TextField("Learning objectives", text: $topic.objective, axis: .vertical)
                    Toggle("Topic completed", isOn: $topic.completed)
                    ChecklistEditor(title: "Subtopics", items: $topic.subtopics)
                    DeleteButton(title: "topic") { subject.topics.removeAll { $0.id == topic.id } }
                }
            }
            Button("Add topic", systemImage: "plus") { subject.topics.append(Topic()) }
            OptionalDateField(title: "Next revision", date: $subject.revisionDate, includesTime: true)
            Button("Schedule revision in Planner", systemImage: "calendar.badge.plus") {
                if store.put(subject) {
                    let prior = store.all(WorkTask.self).first {
                        $0.subjectID == subject.id && $0.category == "Study revision" && !$0.completed
                    }
                    task = prior ?? WorkTask(title: "Revise \(subject.title)", category: "Study revision",
                                              due: subject.revisionDate, plannerDay: subject.revisionDate,
                                              subjectID: subject.id, academic: true)
                }
            }.disabled(!valid)
            NotebookPages(pages: $subject.pages, chapter: .study)
        }
        .textFieldStyle(.roundedBorder)
        .onChange(of: subject) { _, updated in if valid { store.put(updated) } }
        .sheet(item: $task) { TaskEditor(task: $0) }
    }

    private var valid: Bool { !subject.title.trimmed.isEmpty }
}

struct ResearchNotebookEditor: View {
    @Environment(LocalStore.self) private var store
    @State private var project: ResearchProject
    @State private var linked: ResearchItem?
    @State private var task: WorkTask?

    init(project: ResearchProject) {
        var draft = project
        if draft.notebook == nil { draft.notebook = ResearchNotebookData(stage: project.notebookStage) }
        _project = State(initialValue: draft)
    }

    private var notebook: Binding<ResearchNotebookData> {
        Binding(get: { project.notebook ?? ResearchNotebookData() }, set: { project.notebook = $0 })
    }
    private var valid: Bool { !project.title.trimmed.isEmpty }

    var body: some View {
        HandbookEditSheet(title: "Research notebook", valid: valid, save: { store.saveResearchNotebook(project) }) {
            TextField("Research title", text: $project.title)
            TextField("Area of research", text: $project.field)
            Picker("Stage", selection: notebook.stage) { ForEach(ResearchStage.allCases) { Text($0.rawValue).tag($0) } }
            Toggle("Bookmark notebook", isOn: notebook.bookmarked)
            OptionalDateField(title: "Research target date", date: $project.due)
            TextField("Next steps", text: notebook.nextSteps, axis: .vertical)
            if !project.notes.isEmpty { NotesField(title: "Original project notes", text: $project.notes) }
            HStack {
                Button("Add research notes", systemImage: "square.and.pencil") {
                    notebook.wrappedValue.pages.append(.page("Research notes", HandbookChapter.researchNoteFields))
                }
                Menu("Add linked record", systemImage: "plus") {
                    ForEach([ResearchKind.milestone, .experiment, .paper, .manuscript, .review, .coding]) { kind in
                        Button(kind.rawValue) { linked = ResearchItem(projectID: project.id, kind: kind) }
                    }
                    Button("Academic task") { task = WorkTask(projectID: project.id, academic: true) }
                }.disabled(!valid)
            }
            linkedRecords
            NotebookPages(pages: notebook.pages, chapter: .research)
            let changes = store.get(ResearchProject.self, project.id)?.notebook?.progress ?? []
            if !changes.isEmpty {
                DisclosureGroup("Stage history") {
                    ForEach(changes.reversed()) { Text("\($0.date.formatted(date: .abbreviated, time: .shortened)) · \($0.stage.rawValue)") }
                }
            }
        }
        .textFieldStyle(.roundedBorder)
        .onChange(of: project) { _, updated in if valid { _ = store.saveResearchNotebook(updated) } }
        .sheet(item: $linked) { AcademicRecordEditor(item: $0) }
        .sheet(item: $task) { TaskEditor(task: $0) }
    }

    private var linkedRecords: some View {
        let tasks = store.all(WorkTask.self).filter { $0.projectID == project.id }
        let items = store.all(ResearchItem.self).filter {
            $0.projectID == project.id || $0.academic?.paper?.notebooks.contains(project.id) == true
        }
        let sessions = store.all(StudySession.self).filter { $0.projectID == project.id }
        return DisclosureGroup("Milestones, tasks, papers and manuscripts") {
            Text("\(items.filter { $0.status == .done }.count)/\(items.count) items complete · \(tasks.filter(\.completed).count)/\(tasks.count) tasks complete")
            Text("\(number(tasks.reduce(0) { $0 + $1.estimatedMinutes })) estimated minutes · \(number(tasks.reduce(0) { $0 + $1.actualMinutes })) task minutes · \(number(sessions.reduce(0) { $0 + $1.minutes })) session minutes")
            ForEach(items) { item in
                Button { linked = item } label: {
                    Label("\(item.title) · \(item.kind.rawValue)", systemImage: item.kind.icon)
                }.buttonStyle(.borderless)
                if let progress = item.academic?.manuscript?.progress {
                    ProgressView(value: progress, total: 100).accessibilityLabel("\(item.title) progress")
                }
            }
            ForEach(tasks) { value in
                Button(value.title) { task = value }.buttonStyle(.borderless)
            }
        }
    }
}

struct AcademicRecordEditor: View {
    @Environment(LocalStore.self) private var store
    @State private var item: ResearchItem
    @State private var task: WorkTask?
    @State private var session: StudySession?

    init(item: ResearchItem) {
        var draft = item
        var data = item.academic ?? AcademicItemData()
        switch item.kind {
        case .paper:
            if data.paper == nil {
                data.paper = PaperData(doi: item.reference.lowercased().hasPrefix("10.") ? item.reference : "",
                                       status: item.readingStatus)
            }
        case .manuscript:
            if data.manuscript == nil {
                data.manuscript = ManuscriptData(sections: ["Abstract", "Introduction", "Related work", "Methodology",
                                                            "Experimental results", "Discussion", "Conclusion", "References"]
                    .map { ManuscriptPart(title: $0) })
            }
        case .conference, .submission:
            if data.deadline == nil {
                data.deadline = DeadlineData(type: item.kind == .conference ? .conference : .full,
                                             status: item.status == .done ? .complete : .preparing)
            }
        case .meeting: if data.meeting == nil { data.meeting = MeetingData(date: item.createdAt, followUp: item.due) }
        default: break
        }
        draft.academic = data
        _item = State(initialValue: draft)
    }

    private var data: Binding<AcademicItemData> {
        Binding(get: { item.academic ?? AcademicItemData() }, set: { item.academic = $0 })
    }
    private var valid: Bool { !item.title.trimmed.isEmpty }
    private var chapter: HandbookChapter {
        switch item.kind {
        case .paper: .papers
        case .manuscript: .manuscripts
        case .conference, .submission: .deadlines
        case .meeting: .meetings
        default: .research
        }
    }

    var body: some View {
        HandbookEditSheet(title: item.kind.rawValue, valid: valid, save: { store.saveAcademicItem(item) }) {
            TextField("Title", text: $item.title)
            ProjectPicker(projectID: $item.projectID)
            Toggle("Bookmark", isOn: optional(data.bookmarked))
            Toggle("Archived", isOn: optional(data.archived))
            if data.wrappedValue.paper != nil { paperFields(details(data.paper, PaperData())) }
            if data.wrappedValue.manuscript != nil { manuscriptFields(details(data.manuscript, ManuscriptData())) }
            if data.wrappedValue.deadline != nil { deadlineFields(details(data.deadline, DeadlineData())) }
            if data.wrappedValue.meeting != nil { meetingFields(details(data.meeting, MeetingData())) }
            if [.experiment, .review, .milestone, .coding].contains(item.kind) { projectFields }
            if data.wrappedValue.paper == nil && data.wrappedValue.deadline == nil {
                Picker("Status", selection: $item.status) { ForEach(WorkStatus.allCases) { Text($0.rawValue).tag($0) } }
            }
            if data.wrappedValue.deadline == nil && data.wrappedValue.meeting == nil {
                OptionalDateField(title: "Deadline", date: $item.due, includesTime: true)
                if item.due != nil {
                    Toggle("Mute deadline reminder", isOn: optional($item.muteReminder))
                }
            }
            TextField("Reference", text: $item.reference)
            TextField("Stage or revision", text: $item.stage)
            if item.kind == .review || item.kind == .manuscript {
                TextField("Recorded count", value: $item.unitsDone, format: .number)
                TextField("Target count", value: $item.unitsTarget, format: .number)
            }
            if !item.notes.isEmpty || item.kind == .submission || item.kind == .conference {
                ModuleRichNotes(title: item.kind == .submission || item.kind == .conference ? "Submission notes" : "Original notes",
                                appearance: store.handbookStyle, text: $item.notes, formatting: data.notesFormatting)
            }
            if item.kind != .meeting { ChecklistEditor(title: "Checklist", items: $item.checklist) }
            NotebookPages(pages: data.pages, chapter: chapter)
            taskLinks
        }
        .textFieldStyle(.roundedBorder)
        .onChange(of: item) { _, updated in if valid { _ = store.saveAcademicItem(updated) } }
        .sheet(item: $task) { TaskEditor(task: $0) }
        .sheet(item: $session) { StudyEditor(session: $0) }
    }

    private func paperFields(_ paper: Binding<PaperData>) -> some View {
        Group {
            TextField("Authors", text: paper.authors, prompt: Text("Separate authors with semicolons"))
            TextField("Publication year", value: paper.year, format: .number.grouping(.never))
            TextField("Conference or journal", text: paper.venue)
            TextField("Publisher", text: paper.publisher)
            HStack {
                optionalText("Volume", paper.volume)
                optionalText("Issue", paper.issue)
                optionalText("Pages", paper.pages)
            }
            TextField("DOI", text: paper.doi)
            TextField("Website URL", text: paper.website)
            TextField("Citation key", text: paper.citationKey)
            TextField("Keywords", text: paper.keywords)
            TextField("Tags", text: paper.tags)
            TextField("Abstract", text: paper.abstract, axis: .vertical)
            Picker("Reading status", selection: paper.status) {
                ForEach(PaperReadingStatus.allCases) { Text($0.rawValue).tag($0) }
            }.onChange(of: paper.wrappedValue.status) { _, status in
                if status == .completed { paper.wrappedValue.progress = 100 }
            }
            Picker("Reading priority", selection: paper.priority) { ForEach(Priority.allCases) { Text($0.rawValue).tag($0) } }
            Slider(value: paper.progress, in: 0...100) { Text("Reading \(number(paper.wrappedValue.progress))%") }
            Toggle("Favorite", isOn: paper.favorite)
            LabeledContent("Date added", value: item.createdAt.formatted(date: .abbreviated, time: .omitted))
            HStack {
                Button("Reference local PDF", systemImage: "doc.badge.plus") {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.pdf]
                    guard panel.runModal() == .OK, let url = panel.url else { return }
                    paper.wrappedValue.pdfPath = url.path
                    paper.wrappedValue.pdfBookmark = try? url.bookmarkData(options: .minimalBookmark)
                }
                if paper.wrappedValue.pdfPath != nil {
                    Button("Open PDF externally", systemImage: "arrow.up.forward.app") { openAcademicPDF(paper.wrappedValue) }
                    Button("Remove reference") { paper.wrappedValue.pdfPath = nil; paper.wrappedValue.pdfBookmark = nil }
                }
            }
            relationships(paper)
            DisclosureGroup("Quotations") {
                ForEach(paper.quotations) { quote in
                    TextField("Page reference", text: quote.page)
                    TextField("Quotation", text: quote.text, axis: .vertical)
                    DeleteButton(title: "quotation") {
                        paper.wrappedValue.quotations.removeAll { $0.id == quote.wrappedValue.id }
                    }
                }
                Button("Add quotation") { paper.wrappedValue.quotations.append(PaperQuotation()) }
            }
            Button("Log reading session", systemImage: "clock") {
                if store.saveAcademicItem(item) { session = StudySession(title: item.title, projectID: item.projectID, paperID: item.id) }
            }.disabled(!valid)
            DisclosureGroup("Reading history") {
                ForEach(store.all(StudySession.self).filter { $0.paperID == item.id }.sorted { $0.startedAt > $1.startedAt }) { value in
                    Button("\(value.startedAt.formatted(date: .abbreviated, time: .shortened)) · \(number(value.minutes)) min") {
                        session = value
                    }
                }
            }
        }
    }

    private func relationships(_ paper: Binding<PaperData>) -> some View {
        DisclosureGroup("Linked notebooks and manuscripts") {
            ForEach(store.all(ResearchProject.self)) { notebook in
                Toggle(notebook.title, isOn: membership(notebook.id, paper.notebooks))
            }
            ForEach(store.all(ResearchItem.self).filter { $0.kind == .manuscript }) { manuscript in
                Toggle(manuscript.title, isOn: membership(manuscript.id, paper.manuscripts))
            }
        }
    }

    private func manuscriptFields(_ draft: Binding<ManuscriptData>) -> some View {
        Group {
            TextField("Authors and collaborators", text: draft.authors)
            TextField("Target conference or journal", text: draft.venue)
            Picker("Submission status", selection: draft.submission) { ForEach(SubmissionStatus.allCases) { Text($0.rawValue).tag($0) } }
            if let progress = draft.wrappedValue.progress {
                ProgressView(value: progress, total: 100) { Text("Overall writing progress \(number(progress))%") }
            }
            ForEach(draft.sections) { part in ManuscriptPartEditor(part: part, onRemove: {
                draft.wrappedValue.sections.removeAll { $0.id == part.wrappedValue.id }
            }) }
            Button("Add section", systemImage: "plus") { draft.wrappedValue.sections.append(ManuscriptPart(title: "")) }
            DisclosureGroup("Revision history and feedback") {
                ForEach(draft.revisions) { revision in
                    DatePicker("Revision date", selection: revision.date, displayedComponents: .date)
                    TextField("Revision", text: revision.title)
                    TextField("Advisor feedback", text: revision.feedback, axis: .vertical)
                    TextField("Reviewer comments", text: revision.comments, axis: .vertical)
                    TextField("Responses", text: revision.response, axis: .vertical)
                    Divider()
                }
                Button("Record revision") { draft.wrappedValue.revisions.append(ManuscriptRevision()) }
            }
            DisclosureGroup("Associated references") {
                ForEach(store.all(ResearchItem.self).filter { $0.kind == .paper }) { paper in
                    Toggle(paper.title, isOn: membership(paper.id, draft.paperIDs))
                    if paper.academic?.paper?.manuscripts.contains(item.id) == true {
                        Text("Linked from Paper Library").foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func deadlineFields(_ deadline: Binding<DeadlineData>) -> some View {
        Group {
            TextField("Conference or journal", text: deadline.venue)
            TextField("Website", text: deadline.website)
            AcademicItemPicker(title: "Manuscript", kind: .manuscript, selected: deadline.manuscriptID)
            Picker("Deadline type", selection: deadline.type) { ForEach(PaperDeadlineType.allCases) { Text($0.rawValue).tag($0) } }
            if deadline.wrappedValue.type == .custom { TextField("Type", text: deadline.customType) }
            Picker("Submission status", selection: deadline.status) { ForEach(SubmissionStatus.allCases) { Text($0.rawValue).tag($0) } }
            Picker("Deadline time zone", selection: deadline.zone) {
                ForEach(Array(Set(TimeZone.knownTimeZoneIdentifiers + [deadline.wrappedValue.zone])).sorted(), id: \.self) { Text($0).tag($0) }
            }
            OptionalDateField(title: "Exact deadline", date: $item.due, includesTime: true)
                .environment(\.timeZone, TimeZone(identifier: deadline.wrappedValue.zone) ?? .current)
            ColorPicker("Deadline color", selection: Binding(get: { deadline.wrappedValue.color.color },
                        set: { deadline.wrappedValue.color = BookColor($0) }), supportsOpacity: false)
            DeadlineAlertFields(alerts: deadline.alerts, zone: TimeZone(identifier: deadline.wrappedValue.zone) ?? .current,
                                deadline: item.due, muted: optional($item.muteReminder))
            if let history = store.get(ResearchItem.self, item.id)?.academic?.deadline?.stateHistory, !history.isEmpty {
                DisclosureGroup("Submission history") {
                    ForEach(history.reversed()) { change in
                        Text("\(change.date.formatted(date: .abbreviated, time: .shortened)) · \(change.status.rawValue)")
                    }
                }
            }
        }
    }

    private func meetingFields(_ meeting: Binding<MeetingData>) -> some View {
        Group {
            DatePicker("Meeting time", selection: meeting.date)
            TextField("Participants", text: meeting.attendees)
            AcademicItemPicker(title: "Manuscript", kind: .manuscript, selected: meeting.manuscriptID)
            OptionalDateField(title: "Follow-up date", date: meeting.followUp, includesTime: true)
            ForEach($item.checklist) { $action in
                HStack {
                    if let linked = store.get(WorkTask.self, action.taskID) {
                        Button(linked.title) { task = linked }
                        Spacer()
                        Text(linked.completed ? "Completed" : "Linked to Planner").foregroundStyle(.secondary)
                    } else {
                        Toggle("Completed", isOn: $action.complete).labelsHidden()
                        TextField("Action item", text: $action.title)
                        Button("Create Planner task") {
                            guard store.saveAcademicItem(item),
                                  let id = store.linkMeetingAction(meeting: item, actionID: action.id) else { return }
                            action.taskID = id
                            task = store.get(WorkTask.self, id)
                        }.disabled(action.title.trimmed.isEmpty || !valid)
                    }
                }
            }
            Button("Add action item", systemImage: "plus") { item.checklist.append(CheckItem()) }
        }
    }

    private var projectFields: some View {
        Group {
            OptionalDateField(title: "Activity date", date: data.activityDate, includesTime: true)
            TextField("Estimated minutes", value: data.estimatedMinutes, format: .number)
            TextField("Actual minutes", value: data.actualMinutes, format: .number)
            if item.kind == .experiment {
                Button("Add experiment register", systemImage: "plus") {
                    data.wrappedValue.pages.append(.page("Experiment", HandbookChapter.experimentFields))
                }
            }
        }
    }

    private var taskLinks: some View {
        let tasks = store.all(WorkTask.self).filter { $0.researchItemID == item.id }
        return DisclosureGroup("Academic tasks") {
            if item.kind == .milestone && !tasks.isEmpty {
                let done = tasks.filter(\.completed).count
                ProgressView(value: Double(done), total: Double(tasks.count)) {
                    Text("\(done)/\(tasks.count) linked tasks complete")
                }
            }
            ForEach(tasks) { value in Button(value.title) { task = value } }
            Button(item.kind == .paper ? "Schedule paper reading" : "Add linked Planner task", systemImage: "calendar.badge.plus") {
                if store.saveAcademicItem(item) {
                    task = WorkTask(title: item.kind == .paper ? "Read \(item.title)" : "", category: item.kind == .paper ? "Paper reading" : "Academic",
                                    projectID: item.projectID, researchItemID: item.id, academic: true)
                }
            }.disabled(!valid)
        }
    }

    private func optionalText(_ title: String, _ binding: Binding<String?>) -> some View {
        TextField(title, text: Binding(get: { binding.wrappedValue ?? "" }, set: { binding.wrappedValue = $0 }))
    }

    private func optional(_ binding: Binding<Bool?>) -> Binding<Bool> {
        Binding(get: { binding.wrappedValue ?? false }, set: { binding.wrappedValue = $0 })
    }

    private func details<T>(_ binding: Binding<T?>, _ defaultValue: T) -> Binding<T> {
        Binding(get: { binding.wrappedValue ?? defaultValue }, set: { binding.wrappedValue = $0 })
    }

    private func membership(_ id: UUID, _ ids: Binding<[UUID]>) -> Binding<Bool> {
        Binding(get: { ids.wrappedValue.contains(id) }, set: { selected in
            if selected { ids.wrappedValue.append(id) } else { ids.wrappedValue.removeAll { $0 == id } }
        })
    }

    private func openAcademicPDF(_ paper: PaperData) {
        var stale = false
        let stored = paper.pdfBookmark.flatMap { try? URL(resolvingBookmarkData: $0, bookmarkDataIsStale: &stale) }
        let url = stored ?? paper.pdfPath.map { URL(fileURLWithPath: $0) }
        guard let url, NSWorkspace.shared.open(url) else {
            store.errorMessage = "The referenced PDF could not be opened. Select its location again."
            return
        }
    }
}

private struct ManuscriptPartEditor: View {
    @Binding var part: ManuscriptPart
    var onRemove: () -> Void

    var body: some View {
        DisclosureGroup(part.title.isEmpty ? "Untitled section" : part.title) {
            TextField("Section title", text: $part.title)
            Picker("Status", selection: $part.status) { ForEach(WorkStatus.allCases) { Text($0.rawValue).tag($0) } }
            Slider(value: $part.progress, in: 0...100) { Text("\(number(part.progress))% complete") }
            ProgressView(value: part.effectiveProgress, total: 100)
            HStack {
                TextField("Word count", value: $part.words, format: .number)
                TextField("Word target", value: $part.target, format: .number)
            }
            ForEach($part.subsections) { child in
                ManuscriptPartEditor(part: child, onRemove: { part.subsections.removeAll { $0.id == child.wrappedValue.id } })
            }
            HStack {
                Button("Add subsection", systemImage: "plus") { part.subsections.append(ManuscriptPart(title: "")) }
                DeleteButton(title: "section", action: onRemove)
            }
        }
    }
}
