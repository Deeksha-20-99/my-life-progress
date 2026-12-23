import Charts
import SwiftUI

enum Nutrient: String, Codable, CaseIterable, Identifiable {
    case energy = "Calories", protein = "Protein", carbohydrate = "Carbohydrates", fat = "Fat", fiber = "Fiber"
    case sugar = "Sugar", addedSugar = "Added sugar", saturatedFat = "Saturated fat", sodium = "Sodium", cholesterol = "Cholesterol"
    case vitaminA = "Vitamin A", vitaminC = "Vitamin C", vitaminD = "Vitamin D", vitaminE = "Vitamin E"
    case vitaminK = "Vitamin K", thiamin = "Thiamin (B1)", riboflavin = "Riboflavin (B2)", niacin = "Niacin (B3)"
    case pantothenicAcid = "Pantothenic acid (B5)", vitaminB6 = "Vitamin B6", biotin = "Biotin (B7)"
    case folate = "Folate (B9)", vitaminB12 = "Vitamin B12", calcium = "Calcium", iron = "Iron"
    case magnesium = "Magnesium", potassium = "Potassium", zinc = "Zinc", phosphorus = "Phosphorus"
    case selenium = "Selenium", iodine = "Iodine", copper = "Copper", manganese = "Manganese"
    var id: Self { self }

    static let macros: [Self] = [.energy, .protein, .carbohydrate, .fat, .fiber]

    var unit: String {
        switch self {
        case .energy: "kcal"
        case .protein, .carbohydrate, .fat, .fiber, .sugar, .addedSugar, .saturatedFat: "g"
        case .vitaminA, .vitaminD, .vitaminK, .biotin, .folate, .vitaminB12, .selenium, .iodine: "µg"
        default: "mg"
        }
    }
}

struct NutritionFacts: Codable, Equatable {
    var amounts: [Nutrient: Double] = [:]

    private var sourceCount: Int?
    private var knownCounts: [Nutrient: Int]?

    init(amounts: [Nutrient: Double] = [:]) { self.amounts = amounts }

    var sources: Int { sourceCount ?? 1 }

    func known(_ nutrient: Nutrient) -> Int {
        knownCounts?[nutrient] ?? (amounts[nutrient] == nil ? 0 : 1)
    }

    func coverage(_ nutrient: Nutrient) -> String? {
        guard sources > 0, known(nutrient) < sources else { return nil }
        return "\(known(nutrient))/\(sources) sources"
    }

    func scaled(_ multiplier: Double) -> Self {
        var result = self
        result.amounts = amounts.mapValues { $0 * multiplier }
        return result
    }

    static func sum(_ facts: [Self]) -> Self {
        var result = Self()
        result.sourceCount = facts.reduce(0) { $0 + $1.sources }
        result.knownCounts = [:]
        for item in facts {
            for (nutrient, amount) in item.amounts {
                result.amounts[nutrient, default: 0] += amount
                result.knownCounts?[nutrient, default: 0] += item.known(nutrient)
            }
        }
        return result
    }

    mutating func set(_ nutrient: Nutrient, to amount: Double?) {
        amounts[nutrient] = amount
        if let sourceCount { knownCounts?[nutrient] = amount == nil ? 0 : sourceCount }
    }

    func value(_ nutrient: Nutrient) -> String {
        guard let amount = amounts[nutrient] else { return "—" }
        return "\(number(amount, digits: 2)) \(nutrient.unit)"
    }
}

enum FoodKind: String, Codable, CaseIterable, Identifiable {
    case food = "Food", recipe = "Recipe", supplement = "Supplement"
    var id: Self { self }
}

struct RecipeIngredient: Codable, Equatable, Identifiable {
    var id = UUID()
    var foodID: UUID
    var servings: Double = 1
    var detail: IngredientDetail?

