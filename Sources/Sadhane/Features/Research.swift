import SwiftUI

enum WorkStatus: String, Codable, CaseIterable, Identifiable {
    case planned = "Planned", active = "In progress", done = "Completed"
    var id: Self { self }
}

struct ResearchProject: PlannerRecord {
    static let kind = "research-project"
    var id = UUID()
    var title = ""
    var field = ""
    var status: WorkStatus = .planned
    var due: Date?
    var notes = ""
    var notebook: ResearchNotebookData?
}

enum ResearchKind: String, Codable, CaseIterable, Identifiable {
    case milestone = "Milestone", paper = "Paper", review = "Literature review", manuscript = "Manuscript"
    case experiment = "Experiment", coding = "Coding task", conference = "Conference", submission = "Submission", meeting = "Meeting"
    var id: Self { self }

    var icon: String {
        switch self {
        case .milestone: "flag"
        case .paper: "doc.text"
        case .review: "books.vertical"
        case .manuscript: "pencil.and.outline"
        case .experiment: "flask"
        case .coding: "chevron.left.forwardslash.chevron.right"
        case .conference: "person.3"
        case .submission: "tray.and.arrow.up"
        case .meeting: "person.2"
        }
    }
}

struct CheckItem: Codable, Equatable, Identifiable {
    var id = UUID()
    var title = ""
    var complete = false
    var taskID: UUID?
}

struct ResearchItem: PlannerRecord {
    static let kind = "research-item"
    var id = UUID()
    var projectID: UUID?
    var title = ""
    var kind: ResearchKind = .paper
    var status: WorkStatus = .planned
    var createdAt = Date.now
    var due: Date?
    var muteReminder: Bool?
    var reference = ""
    var stage = ""
    var unitsDone: Int = 0
    var unitsTarget: Int = 0
    var notes = ""
    var checklist: [CheckItem] = []
    var academic: AcademicItemData?
}

struct StudySession: PlannerRecord {
    static let kind = "study-session"
    var id = UUID()
    var title = ""
    var projectID: UUID?
    var startedAt = Date.now
    var minutes: Double = 25
    var notes = ""
    var focus = false
    var subjectID: UUID?
    var topicID: UUID?
    var paperID: UUID?
    var estimatedMinutes: Double?
    var isStudy: Bool { paperID == nil && (subjectID != nil || projectID == nil) }
    var isResearch: Bool { paperID == nil && subjectID == nil && projectID != nil }
}

enum FocusPhase: String, Codable, Identifiable {
    case work = "Focus", rest = "Break"
    var id: Self { self }
}

struct FocusState: PlannerRecord {
    static let kind = "focus"
    static let key = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2))
    var id = Self.key
    var workMinutes = 25
    var restMinutes = 5
    var phase: FocusPhase = .work
    var projectID: UUID?
    var label = ""
    var startedAt: Date?
    var end: Date?
    var pausedFor: Double?
    var subjectID: UUID?
    var topicID: UUID?

    var isValidRecord: Bool {
        id == Self.key && (1...720).contains(workMinutes) && (1...120).contains(restMinutes)
            && (pausedFor.map { $0.isFinite && $0 >= 0 && $0 <= length } ?? true)
            && (end.map { abs($0.timeIntervalSinceReferenceDate) < 1e12 } ?? true)
    }

    var length: Double { Double(phase == .work ? workMinutes : restMinutes) * 60 }
    var active: Bool { startedAt != nil }
    var running: Bool { end != nil }

    func remaining(at date: Date) -> Double {
        if let end { return max(0, end.timeIntervalSince(date)) }
        return pausedFor ?? length
    }

    mutating func start(at date: Date) {
        let remaining = pausedFor ?? length
        if startedAt == nil { startedAt = date }
        end = date.addingTimeInterval(remaining)
        pausedFor = nil
    }

    mutating func pause(at date: Date) {
        pausedFor = remaining(at: date)
        end = nil
    }

    mutating func finishPhase() {
        startedAt = nil
        end = nil
        pausedFor = nil
        phase = phase == .work ? .rest : .work
    }

    mutating func reset() {
        startedAt = nil
        end = nil
        pausedFor = nil
        phase = .work
    }
}

extension LocalStore {
    var focusState: FocusState { self.get(FocusState.self, FocusState.key) ?? FocusState() }

