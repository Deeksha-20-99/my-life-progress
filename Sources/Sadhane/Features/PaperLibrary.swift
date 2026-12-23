import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum PaperColumn: String, Codable, CaseIterable, Identifiable {
    case authors = "Authors", year = "Year", venue = "Venue", status = "Status", priority = "Priority"
    case progress = "Progress", tags = "Tags"
    var id: Self { self }
    var defaultWidth: Double { self == .year ? 62 : ((self == .authors || self == .venue) ? 155 : 100) }

    func value(_ record: ResearchItem) -> String {
        let paper = record.academic?.paper
        return switch self {
        case .authors: paper?.authors ?? ""
        case .year: paper?.year.map(String.init) ?? ""
        case .venue: paper?.venue ?? ""
        case .status: record.readingStatus.rawValue
        case .priority: paper?.priority.rawValue ?? Priority.normal.rawValue
        case .progress: "\(number(paper?.progress ?? 0))%"
        case .tags: paper?.tags ?? ""
        }
    }
}

struct PaperTableSettings: Codable, Equatable {
    var columns = [PaperColumn.authors, .year, .venue, .status, .progress]
    var widths: [PaperColumn: Double] = [:]
}

struct PaperLibraryView: View {
    @Environment(LocalStore.self) private var store
    var edit: (ResearchItem) -> Void
    var showArchived: Bool
    @State private var list = false
    @State private var status: PaperReadingStatus?
    @State private var favorites = false
    @State private var query = ""
    @State private var sorting: PaperColumn?
    @State private var ascending = true
    @State private var selection: Set<UUID> = []
    @State private var expanded: Set<UUID> = []
    @State private var compare: LiteratureMatrix?
    @State private var gap: ResearchGap?
    @State private var columns = false
    @State private var editCells = false
    @State private var duplicateCount: Int?
    @State private var failedImport = false

