import SwiftUI

enum JournalPeriod: String, Codable, CaseIterable, Identifiable {
    case daily = "Daily", weekly = "Weekly", monthly = "Monthly"
    var id: Self { self }

    var scale: CalendarScale {
        switch self {
        case .daily: .day
        case .weekly: .week
        case .monthly: .month
        }
    }
}

enum Mood: String, Codable, CaseIterable, Identifiable {
    case low = "Low", uneasy = "Uneasy", steady = "Steady", good = "Good", great = "Great"
    var id: Self { self }
}

struct JournalPrompt: PlannerRecord {
    static let kind = "journal-prompt"
    var id = UUID()
    var question = ""
    var period: JournalPeriod = .daily
}

struct PromptAnswer: Codable, Equatable, Identifiable {
    var id: UUID
    var prompt: String
    var text = ""
}

enum JournalSection: String, Codable, CaseIterable, Identifiable {
    case intentions = "Morning intentions"
    case notes = "Daily thoughts and notes"
    case gratitude = "Gratitude"
    case mood = "Mood"
    case accomplishments = "Accomplishments"
    case challenges = "Challenges"
    case lessons = "Lessons learned"
    case reflection = "Evening reflection"
    case weekly = "Weekly reflection"
    case monthly = "Monthly reflection"

    var id: Self { self }

    func appears(in period: JournalPeriod) -> Bool {
        switch (period, self) {
        case (.daily, .weekly), (.daily, .monthly), (.weekly, .monthly), (.monthly, .weekly),
             (.weekly, .reflection), (.monthly, .reflection), (.weekly, .mood), (.monthly, .mood):
            false
        default: true
        }
    }
}

struct JournalSectionSetting: Codable, Equatable, Identifiable {
    var section: JournalSection
    var enabled = true
    var collapsed = false
    var id: JournalSection { section }

    static func resolved(_ saved: [Self]?) -> [Self] {
        var seen = Set<JournalSection>()
        let existing = (saved ?? []).filter { seen.insert($0.section).inserted }
        return existing + JournalSection.allCases.filter { !seen.contains($0) }.map { Self(section: $0) }
    }
}

struct JournalEntry: PlannerRecord {
    static let kind = "journal"
    var id = UUID()
    var date: Date
    var period: JournalPeriod
    var title = ""
    var mood: Mood?
    var intentions = ""
    var reflection = ""
    var gratitude = ""
    var accomplishments = ""
    var notes = ""
    var answers: [PromptAnswer] = []
    var challenges: String?
    var lessons: String?
    var formatting: [String: Data]?

    var words: String {
        ([title, mood?.rawValue ?? "", intentions, reflection, gratitude, accomplishments, notes, challenges ?? "", lessons ?? ""]
            + answers.flatMap { [$0.prompt, $0.text] }).joined(separator: " ")
    }

    var hasContent: Bool {
        mood != nil || ![title, intentions, reflection, gratitude, accomplishments, notes, challenges ?? "", lessons ?? ""]
            .allSatisfy { $0.trimmed.isEmpty } || answers.contains { !$0.text.trimmed.isEmpty }
    }
}

extension LocalStore {
    func journal(for date: Date, period: JournalPeriod) -> JournalEntry {
        let start = period.scale.interval(around: date).start
        return all(JournalEntry.self).first(where: { $0.period == period && $0.date.sameDay(as: start) })
            ?? JournalEntry(date: start, period: period)
    }
}

struct JournalView: View {
    @Environment(LocalStore.self) private var store
    @Binding var date: Date
    @State private var period: JournalPeriod = .daily
    @State private var prompts = false
    @State private var history = false

    var body: some View {
        let start = period.scale.interval(around: date).start
        let entry = store.journal(for: date, period: period)
        let appearance = store.preferences.bookAppearance ?? BookAppearance()
        ScrollView {
            BookPaper(appearance: appearance) {
                JournalPage(draft: entry, appearance: appearance, minimumFieldHeight: 95) {
                    HStack {
                        DatePicker("Date", selection: $date, displayedComponents: .date)
                        Spacer()
                        Picker("Reflection period", selection: $period) {
                            ForEach(JournalPeriod.allCases) { Text($0.rawValue).tag($0) }
                        }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 235)
                    }
                    .font(.system(size: 12))
                }
                    .id("\(period.rawValue)-\(start.timeIntervalSinceReferenceDate)")
            }
            .frame(maxWidth: 920)
            .padding(.horizontal, 24)
            .padding(.bottom, 34)
            .frame(maxWidth: .infinity)
        }
        .toolbar {
            Button("Today", systemImage: "calendar") { date = .now; period = .daily }.keyboardShortcut("n", modifiers: .command)
            Button("Search journal history", systemImage: "clock.arrow.circlepath") { history = true }
            Button("Journal prompts", systemImage: "questionmark.bubble") { prompts = true }
        }
        .sheet(isPresented: $history) { JournalHistorySheet(date: $date, period: $period) }
        .sheet(isPresented: $prompts) { JournalPromptsView() }
    }

}

