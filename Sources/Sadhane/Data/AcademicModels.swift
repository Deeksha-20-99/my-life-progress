import Foundation

enum HandbookChapter: String, Codable, CaseIterable, Identifiable {
    case study = "Study", research = "Research Notebook", papers = "Paper Library", manuscripts = "Manuscripts"
    case tasks = "Things to Do", deadlines = "Paper Deadlines", meetings = "Meeting Notes"
    var id: Self { self }

    var setting: HandbookChapterSetting {
        let colors: [UInt32] = [0xFFF0A8, 0xCBE5FA, 0xD4EDC3, 0xE5D6FA, 0xFFD9C0, 0xF8CFE1, 0xBDE7DF]
        return HandbookChapterSetting(chapter: self, title: rawValue, color: BookColor(colors[Self.allCases.firstIndex(of: self) ?? 0]))
    }
}

struct HandbookChapterSetting: Codable, Equatable, Identifiable {
    var chapter: HandbookChapter
    var title: String
    var color: BookColor
    var id: HandbookChapter { chapter }
    var heading: BookHeading { BookHeading(id: "handbook.\(chapter.rawValue)", title: title, color: color) }
}

enum ResearchStage: String, Codable, CaseIterable, Identifiable {
    case idea = "New idea", exploring = "Exploring", planning = "Planning", active = "In progress"
    case writing = "Writing", completed = "Completed", held = "On hold", archived = "Archived"
    var id: Self { self }
    var workStatus: WorkStatus {
        switch self {
        case .completed: .done
        case .active, .writing: .active
        default: .planned
        }
    }
}

struct AcademicAttachment: Codable, Equatable, Identifiable {
    var id = UUID()
    var filename: String
    var contents: Data
}

struct AcademicField: Codable, Equatable, Identifiable {
    var id = UUID()
    var title: String
    var document = RecipeText()
}

struct AcademicTable: Codable, Equatable, Identifiable {
    var id = UUID()
    var title = ""
    var columns: [AcademicColumn] = []
    var rows: [AcademicRow] = []
}

struct AcademicColumn: Codable, Equatable, Identifiable {
    var id = UUID()
    var title: String
    var format: AcademicColumnType = .text
}

enum AcademicColumnType: String, Codable, CaseIterable, Identifiable {
    case text = "Text", number = "Number", link = "Link", notes = "Multiline"
    var id: Self { self }
}

struct AcademicRow: Codable, Equatable, Identifiable {
    var id = UUID()
    var paperID: UUID?
    var values: [UUID: String] = [:]
}

struct NotebookPage: Codable, Equatable, Identifiable {
    var id = UUID()
    var title = ""
    var date = Date.now
    var bookmarked = false
    var sections: [AcademicField] = []
    var attachments: [AcademicAttachment] = []
    var tables: [AcademicTable] = []
    var checklist: [CheckItem] = []

    var searchable: String {
        ([title] + sections.flatMap { [$0.title, $0.document.text] } + attachments.map(\.filename)).joined(separator: " ")
    }

    static func page(_ title: String, _ fields: [String]) -> Self {
        Self(title: title, sections: fields.map { AcademicField(title: $0) })
    }
}

struct HandbookTemplate: PlannerRecord {
    static let kind = "handbook-template"
    var id = UUID()
    var chapter: HandbookChapter
    var page: NotebookPage

    func newPage() -> NotebookPage {
        var copy = page
        copy.id = UUID()
        copy.date = .now
        copy.bookmarked = false
        return copy
    }
}

struct Topic: Codable, Equatable, Identifiable {
    var id = UUID()
    var title = ""
    var objective = ""
    var completed = false
    var subtopics: [CheckItem] = []
}

struct StudySubject: PlannerRecord {
    static let kind = "study-subject"
    var id = UUID()
    var title = ""
    var color = BookColor(0x5E8A72)
    var topics: [Topic] = []
    var pages: [NotebookPage] = []
    var revisionDate: Date?
    var archived = false

    var progress: Double? {
        let values = topics.flatMap { $0.subtopics.isEmpty ? [$0.completed] : $0.subtopics.map(\.complete) }
        return values.isEmpty ? nil : Double(values.filter { $0 }.count) / Double(values.count)
    }
}