    var body: some View {
        let papers = store.all(ResearchItem.self).filter { $0.kind == .paper }
        let visible = papers.filter {
            (showArchived || $0.academic?.archived != true) && (status == nil || $0.readingStatus == status)
                && (!favorites || $0.academic?.paper?.favorite == true) && $0.academicSearchText.matches(query)
        }.sorted { a, b in
            let lhs = sorting?.value(a) ?? a.title
            let rhs = sorting?.value(b) ?? b.title
            let result = lhs.localizedStandardCompare(rhs)
            return ascending ? result == .orderedAscending : result == .orderedDescending
        }
        Group {
            HStack {
                TextField("Search papers, authors, abstracts and notes", text: $query).textFieldStyle(.roundedBorder)
                Button("Add paper", systemImage: "plus") { edit(ResearchItem(kind: .paper)) }
                Menu("References", systemImage: "doc.on.doc") {
                    ForEach(PaperReferenceFormat.allCases) { format in
                        Button("Import \(format.rawValue)") { importReferences(format) }
                        Button("Export selected as \(format.rawValue)") {
                            export(format, papers: papers.filter { selection.contains($0.id) })
                        }.disabled(selection.isEmpty)
                    }
                }.fixedSize()
            }
            ViewThatFits(in: .horizontal) {
                HStack { filters }
                VStack(alignment: .leading) { filters }
            }
            if list {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(visible) { item in
                        HStack { paperTitle(item, all: papers); Spacer(); Text(item.readingStatus.rawValue); actions(item) }
                        if expanded.contains(item.id) { summary(item) }
                        Divider()
                    }
                }
            } else {
                table(visible, all: papers)
            }
            if visible.isEmpty { Text("No matching papers.").foregroundStyle(.secondary) }
            comparisons(papers)
            gaps
        }
        .sheet(item: $compare) { MatrixEditor(matrix: $0, papers: papers) }
        .sheet(item: $gap) { GapEditor(gap: $0) }
        .sheet(isPresented: $columns) { PaperColumnsEditor(settings: store.preferences.paperTable ?? PaperTableSettings()) }
        .alert("Potential duplicate references", isPresented: Binding(get: { duplicateCount != nil }, set: { if !$0 { duplicateCount = nil } })) {
            Button("OK") { duplicateCount = nil }
        } message: { Text("\(duplicateCount ?? 0) matching DOI or title records were skipped.") }
        .alert("No paper references found", isPresented: $failedImport) { Button("OK") {} }
    }

    private var filters: some View {
        Group {
            Picker("View", selection: $list) { Text("Table").tag(false); Text("List").tag(true) }.pickerStyle(.segmented).fixedSize()
            Picker("Status", selection: $status) {
                Text("All").tag(PaperReadingStatus?.none)
                ForEach(PaperReadingStatus.allCases) { Text($0.rawValue).tag(Optional($0)) }
            }
            Toggle("Favorites", isOn: $favorites)
            Toggle("Ascending", isOn: $ascending)
            if !list {
                Toggle("Edit cells", isOn: $editCells).toggleStyle(.button)
                Button("Columns", systemImage: "tablecells") { columns = true }
            }
        }
    }

    private func table(_ papers: [ResearchItem], all: [ResearchItem]) -> some View {
        let settings = store.preferences.paperTable ?? PaperTableSettings()
        return ScrollView(.horizontal) {
            Grid(alignment: .leading, horizontalSpacing: 13, verticalSpacing: 8) {
                GridRow {
                    Button("Title") { sort(nil) }.buttonStyle(.plain).bold().frame(width: 245, alignment: .leading)
                    ForEach(settings.columns) { column in
                        Button(column.rawValue) { sort(column) }.buttonStyle(.plain).bold()
                            .frame(width: settings.widths[column] ?? column.defaultWidth, alignment: .leading)
                    }
                    Text("Actions").bold()
                }
                ForEach(papers) { item in
                    GridRow {
                        if editCells {
                            TextField("Title", text: Binding(get: { store.get(ResearchItem.self, item.id)?.title ?? item.title },
                                                            set: { title in
                                guard var record = store.get(ResearchItem.self, item.id), !title.trimmed.isEmpty else { return }
                                record.title = title
                                store.put(record)
                            })).labelsHidden().frame(width: 245)
                        } else {
                            paperTitle(item, all: all).frame(width: 245, alignment: .leading)
                        }
                        ForEach(settings.columns) { column in
                            Group {
                                if editCells { paperCell(item, column: column) }
                                else { Text(column.value(item)).lineLimit(2) }
                            }.frame(width: settings.widths[column] ?? column.defaultWidth, alignment: .leading)
                        }
                        actions(item)
                    }
                    if expanded.contains(item.id) {
                        GridRow { summary(item).gridCellColumns(settings.columns.count + 2) }
                    }
                    Divider()
                }
            }.padding(.vertical, 6)
        }
    }

    @ViewBuilder private func paperCell(_ item: ResearchItem, column: PaperColumn) -> some View {
        switch column {
        case .authors: TextField("Authors", text: metadata(item, \.authors)).labelsHidden()
        case .year: TextField("Year", value: metadata(item, \.year), format: .number.grouping(.never)).labelsHidden()
        case .venue: TextField("Venue", text: metadata(item, \.venue)).labelsHidden()
        case .tags: TextField("Tags", text: metadata(item, \.tags)).labelsHidden()
        case .status:
            Picker("Reading status", selection: metadata(item, \.status)) {
                ForEach(PaperReadingStatus.allCases) { Text($0.rawValue).tag($0) }
            }.labelsHidden()
        case .priority:
            Picker("Priority", selection: metadata(item, \.priority)) {
                ForEach(Priority.allCases) { Text($0.rawValue).tag($0) }
            }.labelsHidden()
        case .progress: TextField("Progress", value: metadata(item, \.progress), format: .number).labelsHidden()
        }
    }

    private func metadata<Value>(_ item: ResearchItem, _ path: WritableKeyPath<PaperData, Value>) -> Binding<Value> {
        Binding(get: {
            let record = store.get(ResearchItem.self, item.id) ?? item
            return (record.academic?.paper ?? PaperData(status: record.readingStatus))[keyPath: path]
        }, set: { value in
            guard var record = store.get(ResearchItem.self, item.id) else { return }
            var data = record.academic ?? AcademicItemData()
            var paper = data.paper ?? PaperData(status: record.readingStatus)
            paper[keyPath: path] = value
            if path == \PaperData.status && paper.status == .completed { paper.progress = 100 }
            paper.progress = min(100, max(0, paper.progress))
            data.paper = paper
            record.academic = data
            _ = store.saveAcademicItem(record)
        })
    }

    private func sort(_ column: PaperColumn?) {
        if sorting == column { ascending.toggle() }
        else { sorting = column; ascending = true }
    }

    private func paperTitle(_ item: ResearchItem, all: [ResearchItem]) -> some View {
        HStack(spacing: 7) {
            Toggle("Select \(item.title)", isOn: Binding(get: { selection.contains(item.id) }, set: {
                if $0 { selection.insert(item.id) } else { selection.remove(item.id) }
            })).labelsHidden()
            Button(item.title) { edit(item) }.buttonStyle(.plain).lineLimit(2)
            if all.contains(where: { $0.id != item.id && PaperReferenceFormat.duplicates($0, item) }) {
                Image(systemName: "exclamationmark.circle").help("Potential duplicate")
            }
        }
    }

    private func actions(_ item: ResearchItem) -> some View {
        HStack(spacing: 6) {
            Button("Details", systemImage: expanded.contains(item.id) ? "chevron.down" : "chevron.right") {
                if expanded.contains(item.id) { expanded.remove(item.id) } else { expanded.insert(item.id) }
            }.labelStyle(.iconOnly)
            Menu("Paper actions", systemImage: "ellipsis.circle") {
                Button("Edit") { edit(item) }
                Button("Duplicate") {
                    var copy = item
                    copy.id = UUID()
                    copy.title += " copy"
                    copy.createdAt = .now
                    edit(copy)
                }
                Button(item.academic?.archived == true ? "Unarchive" : "Archive") {
                    var copy = item
                    var metadata = copy.academic ?? AcademicItemData()
                    metadata.archived = metadata.archived != true
                    copy.academic = metadata
                    store.put(copy)
                }
                Button(item.academic?.paper?.favorite == true ? "Remove favorite" : "Favorite") {
                    var copy = item
                    var data = copy.academic ?? AcademicItemData()
                    var paper = data.paper ?? PaperData(status: copy.readingStatus)
                    paper.favorite.toggle()
                    data.paper = paper
                    copy.academic = data
                    store.put(copy)
                }
                Menu("Copy citation") {
                    ForEach(PaperCitationStyle.allCases) { style in
                        Button(style.rawValue) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(item.citation(style), forType: .string)
                        }
                    }
                }
                Button("Track research gap") { gap = ResearchGap(paperID: item.id, notebookID: item.projectID) }
            }.fixedSize()
            DeleteButton(title: item.title) {
                let used = store.all(StudySession.self).contains { $0.paperID == item.id }
                    || store.all(LiteratureMatrix.self).contains { $0.table.rows.contains { $0.paperID == item.id } }
                    || store.all(ResearchGap.self).contains { $0.paperID == item.id }
                    || store.all(WorkTask.self).contains { $0.researchItemID == item.id }
                    || store.all(ResearchItem.self).contains { $0.academic?.manuscript?.paperIDs.contains(item.id) == true }
                if used {
                    var value = item
                    var data = value.academic ?? AcademicItemData()
                    data.archived = true
                    value.academic = data
                    if store.put(value) { store.errorMessage = "The linked paper was archived to keep its references available." }
                } else { store.remove(item) }
            }
        }.buttonStyle(.borderless)
    }

    private func summary(_ item: ResearchItem) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if let abstract = item.academic?.paper?.abstract, !abstract.isEmpty { Text(abstract).textSelection(.enabled) }
            if !item.notes.isEmpty { Text(item.notes).textSelection(.enabled) }
            if let doi = item.academic?.paper?.doi, !doi.isEmpty { Text(doi).textSelection(.enabled) }
            Button("Open paper details") { edit(item) }
        }.frame(maxWidth: 620, alignment: .leading)
    }

    private func comparisons(_ papers: [ResearchItem]) -> some View {
        DisclosureGroup("Literature review matrices") {
            ForEach(store.all(LiteratureMatrix.self)) { value in
                HStack {
                    Button(value.table.title) { compare = value }
                    DeleteButton(title: value.table.title) { store.remove(value) }
                }
            }
            Button("New comparison matrix", systemImage: "plus") {
                let rows = papers.filter { selection.contains($0.id) }.map { AcademicRow(paperID: $0.id) }
                compare = LiteratureMatrix(table: AcademicTable(title: "Literature review",
                                                                columns: [AcademicColumn(title: "Findings", format: .notes)],
                                                                rows: rows))
            }
        }
    }

    private var gaps: some View {
        DisclosureGroup("Research gaps") {
            ForEach(store.all(ResearchGap.self).filter { "\($0.title) \($0.tags) \($0.question)".matches(query) }) { value in
                HStack { Button(value.title) { gap = value }; Spacer(); Text(value.status.rawValue) }
            }
            Button("Add research gap", systemImage: "plus") { gap = ResearchGap() }
        }
    }

    private func importReferences(_ format: PaperReferenceFormat) {
        let panel = NSOpenPanel()
        if let type = UTType(filenameExtension: format.suffix) { panel.allowedContentTypes = [type] }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let parsed = format.read(try String(contentsOf: url, encoding: .utf8))
            guard !parsed.isEmpty else { failedImport = true; return }
            var accepted: [ResearchItem] = []
            let existing = store.all(ResearchItem.self).filter { $0.kind == .paper }
            for paper in parsed where !(existing + accepted).contains(where: { PaperReferenceFormat.duplicates($0, paper) }) {
                accepted.append(paper)
            }
            if store.putTogether(accepted), parsed.count > accepted.count { duplicateCount = parsed.count - accepted.count }
        } catch { store.errorMessage = error.localizedDescription }
    }

    private func export(_ format: PaperReferenceFormat, papers: [ResearchItem]) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "References.\(format.suffix)"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try format.write(papers).write(to: url, atomically: true, encoding: .utf8) }
        catch { store.errorMessage = error.localizedDescription }
    }
}