struct JournalHistorySheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var date: Date
    @Binding var period: JournalPeriod
    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Journal history").font(.title2.bold())
            ScrollView {
                JournalHistoryList(query: $query) { item in
                    date = item.date
                    period = item.period
                    dismiss()
                }
            }
            Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
        }.padding(22).frame(width: 520, height: 430)
    }
}

private struct JournalHistoryList: View {
    @Environment(LocalStore.self) private var store
    @Binding var query: String
    var select: (JournalEntry) -> Void

    var body: some View {
        let history = store.all(JournalEntry.self).filter { $0.words.matches(query) && $0.hasContent }
            .sorted { ($0.date, $0.period.rawValue) > ($1.date, $1.period.rawValue) }
        VStack(alignment: .leading, spacing: 10) {
            TextField("Search your journal", text: $query).textFieldStyle(.roundedBorder)
            if history.isEmpty {
                EmptyLine(query.trimmed.isEmpty ? "Entries appear here as you write." : "No entries match your search.")
            }
            ForEach(history) { item in
                HStack {
                    Button { select(item) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.title.trimmed.isEmpty ? entryTitle(item) : item.title).font(.headline)
                            Text([item.period.rawValue, item.mood?.rawValue, item.date.formatted(date: .abbreviated, time: .omitted)]
                                .compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.buttonStyle(.plain)
                    DeleteButton(title: "journal entry") { store.remove(item) }
                }
            }
        }
    }

    private func entryTitle(_ item: JournalEntry) -> String {
        switch item.period {
        case .daily: item.date.formatted(.dateTime.weekday(.wide).month(.wide).day())
        case .weekly: "Week of \(item.date.formatted(.dateTime.month(.wide).day()))"
        case .monthly: item.date.formatted(.dateTime.month(.wide).year())
        }
    }
}

struct JournalPage<Controls: View>: View {
    @Environment(LocalStore.self) private var store
    @Environment(DiaryFormattingSession.self) private var formattingSession
    @SwiftUI.FocusState private var titleIsFocused: Bool
    @State var draft: JournalEntry
    var appearance: BookAppearance
    var minimumFieldHeight: CGFloat = 46
    @ViewBuilder var controls: Controls
    @State private var customizing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 19) {
            HStack {
                Text("My Journal").font(appearance.textFont(.title))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Configure journal sections", systemImage: "slider.horizontal.3") { customizing = true }
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
            }
            Text(heading).font(appearance.textFont()).foregroundStyle(.secondary)
            controls
            TextField("Title this reflection…", text: $draft.title)
                .textFieldStyle(.plain)
                .accessibilityLabel("Reflection title")
                .focused($titleIsFocused)
                .onChange(of: titleIsFocused) { _, focused in
                    if focused { formattingSession.clear() }
                }
            ForEach(JournalSectionSetting.resolved(store.preferences.journalSections)) { setting in
                if setting.enabled && setting.section.appears(in: draft.period) {
                    BookDisclosure(heading: .journal(setting.section), appearance: appearance,
                                   isExpanded: expansion(setting.section)) {
                        sectionContent(setting.section)
                    }
                }
            }
            ForEach(availablePrompts) { prompt in
                VStack(alignment: .leading, spacing: 7) {
                    BookSectionHeading(heading: .prompt(id: prompt.id, title: prompt.prompt), appearance: appearance)
                    DiaryTextEditor(title: prompt.prompt, text: Binding(
                        get: { draft.answers.first(where: { $0.id == prompt.id })?.text ?? "" },
                        set: { value in
                            if let index = draft.answers.firstIndex(where: { $0.id == prompt.id }) {
                                draft.answers[index].text = value
                            } else {
                                draft.answers.append(PromptAnswer(id: prompt.id, prompt: prompt.prompt, text: value))
                            }
                        }
                    ), formatting: formatting("prompt.\(prompt.id.uuidString)"), appearance: appearance,
                       minimumHeight: minimumFieldHeight)
                }
            }
        }
        .font(appearance.textFont())
        .sheet(isPresented: $customizing) { JournalSectionsSheet() }
        .onChange(of: draft) { _, value in
            if let previous = store.get(JournalEntry.self, value.id), !value.hasContent {
                store.remove(previous)
            } else if value.hasContent {
                store.put(value)
            }
        }
        .onChange(of: store.get(JournalEntry.self, draft.id)) { old, value in
            if value == nil, old != nil, draft.hasContent {
                draft = JournalEntry(date: draft.date, period: draft.period)
            }
        }
    }

    @ViewBuilder private func sectionContent(_ section: JournalSection) -> some View {
        if section == .mood {
            moodSelector
        } else {
            DiaryTextEditor(title: section.rawValue, text: text(for: section), formatting: formatting(section.rawValue),
                            appearance: appearance, minimumHeight: minimumFieldHeight)
        }
    }

    private var moodSelector: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                ForEach(Mood.allCases) { mood in
                    let selected = draft.mood == mood
                    Button {
                        draft.mood = selected ? nil : mood
                    } label: {
                        Image(systemName: mood.symbol)
                            .font(.system(size: 14))
                            .frame(width: 29, height: 29)
                            .background(selected ? appearance.marker(for: .journal(.mood)).color.color : .clear,
                                        in: Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(mood.rawValue)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .help(selected ? "Clear \(mood.rawValue.lowercased()) mood" : mood.rawValue)
                }
            }
            Text(draft.mood?.rawValue ?? "Choose a mood").foregroundStyle(.secondary)
        }
    }

    private func text(for section: JournalSection) -> Binding<String> {
        switch section {
        case .intentions: return $draft.intentions
        case .notes: return $draft.notes
        case .gratitude: return $draft.gratitude
        case .accomplishments: return $draft.accomplishments
        case .challenges: return Binding(get: { draft.challenges ?? "" }, set: { draft.challenges = $0 })
        case .lessons: return Binding(get: { draft.lessons ?? "" }, set: { draft.lessons = $0 })
        case .reflection, .weekly, .monthly: return $draft.reflection
        case .mood: return .constant("")
        }
    }

    private func formatting(_ key: String) -> Binding<Data?> {
        Binding(get: { draft.formatting?[key] }, set: { value in
            var existing = draft.formatting ?? [:]
            existing[key] = value
            draft.formatting = existing.isEmpty ? nil : existing
        })
    }

    private func expansion(_ section: JournalSection) -> Binding<Bool> {
        Binding(
            get: { !(store.preferences.journalSections?.first { $0.section == section }?.collapsed ?? false) },
            set: { expanded in
                store.updatePreferences {
                    var settings = JournalSectionSetting.resolved($0.journalSections)
                    if let index = settings.firstIndex(where: { $0.section == section }) {
                        settings[index].collapsed = !expanded
                    }
                    $0.journalSections = settings
                }
            }
        )
    }

    private var availablePrompts: [PromptAnswer] {
        let recorded = Set(draft.answers.map(\.id))
        return draft.answers + store.all(JournalPrompt.self).filter {
            $0.period == draft.period && !recorded.contains($0.id)
        }.sorted { $0.question < $1.question }.map { PromptAnswer(id: $0.id, prompt: $0.question) }
    }

    private var heading: String {
        switch draft.period {
        case .daily: draft.date.formatted(.dateTime.weekday(.wide).month(.wide).day().year())
        case .weekly: "Week of \(draft.date.formatted(.dateTime.month(.wide).day().year()))"
        case .monthly: draft.date.formatted(.dateTime.month(.wide).year())
        }
    }
}