    func finishFocus(expectedEnd: Date) {
        var timer = focusState
        guard timer.end == expectedEnd, let started = timer.startedAt else { return }
        let completed: StudySession? = timer.phase == .work ? StudySession(
            title: timer.label.trimmed.isEmpty ? "Focus session" : timer.label,
            projectID: timer.projectID, startedAt: started,
            minutes: Double(timer.workMinutes), focus: true, subjectID: timer.subjectID, topicID: timer.topicID,
            estimatedMinutes: Double(timer.workMinutes)
        ) : nil
        timer.finishPhase()
        if let completed { putTogether([timer, completed]) } else { put(timer) }
    }
}

struct FocusTimerView: View {
    @Environment(LocalStore.self) private var store
    @State private var editing = false

    var body: some View {
        let timer = store.focusState
        Surface(title: "Focus timer", icon: "timer", tint: .indigo) {
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                let seconds = Int(ceil(timer.remaining(at: timeline.date)))
                let clock = String(format: "%02d:%02d", seconds / 60, seconds % 60)
                Text(clock).font(.system(size: 39, weight: .medium, design: .monospaced))
                    .accessibilityLabel("\(seconds / 60) minutes and \(seconds % 60) seconds remaining")
            }
            Text(timer.phase.rawValue).foregroundStyle(.secondary)
            HStack {
                Button(timer.running ? "Pause" : (timer.active ? "Resume" : "Start \(timer.phase.rawValue.lowercased())")) {
                    var value = timer
                    if timer.running { value.pause(at: .now) } else { value.start(at: .now) }
                    store.put(value)
                }.buttonStyle(.borderedProminent)
                if timer.active || timer.phase == .rest {
                    Button("Reset") { var value = timer; value.reset(); store.put(value) }
                }
                Button("Timer settings", systemImage: "gearshape") { editing = true }
                    .labelStyle(.iconOnly).disabled(timer.active)
            }
        }
        .sheet(isPresented: $editing) { FocusEditor(timer: timer) }
    }
}

private struct FocusEditor: View {
    @Environment(LocalStore.self) private var store
    @State var timer: FocusState

    var body: some View {
        EditSheet(title: "Focus timer", valid: (1...720).contains(timer.workMinutes) && (1...120).contains(timer.restMinutes)) {
            store.put(timer)
        } content: {
            TextField("Focus minutes", value: $timer.workMinutes, format: .number)
            TextField("Break minutes", value: $timer.restMinutes, format: .number)
            TextField("Session label", text: $timer.label)
            AcademicSubjectPicker(subjectID: $timer.subjectID, topicID: $timer.topicID)
            ProjectPicker(projectID: $timer.projectID)
        }
    }
}

struct ProjectPicker: View {
    @Environment(LocalStore.self) private var store
    @Binding var projectID: UUID?

    var body: some View {
        Picker("Research notebook", selection: $projectID) {
            Text("None").tag(UUID?.none)
            ForEach(store.all(ResearchProject.self).sorted { $0.title < $1.title }) { item in
                Text(item.title).tag(Optional(item.id))
            }
            if let projectID, store.get(ResearchProject.self, projectID) == nil { Text("Unavailable notebook").tag(Optional(projectID)) }
        }
    }
}

struct StudyEditor: View {
    @Environment(LocalStore.self) private var store
    @State var session: StudySession

    var body: some View {
        EditSheet(title: "Study session", valid: !session.title.trimmed.isEmpty && session.minutes.isFinite && session.minutes > 0) {
            store.put(session)
        } content: {
            TextField("Title", text: $session.title)
            AcademicSubjectPicker(subjectID: $session.subjectID, topicID: $session.topicID)
            ProjectPicker(projectID: $session.projectID)
            AcademicItemPicker(title: "Paper", kind: .paper, selected: $session.paperID)
            DatePicker("Started at", selection: $session.startedAt)
            TextField("Estimated minutes", value: $session.estimatedMinutes, format: .number)
            TextField("Actual minutes", value: $session.minutes, format: .number)
            NotesField(title: "Notes", text: $session.notes)
        }
    }
}

struct ChecklistEditor: View {
    var title: String
    @Binding var items: [CheckItem]

    var body: some View {
        Section(title) {
            ForEach($items) { $item in
                HStack {
                    Toggle("Completed", isOn: $item.complete).labelsHidden()
                    TextField("Item", text: $item.title)
                    Button("Remove item", systemImage: "minus.circle") { items.removeAll { $0.id == item.id } }.labelStyle(.iconOnly)
                }
            }
            Button("Add item", systemImage: "plus") { items.append(CheckItem()) }
        }
    }
}
