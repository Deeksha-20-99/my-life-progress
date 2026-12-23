import Charts
import SwiftUI

private enum NutritionTab: String, CaseIterable, Identifiable {
    case diary = "Food Diary", recipes = "My Recipes", supplements = "Supplements"
    var id: Self { self }
}

extension Nutrient {
    var tint: Color {
        switch self {
        case .energy: BookColor(0xBF6942).color
        case .protein: BookColor(0x7964AE).color
        case .carbohydrate: BookColor(0x3B826C).color
        case .fat, .saturatedFat: BookColor(0xA97525).color
        default: BookColor(0x4079AD).color
        }
    }
}

extension Meal {
    var heading: BookHeading {
        let pastel: UInt32
        switch self {
        case .breakfast: pastel = 0xFFF0A8
        case .lunch: pastel = 0xD4EDC3
        case .snacks: pastel = 0xFFD9C0
        case .dinner: pastel = 0xCBE5FA
        case .supplement: pastel = 0xE5D6FA
        }
        return BookHeading(id: "meal.\(rawValue)", title: rawValue, color: BookColor(pastel))
    }
}

extension MealCategory {
    var heading: BookHeading { BookHeading(id: id.uuidString, title: title, color: meal.heading.color) }
}

extension SupplementRoutine {
    var heading: BookHeading {
        BookHeading(id: "dose.\(rawValue)", title: rawValue, color: BookColor(self == .morning ? 0xFFF0A8 : 0xD4EDC3))
    }
}

struct NutritionView: View {
    @Environment(LocalStore.self) private var store
    @State private var tab = NutritionTab.diary
    @State private var date = Date.now
    @State private var entry: FoodEntry?
    @State private var recipe: Food?
    @State private var recipeLog: FoodEntry?
    @State private var targets = false
    @State private var settings = false
    @State private var library = false
    @State private var copying = false

    static let dailyHeading = BookHeading(id: "intake", title: "Daily nutrition", color: BookColor(0xF8DFAB))
    static let recipeHeading = BookHeading(id: "recipes", title: "Cookbook", color: BookColor(0xFFD9C0))

    var body: some View {
        let appearance = store.nutritionAppearance
        WellnessPage(title: "Nutrition", appearance: appearance) {
            Picker("Nutrition page", selection: $tab) {
                ForEach(NutritionTab.allCases) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).labelsHidden().fixedSize().font(.body)
        } content: {
            switch tab {
            case .diary: diary(appearance)
            case .recipes:
                CookbookView(date: date, edit: { recipe = $0 }, log: { entry = $0 },
                             appearance: appearance)
            case .supplements:
                SupplementDiary(date: $date, appearance: appearance)
            }
        }
        .toolbar {
            if tab == .diary {
                Button("Log food", systemImage: "plus") { newEntry(.breakfast) }.keyboardShortcut("n", modifiers: .command)
            }
            Button("Nutrition appearance and meal categories", systemImage: "slider.horizontal.3") { settings = true }
        }
        .sheet(item: $entry) { FoodEntryEditor(entry: $0) }
        .sheet(item: $recipe, onDismiss: {
            if let recipeLog { entry = recipeLog }
            recipeLog = nil
        }) { RecipeEditor(food: $0, date: date, log: { recipeLog = $0 }) }
        .sheet(isPresented: $targets) { NutritionTargetsEditor(facts: store.nutritionTargets) }
        .sheet(isPresented: $settings) {
            NutritionAppearanceEditor(appearance: appearance, categories: store.mealCategories)
        }
        .sheet(isPresented: $library) { CustomFoodsView(date: date) }
        .sheet(isPresented: $copying) { CopyMealsView(destination: date) }
    }