private extension Mood {
    var symbol: String {
        switch self {
        case .low: "cloud.rain"
        case .uneasy: "cloud"
        case .steady: "cloud.sun"
        case .good: "sun.min"
        case .great: "sun.max"
        }
    }
}

private struct JournalSectionsSheet: View {
    @Environment(LocalStore.self) private var store
    @State private var sections = JournalSectionSetting.resolved(nil)

    var body: some View {
        EditSheet(title: "Journal sections") {
            var preferences = store.preferences
            preferences.journalSections = sections
            return store.put(preferences)
        } content: {
            ForEach($sections) { $setting in
                HStack {
                    Toggle(setting.section.rawValue, isOn: $setting.enabled)
                    Spacer()
                    Button("Move up", systemImage: "chevron.up") { move(setting.section, by: -1) }
                        .labelStyle(.iconOnly).disabled(sections.first?.id == setting.id)
                    Button("Move down", systemImage: "chevron.down") { move(setting.section, by: 1) }
                        .labelStyle(.iconOnly).disabled(sections.last?.id == setting.id)
                }
            }
        }
        .onAppear { sections = JournalSectionSetting.resolved(store.preferences.journalSections) }
    }

    private func move(_ section: JournalSection, by offset: Int) {
        guard let index = sections.firstIndex(where: { $0.section == section }),
              sections.indices.contains(index + offset) else { return }
        sections.swapAt(index, index + offset)
    }
}

struct JournalPromptsView: View {
    @Environment(LocalStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft = JournalPrompt()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Journal prompts").font(.title2.bold())
            HStack {
                TextField("Prompt", text: $draft.question)
                Picker("Period", selection: $draft.period) {
                    ForEach(JournalPeriod.allCases) { Text($0.rawValue).tag($0) }
                }
                Button("Save prompt") {
                    if store.put(draft) { draft = JournalPrompt(period: draft.period) }
                }.disabled(draft.question.trimmed.isEmpty)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(store.all(JournalPrompt.self).sorted { $0.question < $1.question }) { item in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(item.question)
                                Text(item.period.rawValue).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Edit prompt", systemImage: "pencil") { draft = item }.labelStyle(.iconOnly)
                            DeleteButton(title: "prompt") { store.remove(item) }
                        }
                    }
                }
            }.frame(minHeight: 110, maxHeight: 300)
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }.padding(22).frame(width: 560)
    }
}
