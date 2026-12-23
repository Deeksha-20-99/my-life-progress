import SwiftUI

struct PlannerView: View {
    @Environment(LocalStore.self) private var store
    @State private var scale: CalendarScale = .week
    @Binding var date: Date
    @State private var draft: CalendarBlock?
    @State private var note: PlanningNote?
    @State private var editAgenda: AgendaEntry?
    @State private var meal: FoodEntry?
    @State private var query = ""
    @State private var category: ActivityCategory?

    private var interval: DateInterval { scale.interval(around: date) }
    private var items: [CalendarOccurrence] {
        store.occurrences(in: interval).filter {
            (category == nil || $0.block.category == category) && "\($0.block.title) \($0.block.notes) \($0.block.categoryName)".matches(query)
        }
    }

    private var linked: [AgendaEntry] {
        store.linkedAgenda(in: interval).filter {
            (category == nil || $0.category == category) && "\($0.name) \($0.label)".matches(query)
        }
    }

    var body: some View {
        ModulePage(title: "Planner", subtitle: periodTitle) {
            dateControls
            HStack {
                TextField("Find time blocks, meals, and deadlines", text: $query).textFieldStyle(.roundedBorder)
                Picker("Category", selection: $category) {
                    Text("All categories").tag(ActivityCategory?.none)
                    ForEach(ActivityCategory.allCases) { Text($0.rawValue).tag(Optional($0)) }
                }
            }
            switch scale {
            case .day, .week: timeline
            case .month: monthGrid
            case .year: yearGrid
            }
            if scale == .day || scale == .week { notes }
            if scale != .year { agenda }
        }
        .toolbar {
            Button("Plan meal", systemImage: "fork.knife") {
                meal = FoodEntry(date: date.atHour(12), meal: .lunch, planned: 1)
            }
            Button("New block", systemImage: "plus") { newBlock(at: date.atHour(9)) }
                .keyboardShortcut("n", modifiers: .command)
        }
        .sheet(item: $draft) { BlockEditor(block: $0) }
        .sheet(item: $note) { PlanningNoteEditor(note: $0) }
        .sheet(item: $editAgenda) { AgendaEditor(row: $0) }
        .sheet(item: $meal) { FoodEntryEditor(entry: $0) }
    }

    private var periodTitle: String {
        switch scale {
        case .day: date.formatted(.dateTime.weekday(.wide).month(.wide).day().year())
        case .week: "\(interval.start.formatted(.dateTime.month(.abbreviated).day())) – \(interval.end.adding(.day, -1).formatted(.dateTime.month(.abbreviated).day().year()))"
        case .month: date.formatted(.dateTime.month(.wide).year())
        case .year: date.formatted(.dateTime.year())
        }
    }

    private var dateControls: some View {
        ViewThatFits(in: .horizontal) {
            HStack { navigation; Spacer(); scalePicker }
            VStack(alignment: .leading) { navigation; scalePicker }
        }
    }

    private var navigation: some View {
        HStack {
            Button("Previous \(scale.rawValue.lowercased())", systemImage: "chevron.left") { step(-1) }
                .labelStyle(.iconOnly)
            Button("Today") { date = .now }
            Button("Next \(scale.rawValue.lowercased())", systemImage: "chevron.right") { step(1) }
                .labelStyle(.iconOnly)
            DatePicker("Jump to date", selection: $date, displayedComponents: .date).labelsHidden()
        }
    }

    private var scalePicker: some View {
        Picker("Calendar view", selection: $scale) {
            ForEach(CalendarScale.allCases) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 260)
    }