    private func diary(_ appearance: BookAppearance) -> some View {
        let day = CalendarScale.day.interval(around: date)
        let entries = store.foodEntries(in: day)
        let custom = store.mealCategories
        return Group {
            WellnessDatePicker(date: $date)
            ViewThatFits(in: .horizontal) {
                HStack { diaryActions }
                VStack(alignment: .leading) { diaryActions }
            }.font(.body)
            WellnessSection(heading: Self.dailyHeading, appearance: appearance) {
                NutrientReport(date: date, entries: entries, appearance: appearance)
            }
            ForEach([Meal.breakfast, .lunch, .snacks, .dinner]) { meal in
                mealSection(meal.heading, meal: meal, category: nil, appearance: appearance,
                            entries: entries.filter { $0.meal == meal && $0.dose == nil && itemCategory($0) == nil })
            }
            ForEach(custom) { category in
                mealSection(category.heading, meal: category.meal, category: category.id, appearance: appearance,
                            entries: entries.filter { $0.categoryID == category.id && $0.dose == nil })
            }
            let doses = entries.filter { $0.meal == .supplement && ($0.dose == nil || $0.actual != nil) }
            if !doses.isEmpty {
                mealSection(Meal.supplement.heading, meal: .supplement, category: nil, appearance: appearance, entries: doses)
            }
        }
    }

    private var diaryActions: some View {
        Group {
            Button("Custom foods", systemImage: "books.vertical") { library = true }
            Button("Copy meals", systemImage: "doc.on.doc") { copying = true }
            Button("Nutrient targets", systemImage: "target") { targets = true }
        }
    }

    private func itemCategory(_ item: FoodEntry) -> UUID? {
        store.mealCategories.contains { $0.id == item.categoryID } ? item.categoryID : nil
    }

    private func mealSection(_ heading: BookHeading, meal: Meal, category: UUID?, appearance: BookAppearance,
                             entries: [FoodEntry]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            WellnessSection(heading: heading, appearance: appearance) {
                ForEach(entries) { item in
                    entryRow(item)
                }
                if meal != .supplement {
                    HStack {
                        Button("Add item", systemImage: "plus") { newEntry(meal, category: category) }
                        Button("Plan item", systemImage: "calendar.badge.plus") { newEntry(meal, category: category, planned: true) }
                    }.buttonStyle(.borderless)
                }
            }
        }
    }

    private func entryRow(_ item: FoodEntry) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).bold()
                Text([item.planned.map { "Planned \(item.portionText($0))" },
                      item.actual.map { "Logged \(item.portionText($0))" }]
                    .compactMap { $0 }.joined(separator: " · "))
                    .foregroundStyle(.secondary)
                if let facts = item.consumedFacts ?? item.plannedFacts {
                    Text(Nutrient.macros.map { "\($0.rawValue) \(facts.value($0))" }.joined(separator: " · "))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 6)
            if item.dose == nil {
                if item.actual == nil, let planned = item.planned {
                    Button("Log planned", systemImage: "checkmark") {
                        var logged = item
                        logged.actual = planned
                        entry = logged
                    }.labelStyle(.iconOnly).help("Log planned meal")
                }
                Button("Edit entry", systemImage: "pencil") { entry = item }.labelStyle(.iconOnly)
                Button("Duplicate entry", systemImage: "plus.square.on.square") {
                    var copy = item
                    copy.id = UUID()
                    entry = copy
                }.labelStyle(.iconOnly)
                DeleteButton(title: item.title) { store.remove(item) }
            } else {
                Button("Show supplement", systemImage: "pills") { tab = .supplements }.labelStyle(.iconOnly)
            }
        }.buttonStyle(.borderless)
    }

    private func newEntry(_ meal: Meal, category: UUID? = nil, planned: Bool = false) {
        entry = FoodEntry(date: date.atHour(meal.hour), meal: meal, planned: planned ? 1 : nil,
                          actual: planned ? nil : 1, categoryID: category)
    }
}

private struct NutrientReport: View {
    @Environment(LocalStore.self) private var store
    var date: Date
    var entries: [FoodEntry]
    var appearance: BookAppearance
    @State private var scale = CalendarScale.week
    @State private var nutrient = Nutrient.energy

