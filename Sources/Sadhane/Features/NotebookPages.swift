import AppKit
import SwiftUI

struct HandbookEditSheet<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(LocalStore.self) private var store
    @State private var formatting = DiaryFormattingSession()
    var title: String
    var valid = true
    var save: () -> Bool
    @ViewBuilder var content: Content

    var body: some View {
        let style = store.handbookStyle
        VStack(spacing: 0) {
            HStack {
                Text(title).font(style.textFont(.title))
                Spacer()
                DiaryFormattingToolbar(session: formatting, expanded: true)
            }.padding(18)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) { content }
                    .font(style.textFont())
                    .foregroundStyle(style.ink.color)
                    .padding(22)
                    .frame(maxWidth: 850, alignment: .leading)
                    .frame(maxWidth: .infinity)
            }
            .background(style.paper.color)
            Divider()
            HStack {
                Spacer()
                Button("Done") { if save() { dismiss() } }
                    .buttonStyle(.borderedProminent).disabled(!valid).keyboardShortcut(.defaultAction)
            }.padding(14)
        }
        .environment(formatting)
        .frame(minWidth: 510, idealWidth: 745, minHeight: 440, idealHeight: 665)
    }
}

struct NotebookPages: View {
    static let heading = BookHeading(id: "handbook.pages", title: "Notebook pages", color: BookColor(0xCBE5FA))
    @Environment(LocalStore.self) private var store
    @Binding var pages: [NotebookPage]
    var chapter: HandbookChapter
    @State private var expanded: Set<UUID> = []
    @State private var search = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            BookSectionHeading(heading: Self.heading,
                               appearance: store.handbookStyle)
            TextField("Search pages", text: $search).textFieldStyle(.roundedBorder)
            ForEach($pages) { $page in
                if page.searchable.matches(search) {
                    DisclosureGroup(page.title.isEmpty ? "Untitled page" : page.title, isExpanded: open(page.id)) {
                        pageEditor($page)
                    }
                }
            }
            Menu("Add page", systemImage: "plus") {
                Button("Blank page") { add(NotebookPage()) }
                Button("Chapter sections") { add(NotebookPage.page(chapter.rawValue, chapter.defaultFields)) }
                ForEach(store.all(HandbookTemplate.self).filter { $0.chapter == chapter }) { item in
                    Button(item.page.title.isEmpty ? "Untitled template" : item.page.title) { add(item.newPage()) }
                }
            }
        }
    }

    private func pageEditor(_ page: Binding<NotebookPage>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("Page title", text: page.title).textFieldStyle(.roundedBorder)
                Toggle("Bookmark", isOn: page.bookmarked).toggleStyle(.button)
                Menu("Page actions", systemImage: "ellipsis.circle") {
                    Button("Save as template") {
                        var template = page.wrappedValue
                        template.bookmarked = false
                        store.put(HandbookTemplate(chapter: chapter, page: template))
                    }
                    Button("Duplicate page") {
                        var copy = page.wrappedValue
                        copy.id = UUID()
                        copy.title += " copy"
                        add(copy)
                    }
                }.fixedSize()
                DeleteButton(title: "page") { pages.removeAll { $0.id == page.wrappedValue.id } }
            }
            DatePicker("Page date", selection: page.date, displayedComponents: [.date])
            ForEach(page.sections) { field in
                HStack {
                    TextField("Section heading", text: field.title).font(store.handbookStyle.textFont(.section))
                    DeleteButton(title: "section") { page.wrappedValue.sections.removeAll { $0.id == field.wrappedValue.id } }
                }
                DiaryTextEditor(title: field.wrappedValue.title, text: .constant(""), formatting: .constant(nil),
                                appearance: store.handbookStyle, minimumHeight: 64, expanded: true, document: field.document)
            }
            Button("Add writing section", systemImage: "plus") { page.wrappedValue.sections.append(AcademicField(title: "")) }
            DisclosureGroup("Checklist") { ChecklistEditor(title: "Checklist", items: page.checklist) }
            AttachmentFields(attachments: page.attachments)
            ForEach(page.tables) { table in
                DisclosureGroup(table.wrappedValue.title.isEmpty ? "Table" : table.wrappedValue.title) {
                    AcademicTableEditor(table: table, papers: nil)
                }
            }
            Button("Add table", systemImage: "tablecells") {
                page.wrappedValue.tables.append(AcademicTable(columns: [AcademicColumn(title: "Column")], rows: [AcademicRow()]))
            }
        }.padding(.vertical, 6)
    }

    private func open(_ id: UUID) -> Binding<Bool> {
        Binding(get: { expanded.contains(id) }, set: { if $0 { expanded.insert(id) } else { expanded.remove(id) } })
    }

    private func add(_ page: NotebookPage) {
        var value = page
        if value.sections.isEmpty { value.sections = [AcademicField(title: "")] }
        pages.append(value)
        expanded.insert(value.id)
    }
}