    private var timeline: some View {
        let scheduled = items
        let entries = linked
        let hours = Set((scheduled.map(\.start) + entries.map(\.date)).map { Calendar.current.component(.hour, from: $0) })
        let first = min(7, hours.min() ?? 7)
        let last = max(20, hours.max() ?? 20)
        let days = interval.days
        let byDay = Dictionary(grouping: scheduled) { $0.start.day }
        let agendaByDay = Dictionary(grouping: entries) { $0.date.day }
        return Surface(title: scale == .week ? "Week at a glance" : "Time blocks", icon: "calendar") {
            GeometryReader { bounds in
                let width = max(112, (bounds.size.width - 5 * Double(days.count - 1)) / Double(days.count))
                ScrollView(.horizontal) {
                    Grid(alignment: .topLeading, horizontalSpacing: 5, verticalSpacing: 1) {
                        GridRow {
                            ForEach(days, id: \.self) { day in
                                dayHeader(day).frame(width: width, alignment: .leading)
                            }
                        }
                        ForEach(Array(first...last), id: \.self) { hour in
                            GridRow {
                                ForEach(days, id: \.self) { day in
                                    let matching = byDay[day, default: []].filter { Calendar.current.component(.hour, from: $0.start) == hour }
                                    let agenda = agendaByDay[day, default: []].filter { Calendar.current.component(.hour, from: $0.date) == hour }
                                    timeCell(day.atHour(hour), hour: hour, items: matching, agenda: agenda)
                                        .frame(width: width, alignment: .topLeading)
                                }
                            }
                        }
                    }.padding(.bottom, 3)
                }.contentMargins(.bottom, 0)
            }
            .frame(height: timelineHeight(from: first, through: last, items: scheduled, agenda: entries))
        }
    }

    private func timelineHeight(from first: Int, through last: Int, items: [CalendarOccurrence], agenda: [AgendaEntry]) -> CGFloat {
        let counts = Dictionary(grouping: items.map(\.start) + agenda.map(\.date)) { date in
            Calendar.current.dateInterval(of: .hour, for: date)?.start ?? date
        }.mapValues(\.count)
        let rowCounts = Dictionary(grouping: counts.keys) { Calendar.current.component(.hour, from: $0) }
            .mapValues { dates in dates.map { counts[$0, default: 0] }.max() ?? 0 }
        return CGFloat(55 + (last - first + 1) * 30 + rowCounts.values.reduce(0, +) * 68)
    }

    private func dayHeader(_ day: Date) -> some View {
        Button {
            date = day
            scale = .day
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(day.formatted(.dateTime.weekday(.abbreviated))).font(.caption)
                Text(day.formatted(.dateTime.day())).font(.title3.bold())
            }
            .foregroundStyle(day.sameDay(as: .now) ? Color.pine : Color.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(7)
        }.buttonStyle(.plain)
    }

