import SwiftUI

struct DailyThought: PlannerRecord {
    static let kind = "daily-thought"
    var id = UUID()
    var day: String
    var entry = RecipeText()
}

extension LocalStore {
    func thought(on date: Date) -> DailyThought {
        let key = date.wellnessDayKey
        let calendar = Calendar(identifier: .gregorian)
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let year = UInt16(clamping: parts.year ?? 0)
        let id = UUID(uuid: (0x65, 0x96, 0xA9, 0x3B, 0x0B, 0x7A, 0x4B, 0x5F, 0xB4, 0xB7, 0xFF, 0x39,
                             UInt8(year >> 8), UInt8(year & 255), UInt8(clamping: parts.month ?? 0),
                             UInt8(clamping: parts.day ?? 0)))
        return get(DailyThought.self, id) ?? DailyThought(id: id, day: key)
    }

    func saveThought(on date: Date, entry: RecipeText) {
        var thought = thought(on: date)
        guard thought.entry != entry else { return }
        thought.entry = entry
        put(thought)
    }

    var welcomeAppearance: BookAppearance {
        preferences.welcomeAppearance ?? BookAppearance(paper: BookColor(0xFFFCF5))
    }
}

struct WelcomeView: View {
    @Environment(LocalStore.self) private var store
    @State private var selected: Date?
    @State private var settings = false
    @State private var formatting = DiaryFormattingSession()
    private let heading = BookHeading(id: "welcome.thought", title: "My Thought of the Day", color: BookColor(0xFFF0A8))

    var body: some View {
        let style = store.welcomeAppearance
        TimelineView(.periodic(from: .now, by: 30)) { clock in
            let date = selected ?? clock.date
            ScrollView {
                VStack(spacing: 15) {
                    Text("Hello!").font(style.textFont(.title))
                        .accessibilityAddTraits(.isHeader)
                    Text(clock.date.formatted(.dateTime.weekday(.wide).month(.wide).day().year()))
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            BookSectionHeading(heading: heading, appearance: style)
                            Spacer()
                            DiaryFormattingToolbar(session: formatting, expanded: true)
                        }
                        if !date.sameDay(as: clock.date) {
                            Text(date.formatted(.dateTime.weekday(.wide).month(.wide).day().year()))
                                .foregroundStyle(.secondary)
                        }
                        DiaryTextEditor(title: heading.title, text: .constant(""), formatting: .constant(nil),
                                        appearance: style, minimumHeight: 126, expanded: true,
                                        document: Binding(get: { store.thought(on: date).entry },
                                                          set: { store.saveThought(on: date, entry: $0) }))
                            .id(date.wellnessDayKey)
                    }
                    .padding(.top, 22)
                    .frame(maxWidth: 580)
                    HStack {
                        Button("Previous day", systemImage: "chevron.left") { selected = date.adding(.day, -1) }.labelStyle(.iconOnly)
                        DatePicker("Thought date", selection: Binding(
                            get: { date }, set: { selected = $0.sameDay(as: .now) ? nil : $0 }
                        ), in: ...clock.date, displayedComponents: .date).labelsHidden()
                        Button("Next day", systemImage: "chevron.right") {
                            let next = date.adding(.day, 1)
                            selected = next.sameDay(as: clock.date) ? nil : next
                        }.labelStyle(.iconOnly).disabled(date.sameDay(as: clock.date))
                        Button("Today") { selected = nil }
                    }.font(.body).padding(.top, 10)
                }
                .font(style.textFont())
                .foregroundStyle(style.ink.color)
                .padding(26)
                .padding(.top, 46)
                .frame(maxWidth: .infinity)
            }
            .background(style.paper.color)
        }
        .environment(formatting)
        .toolbar {
            Button("Welcome appearance", systemImage: "paintpalette") { settings = true }
        }
        .sheet(isPresented: $settings) {
            ModuleAppearanceEditor(title: "Welcome appearance", appearance: style, headings: [heading]) { appearance in
                var prefs = store.preferences
                prefs.welcomeAppearance = appearance
                return store.put(prefs)
            }
        }
    }
}

struct ModuleAppearanceEditor: View {
    var title: String
    @State var appearance: BookAppearance
    var headings: [BookHeading]
    var save: (BookAppearance) -> Bool

    var body: some View {
        EditSheet(title: title) { save(appearance) } content: {
            WellnessAppearanceFields(appearance: $appearance, headings: headings)
        }
    }
}

struct ModuleRichNotes: View {
    var title: String
    var appearance: BookAppearance
    @Binding var text: String
    @Binding var formatting: Data?
    @State private var session = DiaryFormattingSession()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(appearance.textFont(.section))
                Spacer()
                DiaryFormattingToolbar(session: session, expanded: true)
            }
            DiaryTextEditor(title: title, text: $text, formatting: $formatting, appearance: appearance,
                            minimumHeight: 75, expanded: true)
        }.environment(session)
    }
}