struct NotebookStatusChange: Codable, Equatable, Identifiable {
    var id = UUID()
    var date = Date.now
    var stage: ResearchStage
}

struct ResearchNotebookData: Codable, Equatable {
    var stage = ResearchStage.idea
    var pages: [NotebookPage] = []
    var progress: [NotebookStatusChange] = []
    var nextSteps = ""
    var bookmarked = false
}

enum PaperReadingStatus: String, Codable, CaseIterable, Identifiable {
    case toRead = "To Read", reading = "Reading", completed = "Completed", revisit = "Revisit"
    var id: Self { self }
}

struct PaperData: Codable, Equatable {
    var authors = ""
    var year: Int?
    var venue = ""
    var publisher = ""
    var doi = ""
    var website = ""
    var abstract = ""
    var keywords = ""
    var citationKey = ""
    var pdfBookmark: Data?
    var pdfPath: String?
    var status = PaperReadingStatus.toRead
    var priority = Priority.normal
    var progress: Double = 0
    var tags = ""
    var favorite = false
    var notebooks: [UUID] = []
    var manuscripts: [UUID] = []
    var quotations: [PaperQuotation] = []
    var referenceType: String?
    var volume: String?
    var issue: String?
    var pages: String?
}

struct PaperQuotation: Codable, Equatable, Identifiable {
    var id = UUID()
    var text = ""
    var page = ""
}

struct LiteratureMatrix: PlannerRecord {
    static let kind = "literature-matrix"
    var id = UUID()
    var table = AcademicTable()
}

struct ResearchGap: PlannerRecord {
    static let kind = "research-gap"
    var id = UUID()
    var title = ""
    var paperID: UUID?
    var page = ""
    var tags = ""
    var solution = ""
    var question = ""
    var status = WorkStatus.planned
    var notebookID: UUID?
}

enum SubmissionStatus: String, Codable, CaseIterable, Identifiable {
    case preparing = "Preparing", submitted = "Submitted", accepted = "Accepted", revision = "Revision requested"
    case rejected = "Rejected", withdrawn = "Withdrawn", complete = "Complete"
    var id: Self { self }
}

struct ManuscriptPart: Codable, Equatable, Identifiable {
    var id = UUID()
    var title: String
    var status = WorkStatus.planned
    var progress: Double = 0
    var words = 0
    var target = 0
    var subsections: [ManuscriptPart] = []
    var effectiveProgress: Double {
        if !subsections.isEmpty && status != .done { return subsections.map(\.effectiveProgress).reduce(0, +) / Double(subsections.count) }
        return status == .done ? 100 : progress
    }
}

struct ManuscriptRevision: Codable, Equatable, Identifiable {
    var id = UUID()
    var date = Date.now
    var title = ""
    var feedback = ""
    var comments = ""
    var response = ""
}

struct ManuscriptData: Codable, Equatable {
    var authors = ""
    var venue = ""
    var submission = SubmissionStatus.preparing
    var sections: [ManuscriptPart] = []
    var revisions: [ManuscriptRevision] = []
    var paperIDs: [UUID] = []

    var progress: Double? {
        sections.isEmpty ? nil : sections.map(\.effectiveProgress).reduce(0, +) / Double(sections.count)
    }
}

enum PaperDeadlineType: String, Codable, CaseIterable, Identifiable {
    case abstract = "Abstract submission", full = "Full-paper submission", acceptance = "Acceptance notification"
    case revision = "Revision deadline", camera = "Camera-ready deadline", registration = "Registration deadline"
    case conference = "Conference dates", custom = "Custom deadline"
    var id: Self { self }
}

struct AcademicAlert: Codable, Equatable, Identifiable {
    var id = UUID()
    var date = Date.now
    var sound = true
    var snooze = 15
    var message = ""
}

struct DeadlineData: Codable, Equatable {
    var venue = ""
    var website = ""
    var manuscriptID: UUID?
    var type = PaperDeadlineType.full
    var customType = ""
    var status = SubmissionStatus.preparing
    var zone = TimeZone.current.identifier
    var color = BookColor(0xA6545C)
    var alerts: [AcademicAlert] = []
    var completionDate: Date?
    var stateHistory: [SubmissionChange] = []
}

