import Charts
import SwiftUI

enum WaterUnit: String, Codable, CaseIterable, Identifiable {
    case milliliters = "mL", liters = "L", ounces = "fl oz"
    var id: Self { self }

    var factor: Double {
        switch self {
        case .milliliters: 1
        case .liters: 1000
        case .ounces: 29.5735295625
        }
    }

    func label(_ milliliters: Double) -> String {
        "\(number(milliliters / factor, digits: self == .milliliters ? 0 : 2)) \(rawValue)"
    }
}

struct WaterVessel: Codable, Equatable, Identifiable {
    var id = UUID()
    var title: String
    var milliliters: Double
    var symbol: WaterVesselIcon?
}

struct WaterSettings: Codable, Equatable {
    var goal: Double = 2000
    var unit: WaterUnit = .milliliters
    var vessels = [
        WaterVessel(title: "Cup", milliliters: 240),
        WaterVessel(title: "Glass", milliliters: 350),
        WaterVessel(title: "Bottle", milliliters: 600)
    ]

    var appearance: BookAppearance?
    var waterColor: BookColor?
    var bottleColor: BookColor?
    var bottleStyle: BottleStyle?
    var style: BookAppearance { appearance ?? BookAppearance(paper: BookColor(0xF6FBFF)) }
    var fill: Color { (waterColor ?? BookColor(0x53AFDC)).color }
    var outline: Color { (bottleColor ?? BookColor(0x34647F)).color }

    var isValid: Bool {
        goal.isFinite && goal > 0 && vessels.allSatisfy { $0.milliliters.isFinite && $0.milliliters > 0 }
    }
}

struct WaterEntry: PlannerRecord {
    static let kind = "water"
    var id = UUID()
    var date = Date.now
    var milliliters: Double
    var vessel = ""
    var notificationID: String?

    var isValidRecord: Bool { milliliters.isFinite && milliliters > 0 && milliliters <= 100_000 }
}

extension LocalStore {
    var waterSettings: WaterSettings { preferences.water ?? WaterSettings() }

    func waterEntries(in interval: DateInterval) -> [WaterEntry] {
        all(WaterEntry.self).filter { interval.includes($0.date) }.sorted { $0.date > $1.date }
    }

    func logWater(_ vessel: WaterVessel, at date: Date = .now) {
        saveWater(WaterEntry(date: date, milliliters: vessel.milliliters, vessel: vessel.title))
    }
}

enum WaterVesselIcon: String, Codable, CaseIterable, Identifiable {
    case cup = "cup.and.saucer", glass = "wineglass", bottle = "waterbottle"
    var id: Self { self }
    var title: String { String(describing: self).capitalized }
}

enum BottleStyle: String, Codable, CaseIterable, Identifiable {
    case slim = "Slim", wide = "Wide"
    var id: Self { self }
}

struct WaterChange: Equatable {
    var before: WaterEntry?
    var after: WaterEntry?
}

extension LocalStore {
    @discardableResult
    func saveWater(_ entry: WaterEntry) -> Bool {
        let before = get(WaterEntry.self, entry.id)
        guard before != entry else { return true }
        guard put(entry) else { return false }
        waterUndo.append(WaterChange(before: before, after: entry))
        return true
    }

    func deleteWater(_ entry: WaterEntry) {
        guard let current = get(WaterEntry.self, entry.id), remove(current) else { return }
        waterUndo.append(WaterChange(before: current, after: nil))
    }

    func undoWater() {
        guard let change = waterUndo.last, let id = change.before?.id ?? change.after?.id else { return }
        guard get(WaterEntry.self, id) == change.after else {
            waterUndo.removeLast()
            return
        }
        let restored = change.before.map { put($0) } ?? change.after.map { remove($0) } ?? false
        if restored { waterUndo.removeLast() }
    }
}

struct HydrationView: View {
    @Environment(LocalStore.self) private var store
    @State private var scale: CalendarScale = .week
    @State private var date = Date.now
    @State private var selectedChartDate: Date?
    @State private var edit: WaterEntry?
    @State private var configuring = false
    @State private var reminders = false

    static let headings = ["Daily water", "Intake trend", "Intake history"].map {
        BookHeading(id: $0, title: $0, color: BookColor(0xCBE5FA))
    }