    var body: some View {
        let actual = NutritionFacts.sum(entries.compactMap(\.consumedFacts))
        let planned = NutritionFacts.sum(entries.compactMap(\.plannedFacts))
        let target = store.nutritionTargets
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 28) { calories(actual, target); macros(actual, target) }
            VStack(alignment: .leading) { calories(actual, target); macros(actual, target) }
        }
        if actual.sources > 0, Nutrient.allCases.contains(where: { actual.coverage($0) != nil }) {
            Text("Some totals are incomplete. A dash means no data was recorded.").foregroundStyle(.secondary)
        }
        DisclosureGroup("All nutrients and sources") {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Nutrient.allCases) { key in
                    VStack(alignment: .leading, spacing: 4) {
                        nutrientRow(key, actual: actual, targets: target)
                        Text("Planned \(planned.value(key))" + (planned.coverage(key).map { " (\($0))" } ?? ""))
                            .foregroundStyle(.secondary)
                        if actual.sources > 0 { Text(contributions(key)).foregroundStyle(.secondary) }
                    }
                    Divider()
                }
            }.padding(.vertical, 8)
        }
        DisclosureGroup("Nutrition trends") {
            trends.padding(.vertical, 8)
        }
    }

    private func calories(_ actual: NutritionFacts, _ target: NutritionFacts) -> some View {
        let ratio = fraction(.energy, actual, target)
        return VStack(alignment: .center, spacing: 8) {
            ZStack {
                Circle().stroke(Nutrient.energy.tint.opacity(0.18), lineWidth: 8)
                Circle().trim(from: 0, to: min(1, ratio ?? 0))
                    .stroke(Nutrient.energy.tint, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 2) {
                    Text(actual.value(.energy)).bold()
                    Text(ratio.map { "\(number($0 * 100))%" } ?? "Calories")
                }
                .multilineTextAlignment(.center)
                .padding(12)
            }
            .frame(width: 126, height: 126)
            Text(remaining(.energy, actual, target))
            if let coverage = actual.coverage(.energy) { Text(coverage).foregroundStyle(.secondary) }
        }
        .accessibilityElement(children: .combine)
    }

    private func macros(_ actual: NutritionFacts, _ target: NutritionFacts) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach([Nutrient.protein, .carbohydrate, .fat]) { key in
                nutrientRow(key, actual: actual, targets: target)
            }
        }.frame(minWidth: 245, maxWidth: .infinity)
    }

    private func nutrientRow(_ key: Nutrient, actual: NutritionFacts, targets: NutritionFacts) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(key.rawValue).bold()
                Spacer()
                Text(actual.value(key)).monospacedDigit()
            }
            if let ratio = fraction(key, actual, targets) {
                ProgressView(value: min(1, ratio)).tint(key.tint).accessibilityLabel(key.rawValue)
            }
            Text([
                remaining(key, actual, targets),
                fraction(key, actual, targets).map { "\(number($0 * 100))% of target" },
                actual.coverage(key)
            ].compactMap { $0 }.joined(separator: " · "))
            .foregroundStyle(.secondary)
        }
    }

    private func fraction(_ key: Nutrient, _ actual: NutritionFacts, _ target: NutritionFacts) -> Double? {
        guard let goal = target.amounts[key], goal > 0, let consumed = actual.amounts[key] else { return nil }
        return consumed / goal
    }

    private func remaining(_ key: Nutrient, _ actual: NutritionFacts, _ target: NutritionFacts) -> String {
        guard let goal = target.amounts[key] else { return "No target" }
        let label = "Target \(target.value(key))"
        guard let consumed = actual.amounts[key] else { return label }
        return "\(label) · \(number(max(0, goal - consumed), digits: 2)) \(key.unit) remaining"
    }

    private func contributions(_ key: Nutrient) -> String {
        FoodKind.allCases.map { kind in
            let contributions = entries.filter { item in
                (item.sourceKind ?? (item.meal == .supplement ? .supplement : store.get(Food.self, item.foodID)?.kind ?? .food)) == kind
            }.compactMap(\.consumedFacts)
            let facts = NutritionFacts.sum(contributions)
            return "\(kind.rawValue) \(facts.value(key))" + (facts.coverage(key).map { " (\($0))" } ?? "")
        }.joined(separator: " · ")
    }

    private var trends: some View {
        let range = scale.interval(around: date)
        let groups = Dictionary(grouping: store.foodEntries(in: range), by: { item in
            scale == .day ? Calendar.current.dateInterval(of: .hour, for: item.diaryDate)?.start ?? item.diaryDate : item.diaryDate.day
        })
        let data = groups.keys.sorted().map { day in
            (date: day, facts: NutritionFacts.sum(groups[day, default: []].compactMap(\.consumedFacts)))
        }
        let known = data.filter { $0.facts.amounts[nutrient] != nil }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker("Period", selection: $scale) {
                    ForEach([CalendarScale.day, .week, .month]) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
                Picker("Nutrient", selection: $nutrient) {
                    ForEach(Nutrient.allCases) { Text($0.rawValue).tag($0) }
                }
            }
            if known.isEmpty {
                Text("No \(nutrient.rawValue.lowercased()) values recorded in this period.").foregroundStyle(.secondary)
            } else {
                Chart(known, id: \.date) { point in
                    BarMark(x: .value("Date", point.date, unit: scale == .day ? .hour : .day),
                            y: .value(nutrient.rawValue, point.facts.amounts[nutrient] ?? 0))
                        .foregroundStyle(nutrient.tint.opacity(point.facts.coverage(nutrient) == nil ? 1 : 0.48))
                }
                .chartXScale(domain: range.start...range.end)
                .chartYAxisLabel(nutrient.unit)
                .frame(height: 175)
                if data.contains(where: { $0.facts.coverage(nutrient) != nil }) {
                    Text("Lighter bars indicate partial data.").foregroundStyle(.secondary)
                }
            }
        }
    }
}