extension HandbookChapter {
    var defaultFields: [String] {
        switch self {
        case .study:
            ["Concepts and definitions", "Equations", "Examples", "Questions and doubts", "Learning notes", "Revision notes", "Materials and references"]
        case .research:
            ["Research problem", "Motivation", "Research gaps", "Research questions", "Objectives", "Hypotheses", "Methodology",
             "Relevant literature", "Expected contributions", "Feasibility", "Challenges and limitations"]
        case .papers:
            ["Research problem", "Motivation", "Objectives", "Questions", "Contributions", "Related work", "Methodology",
             "Model architecture", "Datasets", "Experimental setup", "Evaluation metrics", "Baselines", "Results",
             "Key findings", "Strengths", "Limitations", "Research gaps", "Future work", "Personal observations",
             "Relevance to my research", "Questions to investigate", "Potential ideas"]
        case .manuscripts: ["Writing notes", "Advisor feedback", "Reviewer comments", "Responses"]
        case .meetings: ["Agenda", "Discussion notes", "Advisor feedback", "Decisions", "Questions"]
        case .tasks, .deadlines: ["Notes"]
        }
    }

    static let experimentFields = ["Objectives", "Dataset", "Experimental configuration", "Model parameters", "Baseline methods",
                                   "Evaluation metrics", "Results", "Observations", "Limitations"]
    static let researchNoteFields = ["New ideas", "Technical notes", "Observations", "Questions to investigate", "Potential improvements"]
}

struct AttachmentFields: View {
    @Environment(LocalStore.self) private var store
    @Binding var attachments: [AcademicAttachment]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(attachments) { item in
                HStack {
                    Label(item.filename, systemImage: "paperclip")
                    Spacer()
                    Button("Save copy") { export(item) }
                    DeleteButton(title: item.filename) { attachments.removeAll { $0.id == item.id } }
                }
            }
            Button("Attach files", systemImage: "paperclip") {
                let panel = NSOpenPanel()
                panel.allowsMultipleSelection = true
                guard panel.runModal() == .OK else { return }
                for url in panel.urls {
                    do {
                        attachments.append(AcademicAttachment(filename: url.lastPathComponent, contents: try Data(contentsOf: url)))
                    } catch { store.errorMessage = error.localizedDescription }
                }
            }
        }
    }

    private func export(_ attachment: AcademicAttachment) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = attachment.filename
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try attachment.contents.write(to: url, options: .atomic) }
        catch { store.errorMessage = error.localizedDescription }
    }
}