    func facts(using catalog: [Food]) -> NutritionFacts {
        let food = catalog.first { $0.id == foodID && $0.kind == .food }
        guard let detail else { return food?.label.scaled(servings) ?? NutritionFacts() }
        let ownLabel = detail.nutrition
        let facts = ownLabel ?? food?.label ?? NutritionFacts()
        let portion = ownLabel == nil ? food?.portionGrams : detail.labelGrams
        if let grams = detail.grams, let portion, portion > 0 {
            return facts.scaled(grams / portion)
        }
        if detail.unit == .serving, (ownLabel == nil || !detail.perHundredGrams),
           ownLabel != nil || food?.portionGrams == nil || detail.grams == nil {
            return facts.scaled(detail.quantity)
        }
        return NutritionFacts()
    }
}

struct Food: PlannerRecord {
    static let kind = "food"
    var id = UUID()
    var title = ""
    var kind: FoodKind = .food
    var serving = "1 serving"
    var label = NutritionFacts()
    var recipeYield: Double = 1
    var ingredients: [RecipeIngredient] = []
    var notes = ""
    var vegetarian = false
    var favorite = false

    var portionGrams: Double?
    var category: String?
    var archived: Bool?
    var recipe: RecipeDetail?
    var versionID: UUID?

    func batchFacts(using catalog: [Food]) -> NutritionFacts {
        NutritionFacts.sum(ingredients.map { $0.facts(using: catalog) })
    }

    func facts(using catalog: [Food]) -> NutritionFacts {
        guard kind == .recipe else { return label }
        guard !ingredients.isEmpty else { return NutritionFacts() }
        return batchFacts(using: catalog).scaled(1 / max(recipeYield, .leastNonzeroMagnitude))
    }

    var servingGrams: Double? {
        kind == .recipe ? recipe?.cookedGrams.map { $0 / recipeYield } : portionGrams
    }

    var isValidRecord: Bool {
        recipeYield.isFinite && recipeYield > 0 && (portionGrams?.isPositiveAmount ?? true)
            && (recipe?.cookedGrams?.isPositiveAmount ?? true)
            && ingredients.allSatisfy { $0.servings.isPositiveAmount && ($0.detail?.isValid ?? true) }
    }
}

enum Meal: String, Codable, CaseIterable, Identifiable {
    case breakfast = "Breakfast", lunch = "Lunch", dinner = "Dinner", snacks = "Snacks", supplement = "Supplements"
    var id: Self { self }
    var hour: Int {
        switch self {
        case .breakfast: 8
        case .lunch: 12
        case .dinner: 18
        case .snacks: 15
        case .supplement: 9
        }
    }
}

private enum FoodPortionUnit: String, CaseIterable, Identifiable {
    case servings = "Servings", grams = "Grams", custom = "Custom portion"
    var id: Self { self }
}

struct CustomFoodPortion: Codable, Equatable {
    var title = ""
    var servings: Double = 1
}

struct FoodEntry: PlannerRecord {
    static let kind = "food-entry"
    var id = UUID()
    var foodID: UUID?
    var title = ""
    var serving = ""
    var facts = NutritionFacts()
    var date = Date.now
    var meal: Meal = .breakfast
    var planned: Double?
    var actual: Double?
    var muteReminder: Bool?
    var categoryID: UUID?
    var sourceKind: FoodKind?
    var gramsPerServing: Double?
    var recipeVersionID: UUID?
    var dose: SupplementDose?
    var customPortion: CustomFoodPortion?

    var isValidRecord: Bool {
        [planned, actual].compactMap { $0 }.allSatisfy { $0.isFinite && $0 >= 0 }
            && (gramsPerServing?.isPositiveAmount ?? true) && (customPortion?.servings.isPositiveAmount ?? true)
            && (dose == nil || (dose?.status == .taken ? actual == 1 : actual == nil))
    }

    func portionText(_ servings: Double) -> String {
        if let customPortion, !customPortion.title.trimmed.isEmpty {
            return "\(number(servings / customPortion.servings, digits: 2)) × \(customPortion.title)"
        }
        return "\(number(servings, digits: 2)) × \(serving)"
    }

    var diaryDate: Date { dose?.diaryDate ?? date }
    var consumedFacts: NutritionFacts? { actual.map { facts.scaled($0) } }
    var plannedFacts: NutritionFacts? { planned.map { facts.scaled($0) } }