struct SubmissionChange: Codable, Equatable, Identifiable {
    var id = UUID()
    var date = Date.now
    var status: SubmissionStatus
}

struct MeetingData: Codable, Equatable {
    var date = Date.now
    var attendees = ""
    var manuscriptID: UUID?
    var followUp: Date?
}

struct AcademicItemData: Codable, Equatable {
    var pages: [NotebookPage] = []
    var paper: PaperData?
    var manuscript: ManuscriptData?
    var deadline: DeadlineData?
    var meeting: MeetingData?
    var estimatedMinutes: Double?
    var actualMinutes: Double?
    var activityDate: Date?
    var archived: Bool?
    var bookmarked: Bool?
    var notesFormatting: Data?
}

extension ResearchProject {
    var notebookStage: ResearchStage {
        notebook?.stage ?? (status == .done ? .completed : (status == .active ? .active : .planning))
    }
}

extension ResearchItem {
    var readingStatus: PaperReadingStatus {
        academic?.paper?.status ?? (status == .done ? .completed : (status == .active ? .reading : .toRead))
    }

    var academicSearchText: String {
        let paper = academic?.paper
        let metadata = [paper?.authors, paper?.abstract, paper?.keywords, paper?.tags, paper?.doi].compactMap { $0 }
        let pageText = academic?.pages.map(\.searchable) ?? []
        return ([title, notes, reference, stage, academic?.meeting?.attendees ?? ""] + metadata + pageText).joined(separator: " ")
    }
}

extension LocalStore {
    var handbookStyle: BookAppearance { preferences.handbookAppearance ?? BookAppearance(paper: BookColor(0xFFFCF5)) }
    var handbookContents: [HandbookChapterSetting] {
        let saved = preferences.handbookChapters ?? []
        return saved + HandbookChapter.allCases.filter { chapter in !saved.contains { $0.chapter == chapter } }.map(\.setting)
    }

    func saveResearchNotebook(_ draft: ResearchProject) -> Bool {
        var project = draft
        if let stage = project.notebook?.stage {
            if let previous = get(ResearchProject.self, project.id) {
                project.notebook?.progress = previous.notebook?.progress ?? []
                if previous.notebookStage != stage { project.notebook?.progress.append(NotebookStatusChange(stage: stage)) }
            }
            project.status = stage.workStatus
        }
        return put(project)
    }

    func saveAcademicItem(_ draft: ResearchItem) -> Bool {
        var item = draft
        if let status = item.academic?.paper?.status {
            item.status = status == .completed ? .done : (status == .reading || status == .revisit ? .active : .planned)
        }
        if let deadline = item.academic?.deadline {
            if let previous = get(ResearchItem.self, item.id)?.academic?.deadline {
                item.academic?.deadline?.stateHistory = previous.stateHistory
                if previous.status != deadline.status {
                    item.academic?.deadline?.stateHistory.append(SubmissionChange(status: deadline.status))
                }
            }
            if deadline.status == .complete {
                item.status = .done
                item.academic?.deadline?.completionDate = deadline.completionDate ?? .now
            } else {
                item.status = deadline.status == .preparing ? .planned : .active
                item.academic?.deadline?.completionDate = nil
            }
        }
        return put(item)
    }

    func linkMeetingAction(meeting: ResearchItem, actionID: UUID) -> UUID? {
        guard var current = get(ResearchItem.self, meeting.id), current.kind == .meeting,
              let index = current.checklist.firstIndex(where: { $0.id == actionID }) else { return nil }
        let action = current.checklist[index]
        if let existing = get(WorkTask.self, action.taskID) { return existing.id }
        guard !action.title.trimmed.isEmpty else { return nil }
        let task = WorkTask(title: action.title, category: "Academic", due: current.academic?.meeting?.followUp,
                            completedAt: action.complete ? .now : nil, projectID: current.projectID,
                            researchItemID: current.id, academic: true)
        current.checklist[index].taskID = task.id
        return putTogether([current, task]) ? task.id : nil
    }

    func duplicateDeadline(_ item: ResearchItem) -> Bool {
        item.kind == .manuscript && item.due != nil && all(ResearchItem.self).contains {
            $0.academic?.deadline?.manuscriptID == item.id && $0.due == item.due && $0.academic?.archived != true
        }
    }
}