struct AcademicTableEditor: View {
    @Environment(LocalStore.self) private var store
    @Binding var table: AcademicTable
    var papers: [ResearchItem]?
    @State private var query = ""
    @State private var sortColumn: UUID?
    @State private var ascending = true

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Table name", text: $table.title)
            HStack {
                TextField("Filter rows", text: $query)
                Picker("Sort", selection: $sortColumn) {
                    Text("Original order").tag(UUID?.none)
                    ForEach(table.columns) { Text($0.title).tag(Optional($0.id)) }
                }
                Toggle("Ascending", isOn: $ascending)
            }
            ScrollView(.horizontal) {
                Grid(alignment: .topLeading, horizontalSpacing: 8, verticalSpacing: 7) {
                    GridRow {
                        if papers != nil { Text("Paper").bold().frame(width: 155, alignment: .leading) }
                        ForEach($table.columns) { column in
                            VStack {
                                TextField("Column name", text: column.title)
                                Picker("Data type", selection: column.format) {
                                    ForEach(AcademicColumnType.allCases) { Text($0.rawValue).tag($0) }
                                }.labelsHidden()
                                HStack {
                                    Button("Move left", systemImage: "chevron.left") { move(column.id, by: -1) }.labelStyle(.iconOnly)
                                    Button("Move right", systemImage: "chevron.right") { move(column.id, by: 1) }.labelStyle(.iconOnly)
                                    DeleteButton(title: "column") { remove(column.id) }
                                }
                            }.frame(width: 145)
                        }
                        Text("Actions")
                    }
                    ForEach(rows) { row in
                        GridRow {
                            if papers != nil { Text(paperTitle(row.paperID)).frame(width: 155, alignment: .leading) }
                            ForEach(table.columns) { column in
                                tableCell(row.id, column).frame(width: 145)
                            }
                            DeleteButton(title: "row") { table.rows.removeAll { $0.id == row.id } }
                        }
                    }
                }.textFieldStyle(.roundedBorder)
            }
            HStack {
                Button("Add column", systemImage: "plus") { table.columns.append(AcademicColumn(title: "New column")) }
                if let papers {
                    Menu("Compare paper", systemImage: "plus") {
                        ForEach(papers.filter { paper in !table.rows.contains { $0.paperID == paper.id } }) { paper in
                            Button(paper.title) { table.rows.append(AcademicRow(paperID: paper.id)) }
                        }
                    }
                } else {
                    Button("Add row", systemImage: "plus") { table.rows.append(AcademicRow()) }
                }
                Button("Export CSV", systemImage: "square.and.arrow.up") { export() }
            }
        }.textFieldStyle(.roundedBorder)
    }

    private var rows: [AcademicRow] {
        let shown = table.rows.filter { ([paperTitle($0.paperID)] + Array($0.values.values)).joined(separator: " ").matches(query) }
        guard let sortColumn, let column = table.columns.first(where: { $0.id == sortColumn }) else { return shown }
        return shown.sorted { left, right in
            let lhs = left.values[sortColumn, default: ""]
            let rhs = right.values[sortColumn, default: ""]
            if column.format == .number, let a = Double(lhs), let b = Double(rhs) { return ascending ? a < b : a > b }
            let comparison = lhs.localizedStandardCompare(rhs)
            return ascending ? comparison == .orderedAscending : comparison == .orderedDescending
        }
    }

    @ViewBuilder private func tableCell(_ row: UUID, _ column: AcademicColumn) -> some View {
        let value = Binding(get: { table.rows.first { $0.id == row }?.values[column.id] ?? "" }, set: { text in
            if let index = table.rows.firstIndex(where: { $0.id == row }) { table.rows[index].values[column.id] = text }
        })
        if column.format == .notes { TextField(column.title, text: value, axis: .vertical).lineLimit(2...5).labelsHidden() }
        else { TextField(column.title, text: value).labelsHidden() }
        if column.format == .link, let url = URL(string: value.wrappedValue),
           ["http", "https"].contains(url.scheme ?? "") { Link("Open", destination: url) }
    }

    private func paperTitle(_ id: UUID?) -> String {
        id.flatMap { key in papers?.first { $0.id == key }?.title } ?? (id == nil ? "" : "Removed paper")
    }

    private func move(_ id: UUID, by amount: Int) {
        guard let index = table.columns.firstIndex(where: { $0.id == id }),
              table.columns.indices.contains(index + amount) else { return }
        table.columns.swapAt(index, index + amount)
    }

    private func remove(_ id: UUID) {
        table.columns.removeAll { $0.id == id }
        for index in table.rows.indices { table.rows[index].values[id] = nil }
    }

    private func export() {
        let header = (papers == nil ? [] : ["Paper"]) + table.columns.map(\.title)
        let values = rows.map { row in
            (papers == nil ? [] : [paperTitle(row.paperID)]) + table.columns.map { row.values[$0.id, default: ""] }
        }
        let csv = ([header] + values).map { row in row.map { value in
            let text = ["=", "+", "-", "@", "\\t", "\\r"].contains(String(value.first ?? " ")) && Double(value) == nil ? "'" + value : value
            return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }.joined(separator: ",") }.joined(separator: "\r\n")
        let panel = NSSavePanel()
        panel.nameFieldStringValue = (table.title.isEmpty ? "Comparison" : table.title) + ".csv"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try csv.write(to: url, atomically: true, encoding: .utf8) }
        catch { store.errorMessage = error.localizedDescription }
    }
}