    mutating func select(_ food: Food, catalog: [Food]) {
        foodID = food.id
        title = food.title
        serving = food.serving
        facts = food.facts(using: catalog)
        sourceKind = food.kind
        gramsPerServing = food.servingGrams
        recipeVersionID = food.versionID
        if food.kind == .supplement { meal = .supplement }
        else if meal == .supplement { meal = .breakfast }
    }
}

extension LocalStore {
    func foodEntries(in range: DateInterval) -> [FoodEntry] {
        all(FoodEntry.self).filter { range.includes($0.diaryDate) }.sorted { $0.diaryDate < $1.diaryDate }
    }

    func nutrition(in range: DateInterval) -> NutritionFacts {
        NutritionFacts.sum(foodEntries(in: range).compactMap(\.consumedFacts))
    }

    var mealCategories: [MealCategory] { preferences.mealCategories ?? [] }

    func mealTitle(_ entry: FoodEntry) -> String {
        mealCategories.first { $0.id == entry.categoryID }?.title ?? entry.meal.rawValue
    }

    var nutritionTargets: NutritionFacts { preferences.nutritionTargets ?? NutritionFacts() }
}

struct NutritionSummary: View {
    var facts: NutritionFacts

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 8)], alignment: .leading, spacing: 8) {
            ForEach(Nutrient.macros) { nutrient in
                VStack(alignment: .leading, spacing: 4) {
                    Text(facts.value(nutrient)).font(.system(.callout, design: .rounded).bold())
                        .monospacedDigit().accessibilityLabel(facts.amounts[nutrient] == nil ? "No data" : facts.value(nutrient))
                    Text(nutrient.rawValue).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    if let coverage = facts.coverage(nutrient) {
                        Text(coverage).font(.caption2).foregroundStyle(.secondary)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

struct FoodEntryEditor: View {
    @Environment(LocalStore.self) private var store
    @State var entry: FoodEntry
    @State private var portionUnit: FoodPortionUnit
    @State private var search = ""

    init(entry: FoodEntry) {
        _entry = State(initialValue: entry)
        _portionUnit = State(initialValue: entry.customPortion == nil ? .servings : .custom)
    }

    var body: some View {
        let counts = Dictionary(grouping: store.all(FoodEntry.self).filter { $0.actual != nil }, by: \.foodID)
        let catalog = store.all(Food.self).filter { $0.archived != true || $0.id == entry.foodID }.sorted {
            if $0.favorite != $1.favorite { return $0.favorite }
            let lhs = counts[$0.id]?.count ?? 0
            let rhs = counts[$1.id]?.count ?? 0
            return lhs == rhs ? $0.title.localizedStandardCompare($1.title) == .orderedAscending : lhs > rhs
        }
        return EditSheet(title: "Food diary entry",
                         valid: !entry.title.trimmed.isEmpty && (entry.planned != nil || entry.actual != nil)
                            && entry.isValidRecord) {
            store.put(entry)
        } content: {
            TextField("Search saved foods and recipes", text: $search)
            Menu("Choose saved food or recipe") {
                ForEach(catalog.filter { $0.title.matches(search) }) { food in
                    Button(food.favorite ? "★ \(food.title)" : food.title) {
                        let selected = store.entry(for: food, date: entry.date, meal: entry.meal)
                        entry.foodID = selected.foodID
                        entry.title = selected.title
                        entry.serving = selected.serving
                        entry.facts = selected.facts
                        entry.sourceKind = selected.sourceKind
                        entry.recipeVersionID = selected.recipeVersionID
                        entry.gramsPerServing = selected.gramsPerServing
                        if entry.gramsPerServing == nil && portionUnit == .grams { portionUnit = .servings }
                        entry.meal = selected.meal
                        if entry.meal == .supplement { entry.categoryID = nil }
                    }
                }
            }
            TextField("Name", text: $entry.title)
            TextField("Serving or custom portion", text: $entry.serving, prompt: Text("e.g. 1 bowl or 100 g"))
            DisclosureGroup("Nutrition label per serving") { NutrientFields(facts: $entry.facts) }
            Picker("Meal", selection: Binding(
                get: { entry.categoryID?.uuidString ?? entry.meal.rawValue },
                set: { key in
                    if let category = store.mealCategories.first(where: { $0.id.uuidString == key }) {
                        entry.categoryID = category.id
                        entry.meal = category.meal
                    } else if let meal = Meal(rawValue: key) {
                        entry.categoryID = nil
                        entry.meal = meal
                    }
                }
            )) {
                ForEach(Meal.allCases) { Text($0.rawValue).tag($0.rawValue) }
                ForEach(store.mealCategories) { Text($0.title).tag($0.id.uuidString) }
            }
            DatePicker("When", selection: $entry.date)
            if let weight = entry.gramsPerServing {
                LabeledContent("Weight per serving", value: "\(number(weight, digits: 2)) g")
            }
            Picker("Measure portions in", selection: $portionUnit) {
                Text(FoodPortionUnit.servings.rawValue).tag(FoodPortionUnit.servings)
                if entry.gramsPerServing != nil { Text(FoodPortionUnit.grams.rawValue).tag(FoodPortionUnit.grams) }
                Text(FoodPortionUnit.custom.rawValue).tag(FoodPortionUnit.custom)
            }.pickerStyle(.segmented)
                .onChange(of: portionUnit) { _, mode in
                    entry.customPortion = mode == .custom ? entry.customPortion ?? CustomFoodPortion() : nil
                }
            if portionUnit == .custom {
                TextField("Portion name", text: Binding(
                    get: { entry.customPortion?.title ?? "" }, set: { entry.customPortion?.title = $0 }
                ), prompt: Text("e.g. small bowl"))
                TextField("Standard servings per custom portion", value: Binding(
                    get: { entry.customPortion?.servings ?? 1 }, set: { entry.customPortion?.servings = $0 }
                ), format: .number)
            }
            let factor = portionFactor
            let unit = portionUnit == .custom ? "custom portions" : portionUnit.rawValue.lowercased()
            OptionalAmountField(title: "Planned \(unit)", value: portions($entry.planned, factor: factor), defaultValue: factor)
            if entry.planned != nil {
                Toggle("Notify at planned time", isOn: Binding(
                    get: { entry.muteReminder != true }, set: { entry.muteReminder = !$0 }
                ))
            }
            OptionalAmountField(title: "Actual \(unit)", value: portions($entry.actual, factor: factor), defaultValue: factor)
            if let facts = entry.consumedFacts ?? entry.plannedFacts {
                LabeledContent("Portion calories", value: facts.value(.energy))
            }
        }
    }

    private var portionFactor: Double {
        switch portionUnit {
        case .servings: 1
        case .grams: entry.gramsPerServing ?? 1
        case .custom: 1 / max(entry.customPortion?.servings ?? 1, 0.000_001)
        }
    }

    private func portions(_ value: Binding<Double?>, factor: Double) -> Binding<Double?> {
        Binding(get: { value.wrappedValue.map { $0 * factor } }, set: { value.wrappedValue = $0.map { $0 / factor } })
    }
}

struct NutritionTargetsEditor: View {
    @Environment(LocalStore.self) private var store
    @State var facts: NutritionFacts

    var body: some View {
        EditSheet(title: "Daily nutrient targets") {
            var settings = store.preferences
            settings.nutritionTargets = facts
            return store.put(settings)
        } content: {
            NutrientFields(facts: $facts)
        }
    }
}

struct NutrientFields: View {
    @Binding var facts: NutritionFacts

    var body: some View {
        ForEach(Nutrient.allCases) { nutrient in
            TextField("\(nutrient.rawValue) (\(nutrient.unit))", value: Binding(
                get: { facts.amounts[nutrient] },
                set: { value in
                    facts.set(nutrient, to: value.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil })
                }
            ), format: .number)
        }
    }
}

struct OptionalAmountField: View {
    var title: String
    @Binding var value: Double?
    var defaultValue: Double

    var body: some View {
        Toggle(title, isOn: Binding(
            get: { value != nil }, set: { value = $0 ? defaultValue : nil }
        ))
        if value != nil {
            TextField(title, value: Binding(get: { value ?? defaultValue }, set: { value = $0 }), format: .number)
        }
    }
}