private struct CopyMealsView: View {
    @Environment(LocalStore.self) private var store
    var destination: Date
    @State private var source: Date

    init(destination: Date) {
        self.destination = destination
        _source = State(initialValue: destination.adding(.day, -1))
    }

    var body: some View {
        let entries = store.foodEntries(in: CalendarScale.day.interval(around: source)).filter {
            $0.meal != .supplement && ($0.planned != nil || $0.actual != nil)
        }
        EditSheet(title: "Copy meals to \(destination.formatted(date: .abbreviated, time: .omitted))",
                  valid: !source.sameDay(as: destination) && !entries.isEmpty) {
            let copies = entries.map { original in
                var copy = original
                copy.id = UUID()
                copy.date = original.date.movingTime(to: destination)
                copy.planned = original.planned ?? original.actual
                copy.actual = nil
                return copy
            }
            return store.putTogether(copies)
        } content: {
            DatePicker("From date", selection: $source, displayedComponents: .date)
            Text("Entries are copied as planned meals.")
            ForEach(entries) { Text($0.title) }
        }
    }
}

private struct NutritionAppearanceEditor: View {
    @Environment(LocalStore.self) private var store
    @State var appearance: BookAppearance
    @State var categories: [MealCategory]

    var body: some View {
        let headings = [NutritionView.dailyHeading, NutritionView.recipeHeading, RecipeEditor.ingredientHeading,
                        RecipeEditor.instructionHeading] + Meal.allCases.map(\.heading)
            + SupplementRoutine.allCases.map(\.heading) + categories.map(\.heading)
        EditSheet(title: "Nutrition preferences", valid: categories.allSatisfy {
            !$0.title.trimmed.isEmpty
        } && Set(categories.map { $0.title.trimmed.lowercased() }).count == categories.count) {
            var prefs = store.preferences
            prefs.nutritionAppearance = appearance
            prefs.mealCategories = categories
            return store.put(prefs)
        } content: {
            Section("Meal categories") {
                ForEach($categories) { $category in
                    HStack {
                        TextField("Name", text: $category.title)
                        Picker("Default time", selection: $category.meal) {
                            ForEach([Meal.breakfast, .lunch, .snacks, .dinner]) { Text($0.rawValue).tag($0) }
                        }
                        DeleteButton(title: category.title) { categories.removeAll { $0.id == category.id } }
                    }
                }
                Button("Add category", systemImage: "plus") { categories.append(MealCategory(title: "")) }
            }
            Section("Appearance") { WellnessAppearanceFields(appearance: $appearance, headings: headings) }
        }
    }
}