    var body: some View {
        let settings = store.waterSettings
        let range = scale.interval(around: date)
        let entries = store.waterEntries(in: range)
        let dayTotal = store.waterEntries(in: CalendarScale.day.interval(around: date)).reduce(0) { $0 + $1.milliliters }
        let enabled = store.reminderSettings.enabled && !store.reminderSettings.muted.contains(.water)
            && store.hydrationReminder.enabled
        let paused = enabled && (store.hydrationReminder.pausedUntil ?? .distantPast) > .now
        let reminderLabel = paused ? "Paused" : (enabled ? "On" : "Off")
        WellnessPage(title: "Hydration", appearance: settings.style) {
            Button("Reminders · \(reminderLabel)", systemImage: enabled ? "bell.fill" : "bell.slash") {
                reminders = true
            }.buttonStyle(.bordered).font(.body)
        } content: {
            WellnessDatePicker(date: $date)
            WellnessSection(heading: Self.headings[0], appearance: settings.style) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 28) {
                        bottle(dayTotal, settings)
                        hydrationSummary(dayTotal, settings)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        bottle(dayTotal, settings)
                        hydrationSummary(dayTotal, settings)
                    }
                }
            }
            Divider()
            WellnessSection(heading: Self.headings[1], appearance: settings.style) {
                Picker("Period", selection: $scale) {
                    ForEach(CalendarScale.allCases) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 320)
                Text("\(settings.unit.label(entries.reduce(0) { $0 + $1.milliliters })) total in this period")
                if entries.isEmpty { Text("No intake recorded in this period.").foregroundStyle(.secondary) }
                else { chart(entries: entries, range: range, settings: settings) }
            }
            Divider()
            WellnessSection(heading: Self.headings[2], appearance: settings.style) {
                if entries.isEmpty { Text("Logged drinks appear here.").foregroundStyle(.secondary) }
                ForEach(entries) { entry in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(settings.unit.label(entry.milliliters)).bold()
                            Text(entry.vessel.isEmpty ? "Custom amount" : entry.vessel).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(entry.date.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.secondary)
                        Button("Edit drink", systemImage: "pencil") { edit = entry }.labelStyle(.iconOnly).buttonStyle(.borderless)
                        DeleteButton(title: "drink") { store.deleteWater(entry) }
                    }
                }
            }
        }
        .toolbar {
            Button("Undo water change", systemImage: "arrow.uturn.backward") { store.undoWater() }
                .disabled(store.waterUndo.isEmpty)
            Button("Log water", systemImage: "plus") { edit = WaterEntry(date: Date.now.movingTime(to: date), milliliters: 0) }
                .keyboardShortcut("n", modifiers: .command)
            Button("Hydration settings", systemImage: "slider.horizontal.3") { configuring = true }
        }
        .sheet(item: $edit) { WaterEntryEditor(entry: $0, unit: settings.unit) }
        .sheet(isPresented: $configuring) { WaterSettingsEditor(settings: settings) }
        .sheet(isPresented: $reminders) { HydrationReminderEditor(rule: store.hydrationReminder) }
    }

    private func bottle(_ total: Double, _ settings: WaterSettings) -> some View {
        let fraction = min(1, max(0, total / settings.goal))
        let shape = BottleShape()
        return shape.fill(settings.fill.opacity(0.10))
            .overlay(alignment: .bottom) {
                GeometryReader { proxy in
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        Rectangle().fill(settings.fill.gradient).frame(height: proxy.size.height * fraction)
                    }
                }.clipShape(shape)
            }
            .overlay { shape.stroke(settings.outline, style: StrokeStyle(lineWidth: 2, lineJoin: .round)) }
            .frame(width: settings.bottleStyle == .wide ? 155 : 118, height: 206)
            .animation(.easeInOut(duration: 0.35), value: fraction)
            .accessibilityHidden(true)
    }

    private func hydrationSummary(_ total: Double, _ settings: WaterSettings) -> some View {
        VStack(alignment: .leading, spacing: 15) {
            Text(settings.unit.label(total)).font(settings.style.textFont(.title)).monospacedDigit()
            Text("Daily goal \(settings.unit.label(settings.goal))")
            Text("\(settings.unit.label(max(0, settings.goal - total))) remaining · \(number(total / settings.goal * 100))%")
                .bold()
            QuickWaterButtons(date: date, expanded: true)
        }
    }

    private func chart(entries: [WaterEntry], range: DateInterval, settings: WaterSettings) -> some View {
        let bins = Dictionary(grouping: entries) { entry in
            switch scale {
            case .day: Calendar.current.dateInterval(of: .hour, for: entry.date)?.start ?? entry.date
            case .week, .month: entry.date.day
            case .year: CalendarScale.month.interval(around: entry.date).start
            }
        }.mapValues { $0.reduce(0.0) { $0 + $1.milliliters } }
        let points = bins.keys.sorted()
        let unit: Calendar.Component = scale == .day ? .hour : (scale == .year ? .month : .day)
        let selected = selectedChartDate.flatMap { Calendar.current.dateInterval(of: unit, for: $0)?.start }
        return VStack(alignment: .leading, spacing: 6) {
            Chart {
                ForEach(points, id: \.self) { point in
                    BarMark(x: .value("Time", point, unit: unit),
                            y: .value(settings.unit.rawValue, bins[point, default: 0] / settings.unit.factor))
                        .foregroundStyle(settings.fill.gradient)
                }
                if let selected, range.includes(selected) {
                    RuleMark(x: .value("Selected", selected, unit: unit)).foregroundStyle(.secondary)
                }
                if scale == .week || scale == .month {
                    RuleMark(y: .value("Daily target", settings.goal / settings.unit.factor))
                        .foregroundStyle(Color.pine).lineStyle(StrokeStyle(dash: [4]))
                }
            }
            .chartXScale(domain: range.start...range.end)
            .chartXSelection(value: $selectedChartDate)
            .chartYAxisLabel(settings.unit.rawValue)
            .frame(height: 200)
            if let selected, range.includes(selected) {
                Text(bins[selected].map(settings.unit.label) ?? "No recorded intake for this interval.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct WaterProgress: View {
    var total: Double
    var settings: WaterSettings

    var body: some View {
        let fraction = min(1, total / max(settings.goal, 1))
        VStack(alignment: .leading, spacing: 7) {
            Text(settings.unit.label(total)).font(.system(.title2, design: .rounded).weight(.semibold))
            ProgressView(value: fraction).tint(.blue).accessibilityLabel("Water goal")
            Text("Daily goal \(settings.unit.label(settings.goal)) · \(settings.unit.label(max(0, settings.goal - total))) left · \(number(total / settings.goal * 100))%")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct QuickWaterButtons: View {
    @Environment(LocalStore.self) private var store
    var date: Date
    var expanded = false
    @State private var custom: WaterEntry?

    var body: some View {
        let settings = store.waterSettings
        let loggedAt = Date.now.movingTime(to: date)
        Group {
            if expanded {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 78), spacing: 8)], alignment: .leading, spacing: 8) {
                    ForEach(Array(settings.vessels.enumerated()), id: \.element.id) { index, vessel in
                        Button {
                            store.logWater(vessel, at: Date.now.movingTime(to: date))
                        } label: {
                            VStack(spacing: 3) {
                                Image(systemName: (vessel.symbol ?? WaterVesselIcon.allCases[min(index, 2)]).rawValue)
                                    .font(.title2)
                                Text(vessel.title).multilineTextAlignment(.center)
                                Text(settings.unit.label(vessel.milliliters)).monospacedDigit()
                            }.padding(5).frame(maxWidth: .infinity)
                        }.buttonStyle(.bordered)
                    }
                    Button("Custom", systemImage: "plus") { custom = WaterEntry(date: loggedAt, milliliters: 0) }
                        .buttonStyle(.bordered)
                }.frame(minWidth: 235, maxWidth: 460)
            } else {
                HStack {
                    Menu("Log water", systemImage: "drop") {
                        ForEach(settings.vessels) { vessel in
                            Button("\(vessel.title) · \(settings.unit.label(vessel.milliliters))") {
                                store.logWater(vessel, at: Date.now.movingTime(to: date))
                            }
                        }
                        Divider()
                        Button("Custom amount…") { custom = WaterEntry(date: loggedAt, milliliters: 0) }
                    }
                    if let vessel = settings.vessels.first {
                        Button("+\(settings.unit.label(vessel.milliliters))") { store.logWater(vessel, at: Date.now.movingTime(to: date)) }
                            .help("Log \(vessel.title)")
                    }
                }
            }
        }
        .sheet(item: $custom) { WaterEntryEditor(entry: $0, unit: settings.unit) }
    }
}

struct WaterEntryEditor: View {
    @Environment(LocalStore.self) private var store
    @State var entry: WaterEntry
    @State var unit: WaterUnit

    var body: some View {
        EditSheet(title: "Log water", valid: entry.milliliters.isFinite && entry.milliliters > 0 && entry.milliliters <= 100_000) {
            store.saveWater(entry)
        } content: {
            TextField("Amount", value: Binding(
                get: { entry.milliliters / unit.factor },
                set: { entry.milliliters = $0 * unit.factor }
            ), format: .number)
            Picker("Unit", selection: $unit) {
                ForEach(WaterUnit.allCases) { Text($0.rawValue).tag($0) }
            }
            DatePicker("Time", selection: $entry.date)
            TextField("Vessel", text: $entry.vessel)
        }
    }
}

struct WaterSettingsEditor: View {
    @Environment(LocalStore.self) private var store
    @State var settings: WaterSettings

    private var appearance: Binding<BookAppearance> {
        Binding(get: { settings.style }, set: { settings.appearance = $0 })
    }

    var body: some View {
        EditSheet(title: "Hydration settings",
                  valid: settings.goal.isFinite && settings.goal > 0 && settings.vessels.allSatisfy {
                      !$0.title.trimmed.isEmpty && $0.milliliters.isFinite && $0.milliliters > 0
                  }) {
            var preferences = store.preferences
            preferences.water = settings
            return store.put(preferences)
        } content: {
            Picker("Display unit", selection: $settings.unit) {
                ForEach(WaterUnit.allCases) { Text($0.rawValue).tag($0) }
            }
            TextField("Daily goal (mL)", value: $settings.goal, format: .number)
            Section("Quick log sizes") {
                ForEach($settings.vessels) { $vessel in
                    HStack {
                        TextField("Name", text: $vessel.title)
                        TextField("mL", value: $vessel.milliliters, format: .number)
                        Picker("Icon", selection: $vessel.symbol) {
                            Text("Automatic").tag(WaterVesselIcon?.none)
                            ForEach(WaterVesselIcon.allCases) { Text($0.title).tag(Optional($0)) }
                        }.labelsHidden()
                        Button("Remove size", systemImage: "minus.circle") {
                            settings.vessels.removeAll { $0.id == vessel.id }
                        }.labelStyle(.iconOnly)
                    }
                }
                Button("Add size", systemImage: "plus") { settings.vessels.append(WaterVessel(title: "", milliliters: 250)) }
            }
            Section("Appearance") {
                Picker("Bottle shape", selection: Binding(
                    get: { settings.bottleStyle ?? .slim }, set: { settings.bottleStyle = $0 }
                )) {
                    ForEach(BottleStyle.allCases) { Text($0.rawValue).tag($0) }
                }
                ColorPicker("Water color", selection: Binding(get: { settings.fill }, set: { settings.waterColor = BookColor($0) }),
                            supportsOpacity: false)
                ColorPicker("Bottle outline", selection: Binding(get: { settings.outline }, set: { settings.bottleColor = BookColor($0) }),
                            supportsOpacity: false)
                WellnessAppearanceFields(appearance: appearance, headings: HydrationView.headings)
            }
        }
    }
}


private struct BottleShape: Shape {
    func path(in rect: CGRect) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * rect.width, y: y * rect.height) }
        return Path { path in
            path.move(to: point(0.33, 0.02))
            path.addLine(to: point(0.67, 0.02))
            path.addQuadCurve(to: point(0.72, 0.055), control: point(0.72, 0.02))
            path.addLine(to: point(0.72, 0.16))
            path.addQuadCurve(to: point(0.96, 0.30), control: point(0.96, 0.23))
            path.addLine(to: point(0.96, 0.90))
            path.addQuadCurve(to: point(0.79, 0.98), control: point(0.96, 0.98))
            path.addLine(to: point(0.21, 0.98))
            path.addQuadCurve(to: point(0.04, 0.90), control: point(0.04, 0.98))
            path.addLine(to: point(0.04, 0.30))
            path.addQuadCurve(to: point(0.28, 0.16), control: point(0.04, 0.23))
            path.addLine(to: point(0.28, 0.055))
            path.addQuadCurve(to: point(0.33, 0.02), control: point(0.28, 0.02))
            path.closeSubpath()
        }
    }
}