    private func timeCell(
        _ time: Date, hour: Int, items: [CalendarOccurrence], agenda: [AgendaEntry]
    ) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Button { newBlock(at: time) } label: {
                Text(time.formatted(.dateTime.hour(.defaultDigits(amPM: .abbreviated))))
                    .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("New block at \(time.formatted(date: .abbreviated, time: .shortened))")
            ForEach(items) { event in blockTile(event) }
            ForEach(agenda, id: \.occurrenceKey) { entry in agendaTile(entry) }
        }
        .padding(5)
        .frame(maxWidth: .infinity, minHeight: 29, alignment: .topLeading)
        .background(Color.paper.opacity(hour.isMultiple(of: 2) ? 1 : 0.5))
        .dropDestination(for: String.self) { values, _ in
            guard let id = values.first else { return false }
            return move(id, to: time, keepClock: false)
        }
    }

    private func agendaTile(_ entry: AgendaEntry) -> some View {
        Button { editAgenda = entry } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name).font(.caption.weight(.semibold)).lineLimit(2).strikethrough(entry.done)
                Text(entry.label).font(.caption2).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(5)
            .background(entry.category.tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .draggable(entry.occurrenceKey)
        .help(entry.label)
    }

    private func move(_ id: String, to target: Date, keepClock: Bool) -> Bool {
        if let event = scheduled(id) {
            var changed = event.editable(day: target)
            if !keepClock {
                changed.start = target.addingTimeInterval(Double(Calendar.current.component(.minute, from: event.start)) * 60)
            }
            return store.saveBlock(changed)
        }
        if let taskID = PlannerTaskDrag.taskID(in: id), let task = store.get(WorkTask.self, taskID) {
            if keepClock { return store.moveTask(taskID, to: target) }
            return store.scheduleTask(task, at: target)
        }
        guard let entry = linked.first(where: { $0.occurrenceKey == id }) else { return false }
        let date = keepClock ? entry.date.movingTime(to: target) : target
        return store.moveAgendaEntry(entry, to: date)
    }

    private func blockTile(_ event: CalendarOccurrence) -> some View {
        Button { draft = event.editable() } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(event.block.title).lineLimit(2).font(.caption.weight(.semibold))
                    .strikethrough(event.block.completed)
                Text("\(event.start.formatted(date: .omitted, time: .shortened)) · \(event.block.minutes)m")
                    .lineLimit(1).font(.caption2.monospacedDigit())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(5)
            .background(event.block.category.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .draggable(event.id)
        .contextMenu { eventActions(event) }
    }

    @ViewBuilder private func eventActions(_ event: CalendarOccurrence) -> some View {
        Button("Edit occurrence") { draft = event.editable() }
        if event.block.recurrence != .never { Button("Edit series") { draft = event.block } }
        Button(event.block.completed ? "Mark planned" : "Mark completed") { toggle(event) }
        if !event.block.completed {
            Button("Move to tomorrow") { store.saveBlock(event.editable(day: event.start.adding(.day, 1))) }
        }
        Button("Delete occurrence", role: .destructive) { store.cancel(event) }
    }

    private var monthGrid: some View {
        let calendar = Calendar.current
        let start = calendar.dateInterval(of: .weekOfYear, for: interval.start)?.start ?? interval.start
        let end = calendar.dateInterval(of: .weekOfYear, for: interval.end.adding(.day, -1))?.end ?? interval.end
        let days = DateInterval(start: start, end: end).days
        let events = Dictionary(grouping: items) { $0.start.day }
        let agenda = Dictionary(grouping: linked) { $0.date.day }
        return Surface(title: "Month", icon: "calendar") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                ForEach(Array(days.prefix(7)), id: \.self) { day in
                    Text(day.formatted(.dateTime.weekday(.abbreviated))).font(.caption.bold())
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(days, id: \.self) { day in
                    let inMonth = interval.includes(day)
                    let entries = events[day] ?? []
                    let related = agenda[day] ?? []
                    VStack(alignment: .leading, spacing: 3) {
                        Button {
                            date = day
                            scale = .day
                        } label: {
                            Text(day.formatted(.dateTime.day())).font(.callout.weight(.semibold))
                                .foregroundStyle(day.sameDay(as: .now) ? Color.pine : Color.primary)
                        }.buttonStyle(.plain).disabled(!inMonth)
                        ForEach(entries.prefix(2)) { blockTile($0) }
                        ForEach(related.prefix(max(0, 2 - entries.count)), id: \.occurrenceKey) { agendaTile($0) }
                        if entries.count + related.count > 2 {
                            Text("+\(entries.count + related.count - 2) more").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .padding(6)
                    .frame(maxWidth: .infinity, minHeight: 78, alignment: .topLeading)
                    .background(Color.paper, in: RoundedRectangle(cornerRadius: 7))
                    .opacity(inMonth ? 1 : 0.4)
                    .dropDestination(for: String.self) { values, _ in
                        guard inMonth, let id = values.first else { return false }
                        return move(id, to: day, keepClock: true)
                    }
                }
            }
        }
    }

    private var yearGrid: some View {
        let eventDays = Set(items.map { $0.start.day } + linked.map { $0.date.day })
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 12)], spacing: 12) {
            ForEach(0..<12) { offset in
                let month = interval.start.adding(.month, offset)
                let monthRange = CalendarScale.month.interval(around: month)
                let beginning = CalendarScale.week.interval(around: month).start
                let leading = Calendar.current.dateComponents([.day], from: beginning, to: month).day ?? 0
                Surface(title: month.formatted(.dateTime.month(.wide)), icon: "calendar") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 1), count: 7), spacing: 3) {
                        ForEach(0..<42) { index in
                            let day = month.adding(.day, index - leading)
                            if monthRange.includes(day) {
                                Button {
                                    date = day
                                    scale = .day
                                } label: {
                                    Text(day.formatted(.dateTime.day()))
                                        .font(.caption2.monospacedDigit())
                                        .frame(maxWidth: .infinity, minHeight: 16)
                                        .background(eventDays.contains(day) ? Color.pine.opacity(0.18) : .clear, in: Capsule())
                                }.buttonStyle(.plain)
                                    .accessibilityLabel(day.formatted(date: .abbreviated, time: .omitted))
                            } else {
                                Color.clear.frame(height: 16).accessibilityHidden(true)
                            }
                        }
                    }
                    Button("Open month") { date = month; scale = .month }.buttonStyle(.link)
                }
            }
        }
    }

    private var notes: some View {
        let value = store.planningNote(for: date, weekly: scale == .week)
        return Surface(title: scale == .week ? "Weekly priorities & goals" : "Daily notes", icon: "pencil.line") {
            if !value.priorities.trimmed.isEmpty { Text(value.priorities) }
            if !value.goals.trimmed.isEmpty { Text(value.goals).foregroundStyle(.secondary) }
            if !value.notes.trimmed.isEmpty { Text(value.notes).foregroundStyle(.secondary) }
            Button("Edit notes", systemImage: "square.and.pencil") { note = value }
        }
    }

    private var agenda: some View {
        let entries = items
        return Surface(title: "Agenda", icon: "list.bullet") {
            Text("\(entries.count) planned · \(entries.filter(\.block.completed).count) completed")
                .font(.subheadline).foregroundStyle(.secondary)
            if entries.isEmpty && linked.isEmpty { EmptyLine("No time blocks or linked entries in this period.") }
            ForEach(entries) { event in
                HStack {
                    Button(event.block.completed ? "Mark planned" : "Mark completed",
                           systemImage: event.block.completed ? "checkmark.circle.fill" : "circle") { toggle(event) }
                        .labelStyle(.iconOnly).buttonStyle(.borderless)
                    VStack(alignment: .leading) {
                        Text(event.block.title).font(.headline)
                        Text(event.categoryLine).foregroundStyle(.secondary).font(.caption)
                    }
                    Spacer()
                    Button("Edit", systemImage: "pencil") { draft = event.editable() }
                        .labelStyle(.iconOnly).buttonStyle(.borderless)
                }.contextMenu { eventActions(event) }
            }
            if !linked.isEmpty {
                Divider()
                ForEach(linked, id: \.occurrenceKey) { entry in
                    Button { editAgenda = entry } label: {
                        HStack {
                            Text(entry.name).strikethrough(entry.done)
                            Spacer()
                            Text("\(entry.label) · \(entry.date.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    private func step(_ offset: Int) { date = interval.start.adding(scale.component, offset) }
    private func scheduled(_ id: String) -> CalendarOccurrence? { items.first { $0.id == id } }
    private func newBlock(at start: Date) { draft = CalendarBlock(start: start) }

    private func toggle(_ event: CalendarOccurrence) {
        var value = event.editable()
        value.completed.toggle()
        store.saveBlock(value)
    }
}

extension CalendarOccurrence {
    var categoryLine: String {
        "\(start.formatted(date: .abbreviated, time: .shortened)) · \(end.formatted(date: .omitted, time: .shortened)) · \(block.categoryName)"
    }
}

struct BlockEditor: View {
    @Environment(LocalStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var block: CalendarBlock

    var body: some View {
        EditSheet(title: "Time block", valid: !block.title.trimmed.isEmpty && (1...1440).contains(block.minutes)) {
            store.saveBlock(block)
        } content: {
            TextField("Title", text: $block.title)
            DatePicker("Starts", selection: $block.start)
            TextField("Duration in minutes", value: $block.minutes, format: .number)
            Picker("Color category", selection: $block.category) {
                ForEach(ActivityCategory.allCases) { Text($0.rawValue).tag($0) }
            }
            TextField("Custom category", text: $block.customCategory)
            if block.seriesID == nil {
                Picker("Repeat", selection: $block.recurrence) {
                    ForEach(RepeatRule.allCases) { Text($0.rawValue).tag($0) }
                }
                if block.recurrence != .never {
                    OptionalDateField(title: "Repeat through", date: $block.repeatThrough)
                }
            }
            Toggle("Completed", isOn: $block.completed)
            NotesField(title: "Notes", text: $block.notes)
            if store.get(CalendarBlock.self, block.id) != nil && block.seriesID == nil && block.recurrence != .never {
                DeleteButton(title: "Series") {
                    if store.removeCalendarSeries(block) { dismiss() }
                }
            }
        }
    }
}

private struct PlanningNoteEditor: View {
    @Environment(LocalStore.self) private var store
    @State var note: PlanningNote

    var body: some View {
        EditSheet(title: note.weekly ? "Weekly plan" : "Daily notes") {
            store.put(note)
        } content: {
            if note.weekly {
                NotesField(title: "Priorities", text: $note.priorities)
                NotesField(title: "Goals", text: $note.goals)
            }
            NotesField(title: "Notes", text: $note.notes)
        }
    }
}