private struct MatrixEditor: View {
    @Environment(LocalStore.self) private var store
    @State var matrix: LiteratureMatrix
    var papers: [ResearchItem]

    var body: some View {
        HandbookEditSheet(title: "Literature review matrix", valid: !matrix.table.title.trimmed.isEmpty,
                           save: { store.put(matrix) }) {
            AcademicTableEditor(table: $matrix.table, papers: papers)
        }.onChange(of: matrix) { _, value in if !value.table.title.trimmed.isEmpty { store.put(value) } }
    }
}

private struct GapEditor: View {
    @Environment(LocalStore.self) private var store
    @State var gap: ResearchGap

    var body: some View {
        EditSheet(title: "Research gap", valid: !gap.title.trimmed.isEmpty) { store.put(gap) } content: {
            TextField("Gap or limitation", text: $gap.title)
            AcademicItemPicker(title: "Source paper", kind: .paper, selected: $gap.paperID)
            TextField("Page reference", text: $gap.page)
            TextField("Tags", text: $gap.tags)
            TextField("Potential solutions", text: $gap.solution, axis: .vertical)
            TextField("Follow-up questions", text: $gap.question, axis: .vertical)
            Picker("Status", selection: $gap.status) { ForEach(WorkStatus.allCases) { Text($0.rawValue).tag($0) } }
            ProjectPicker(projectID: $gap.notebookID)
        }
    }
}

private struct PaperColumnsEditor: View {
    @Environment(LocalStore.self) private var store
    @State var settings: PaperTableSettings

    var body: some View {
        EditSheet(title: "Paper table columns") {
            var prefs = store.preferences
            prefs.paperTable = settings
            return store.put(prefs)
        } content: {
            ForEach(PaperColumn.allCases) { column in
                Toggle(column.rawValue, isOn: Binding(get: { settings.columns.contains(column) }, set: { show in
                    if show { settings.columns.append(column) } else { settings.columns.removeAll { $0 == column } }
                }))
                if settings.columns.contains(column) {
                    Slider(value: Binding(get: { settings.widths[column] ?? column.defaultWidth },
                                          set: { settings.widths[column] = $0 }), in: 58...320) { Text("\(column.rawValue) width") }
                }
            }
        }
    }
}
