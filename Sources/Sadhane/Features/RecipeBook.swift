import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

struct CookbookView: View {
    @Environment(LocalStore.self) private var store
    var date: Date
    var edit: (Food) -> Void
    var log: (FoodEntry) -> Void
    var appearance: BookAppearance
    @State private var search = ""
    @State private var favorites = false
    @State private var vegetarian = false
    @State private var archived = false
    @State private var category = ""

    var body: some View {
        let recipes = store.all(Food.self).filter { $0.kind == .recipe }
        let categories = Set(recipes.compactMap(\.category).filter { !$0.isEmpty }).sorted()
        let filtered = recipes.filter {
            (!favorites || $0.favorite) && (!vegetarian || $0.vegetarian) && (archived || $0.archived != true)
                && (category.isEmpty || $0.category == category)
                && ($0.title.matches(search) || ($0.recipe?.description ?? "").matches(search) || $0.notes.matches(search))
        }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        WellnessSection(heading: NutritionView.recipeHeading, appearance: appearance) {
            HStack {
                TextField("Search recipes", text: $search).textFieldStyle(.roundedBorder)
                Menu("New recipe", systemImage: "plus") {
                    Button("Blank recipe") { edit(Food(kind: .recipe)) }.keyboardShortcut("n", modifiers: .command)
                    Menu("Homemade Indian recipe") {
                        ForEach(["Dal tadka", "Chana masala", "Vegetable poha", "Rajma", "Palak paneer", "Khichdi", "Idli", "Roti"],
                                id: \.self) { name in
                            Button(name) { edit(Food(title: name, kind: .recipe, vegetarian: true)) }
                        }
                    }
                }.fixedSize()
            }
            ViewThatFits(in: .horizontal) {
                HStack { filters(categories) }
                VStack(alignment: .leading) { filters(categories) }
            }
            if filtered.isEmpty { Text("No matching recipes.").foregroundStyle(.secondary) }
            ForEach(filtered) { recipe in
                Divider()
                HStack(spacing: 12) {
                    if let photo = recipe.recipe?.primaryPhoto {
                        RecipeImage(photo: photo, size: 62)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Button { edit(recipe) } label: {
                            Text(recipe.title).font(appearance.textFont(.section))
                        }.buttonStyle(.plain)
                        Text([recipe.category, "\(number(recipe.recipeYield, digits: 2)) servings",
                              recipe.archived == true ? "Archived" : nil].compactMap { $0 }.joined(separator: " · "))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Button("Log to Food Diary", systemImage: "plus") {
                        log(store.entry(for: recipe, date: date.atHour(Meal.breakfast.hour)))
                    }.buttonStyle(.bordered)
                    Menu("Recipe actions", systemImage: "ellipsis.circle") {
                        Button("Edit") { edit(recipe) }
                        Button(recipe.favorite ? "Remove favorite" : "Favorite") {
                            var updated = recipe
                            updated.favorite.toggle()
                            store.put(updated)
                        }
                        Button("Duplicate") {
                            var copy = recipe
                            copy.id = UUID()
                            copy.title += " copy"
                            copy.archived = false
                            copy.versionID = nil
                            edit(copy)
                        }
                        Button(recipe.archived == true ? "Unarchive" : "Archive") {
                            var updated = recipe
                            updated.archived = recipe.archived != true
                            store.put(updated)
                        }
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    DeleteButton(title: recipe.title) { store.remove(recipe) }
                }
            }
        }
    }

    private func filters(_ categories: [String]) -> some View {
        Group {
            Toggle("Favorites", isOn: $favorites)
            Toggle("Vegetarian", isOn: $vegetarian)
            Toggle("Show archived", isOn: $archived)
            Picker("Category", selection: $category) {
                Text("All").tag("")
                ForEach(categories, id: \.self) { Text($0).tag($0) }
            }
        }
    }
}

struct CustomFoodsView: View {
    @Environment(LocalStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var date: Date
    @State private var search = ""
    @State private var favorites = false
    @State private var vegetarian = false
    @State private var editing: Food?
    @State private var logging: FoodEntry?

    var body: some View {
        let counts = Dictionary(grouping: store.all(FoodEntry.self).filter { $0.actual != nil }, by: \.foodID)
        let foods = store.all(Food.self).filter {
            $0.kind != .recipe && $0.title.matches(search) && (!favorites || $0.favorite) && (!vegetarian || $0.vegetarian)
        }.sorted {
            if $0.favorite != $1.favorite { return $0.favorite }
            let lhs = counts[$0.id]?.count ?? 0
            let rhs = counts[$1.id]?.count ?? 0
            return lhs == rhs ? $0.title.localizedStandardCompare($1.title) == .orderedAscending : lhs > rhs
        }
        VStack(alignment: .leading, spacing: 12) {
            Text("Custom foods").font(store.nutritionAppearance.textFont(.title))
            HStack {
                TextField("Search saved foods", text: $search)
                Toggle("Favorites", isOn: $favorites)
                Toggle("Vegetarian", isOn: $vegetarian)
            }
            List(foods) { food in
                HStack {
                    Button(food.favorite ? "Remove favorite" : "Add favorite", systemImage: food.favorite ? "star.fill" : "star") {
                        var changed = food
                        changed.favorite.toggle()
                        store.put(changed)
                    }.labelStyle(.iconOnly)
                    VStack(alignment: .leading) {
                        Text(food.title).bold()
                        Text("\(food.serving) · \(counts[food.id]?.count ?? 0) logs").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Log") { logging = store.entry(for: food, date: Date.now.movingTime(to: date)) }
                    Button("Edit", systemImage: "pencil") { editing = food }.labelStyle(.iconOnly)
                    DeleteButton(title: food.title) {
                        if store.all(Food.self).contains(where: { $0.ingredients.contains { $0.foodID == food.id } }) {
                            store.errorMessage = "Remove this food from its current recipes before deleting it."
                        } else { store.remove(food) }
                    }
                }.buttonStyle(.borderless)
            }
            HStack {
                Button("Add food", systemImage: "plus") { editing = Food() }
                Button("Add label-only supplement", systemImage: "pills") { editing = Food(kind: .supplement) }
                Spacer()
                Button("Done") { dismiss() }
            }
        }
        .padding(20)
        .frame(width: 580, height: 470)
        .sheet(item: $editing) { CustomFoodEditor(food: $0) }
        .sheet(item: $logging) { FoodEntryEditor(entry: $0) }
    }
}

private struct CustomFoodEditor: View {
    @Environment(LocalStore.self) private var store
    @State var food: Food

    var body: some View {
        EditSheet(title: food.kind.rawValue, valid: !food.title.trimmed.isEmpty
                  && !food.serving.trimmed.isEmpty && food.isValidRecord) {
            store.put(food)
        } content: {
            TextField("Name", text: $food.title)
            TextField("Serving description", text: $food.serving)
            OptionalAmountField(title: "Serving weight (g)", value: $food.portionGrams, defaultValue: 100)
            Toggle("Favorite", isOn: $food.favorite)
            Toggle("Vegetarian", isOn: $food.vegetarian)
            Section("Nutrition label per serving") {
                Text("Leave unknown values blank. Enter 0 for a known zero.")
                NutrientFields(facts: $food.label)
            }
            NotesField(title: "Notes", text: $food.notes)
        }
    }
}

struct RecipeEditor: View {
    @Environment(LocalStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var food: Food
    @State private var recipe: RecipeDetail
    @State private var session = DiaryFormattingSession()
    @State private var scaleTo = 1.0
    @State private var sampleGrams = 100.0
    @State private var ingredientDraft: RecipeIngredient?
    var date: Date
    var log: (FoodEntry) -> Void

    init(food: Food, date: Date, log: @escaping (FoodEntry) -> Void) {
        _food = State(initialValue: food)
        _recipe = State(initialValue: food.recipe ?? RecipeDetail())
        _scaleTo = State(initialValue: food.recipeYield)
        self.date = date
        self.log = log
    }

    static let ingredientHeading = BookHeading(id: "ingredients", title: "Ingredients", color: BookColor(0xD4EDC3))
    static let instructionHeading = BookHeading(id: "instruction", title: "Preparation instructions", color: BookColor(0xCBE5FA))

    private var current: Food {
        var value = food
        value.recipe = recipe
        return value
    }

    private var valid: Bool { !food.title.trimmed.isEmpty && !food.serving.trimmed.isEmpty && current.isValidRecord }
    private var catalog: [Food] { store.all(Food.self).filter { $0.kind == .food }.sorted { $0.title < $1.title } }

    var body: some View {
        let appearance = store.nutritionAppearance
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(food.title.isEmpty ? "New recipe" : food.title).font(appearance.textFont(.title)).lineLimit(1)
                Spacer()
                DiaryFormattingToolbar(session: session)
            }.padding(18)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    details
                    RecipePhotoStrip(photos: $recipe.photos, primary: $recipe.primaryPhotoID)
                    ingredients(appearance)
                    calculations(appearance)
                    instructions(appearance)
                    versionHistory
                }
                .font(appearance.textFont())
                .foregroundStyle(appearance.ink.color)
                .padding(20)
            }
            .background(appearance.paper.color)
            Divider()
            HStack {
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Log to Food Diary", systemImage: "plus") {
                    saveAndLog()
                }.disabled(!valid)
                Button("Save recipe") {
                    if store.saveRecipe(current) { dismiss() }
                }.buttonStyle(.borderedProminent).disabled(!valid).keyboardShortcut(.defaultAction)
            }.padding(16)
        }
        .frame(minWidth: 560, idealWidth: 740, minHeight: 460, idealHeight: 650)
        .environment(session)
        .sheet(item: $ingredientDraft) { ingredient in
            IngredientEditor(ingredient: ingredient, foods: catalog) { updated in
                if let index = food.ingredients.firstIndex(where: { $0.id == updated.id }) {
                    food.ingredients[index] = updated
                } else {
                    food.ingredients.append(updated)
                }
            }
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 9) {
            TextField("Recipe name", text: $food.title)
            TextField("Category", text: Binding(get: { food.category ?? "" }, set: { food.category = $0.trimmed }))
            TextField("Description", text: $recipe.description, axis: .vertical).lineLimit(2...5)
            TextField("Servings prepared", value: $food.recipeYield, format: .number)
            TextField("Serving description", text: $food.serving)
            OptionalAmountField(title: "Total cooked weight (g)", value: $recipe.cookedGrams, defaultValue: 500)
            TextField("Preparation time (min)", value: $recipe.prepMinutes, format: .number)
            TextField("Cooking time (min)", value: $recipe.cookingMinutes, format: .number)
            HStack {
                Toggle("Favorite", isOn: $food.favorite)
                Toggle("Vegetarian", isOn: $food.vegetarian)
            }
        }.textFieldStyle(.roundedBorder)
    }

    private func ingredients(_ appearance: BookAppearance) -> some View {
        WellnessSection(heading: Self.ingredientHeading,
                        appearance: appearance) {
            Grid(alignment: .leading, horizontalSpacing: 9, verticalSpacing: 8) {
                GridRow {
                    Text("Ingredient").bold()
                    Text("Quantity").bold()
                    Text("Condition").bold()
                    Text("Calories").bold()
                    Text("Actions").bold()
                }
                ForEach(Array(food.ingredients.enumerated()), id: \.element.id) { index, item in
                    GridRow {
                        Text(ingredientName(item))
                        Text(item.detail.map { "\(number($0.quantity, digits: 3)) \($0.customUnit.isEmpty ? $0.unit.rawValue : $0.customUnit)" }
                             ?? "\(number(item.servings, digits: 3)) servings")
                        Text(item.detail?.condition.rawValue ?? "—")
                        Text(item.facts(using: catalog).value(.energy))
                        HStack(spacing: 6) {
                            Button("Edit ingredient", systemImage: "pencil") { ingredientDraft = item }.labelStyle(.iconOnly)
                            Button("Move up", systemImage: "chevron.up") { food.ingredients.swapAt(index, index - 1) }
                                .labelStyle(.iconOnly).disabled(index == 0)
                            Button("Move down", systemImage: "chevron.down") { food.ingredients.swapAt(index, index + 1) }
                                .labelStyle(.iconOnly).disabled(index + 1 == food.ingredients.count)
                            DeleteButton(title: "ingredient") { food.ingredients.removeAll { $0.id == item.id } }
                        }.buttonStyle(.borderless)
                    }
                }
            }
            Button("Add ingredient", systemImage: "plus") {
                ingredientDraft = RecipeIngredient(foodID: UUID(), detail: IngredientDetail())
            }
            HStack {
                TextField("Scale to servings", value: $scaleTo, format: .number).textFieldStyle(.roundedBorder)
                Button("Scale ingredient quantities") { scaleIngredients() }
                    .disabled(!scaleTo.isPositiveAmount || !food.recipeYield.isPositiveAmount)
            }
        }
    }

    private func ingredientName(_ item: RecipeIngredient) -> String {
        if let name = item.detail?.name, !name.isEmpty { return name }
        return catalog.first { $0.id == item.foodID }?.title ?? "Unnamed ingredient"
    }

    private func scaleIngredients() {
        let factor = scaleTo / food.recipeYield
        for index in food.ingredients.indices {
            if food.ingredients[index].detail == nil {
                food.ingredients[index].servings *= factor
            } else { food.ingredients[index].detail?.quantity *= factor }
        }
        if let weight = recipe.cookedGrams { recipe.cookedGrams = weight * factor }
        food.recipeYield = scaleTo
    }

    private func calculations(_ appearance: BookAppearance) -> some View {
        let batch = current.batchFacts(using: catalog)
        let serving = current.facts(using: catalog)
        let weight = recipe.cookedGrams.flatMap { $0.isPositiveAmount ? $0 : nil }
        let per100 = weight.map { batch.scaled(100 / $0) }
        let sample = sampleGrams.isPositiveAmount ? weight.map { batch.scaled(sampleGrams / $0) } : nil
        return DisclosureGroup("Recipe nutrition") {
            if let weight = current.servingGrams {
                Text("Average serving \(number(weight, digits: 2)) g")
            } else {
                Text("Enter the cooked weight to calculate nutrition by weight.")
            }
            TextField("Sample consumed portion (g)", value: $sampleGrams, format: .number)
            if food.ingredients.isEmpty || Nutrient.allCases.contains(where: { batch.coverage($0) != nil }) {
                Text("Some totals are incomplete. Check ingredient labels and unit conversions.")
                    .foregroundStyle(.secondary)
            }
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 5) {
                GridRow {
                    Text("Nutrient"); Text("Batch"); Text("Per serving"); Text("Per 100 g"); Text("Sample")
                }.font(appearance.textFont()).bold()
                ForEach(Nutrient.allCases) { nutrient in
                    GridRow {
                        Text(nutrient.rawValue)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(batch.value(nutrient))
                            if let coverage = batch.coverage(nutrient) { Text(coverage).foregroundStyle(.secondary) }
                        }
                        Text(serving.value(nutrient))
                        Text(per100?.value(nutrient) ?? "—")
                        Text(sample?.value(nutrient) ?? "—")
                    }
                }
            }
        }
    }

    private func instructions(_ appearance: BookAppearance) -> some View {
        WellnessSection(heading: Self.instructionHeading,
                        appearance: appearance) {
            ForEach($recipe.steps) { $step in
                let number = (recipe.steps.firstIndex(where: { $0.id == step.id }) ?? 0) + 1
                HStack {
                    Text("Step \(number)").bold()
                    Spacer()
                    DeleteButton(title: "step \(number)") { recipe.steps.removeAll { $0.id == step.id } }
                }
                DiaryTextEditor(title: "Step \(number)", text: $step.text.text, formatting: $step.text.formatting, appearance: appearance)
                RecipePhotoStrip(photos: $step.photos, primary: nil)
                Divider()
            }
            Button("Add step", systemImage: "plus") { recipe.steps.append(RecipeStep()) }
            Text("Cooking notes, modifications and tips").font(appearance.textFont(.section))
            DiaryTextEditor(title: "Cooking notes", text: $recipe.cookingNotes.text,
                            formatting: $recipe.cookingNotes.formatting, appearance: appearance)
            if !food.notes.isEmpty { NotesField(title: "Original notes", text: $food.notes) }
        }
    }

    @ViewBuilder private var versionHistory: some View {
        let versions = store.recipeVersions(food.id)
        if !versions.isEmpty {
            DisclosureGroup("Recipe versions") {
                ForEach(versions) { version in
                    HStack {
                        Text(version.recordedAt.formatted(date: .abbreviated, time: .shortened))
                        Text("\(number(version.snapshot.recipeYield, digits: 2)) servings")
                        Text(version.batch.value(.energy))
                        Spacer()
                        Button("Log version") {
                            let entry = version.entry(on: date.atHour(Meal.breakfast.hour))
                            dismiss()
                            log(entry)
                        }
                    }
                }
            }
        }
    }

    private func saveAndLog() {
        guard store.saveRecipe(current), let saved = store.get(Food.self, food.id) else { return }
        let entry = store.entry(for: saved, date: date.atHour(Meal.breakfast.hour))
        dismiss()
        log(entry)
    }
}

private struct IngredientEditor: View {
    @State var ingredient: RecipeIngredient
    var foods: [Food]
    var save: (RecipeIngredient) -> Void

    var body: some View {
        let detail = details
        EditSheet(title: "Recipe ingredient",
                  valid: detail.wrappedValue.isValid && (!detail.wrappedValue.name.trimmed.isEmpty || saved != nil)) {
            ingredient.detail = detail.wrappedValue
            save(ingredient)
            return true
        } content: {
            Picker("Saved food", selection: $ingredient.foodID) {
                Text("Manual ingredient").tag(foods.contains(where: { $0.id == ingredient.foodID }) ? manualID : ingredient.foodID)
                ForEach(foods) { Text($0.title).tag($0.id) }
            }
            TextField("Ingredient name", text: detail.name, prompt: Text(saved?.title ?? "e.g. olive oil"))
            TextField("Quantity", value: detail.quantity, format: .number)
            Picker("Unit", selection: detail.unit) {
                ForEach(IngredientUnit.allCases) { Text($0.rawValue).tag($0) }
            }
            if detail.wrappedValue.unit == .serving { TextField("Custom unit", text: detail.customUnit) }
            if detail.wrappedValue.unit.grams == nil {
                OptionalAmountField(title: "Grams per unit of this ingredient", value: detail.gramsPerUnit, defaultValue: 1)
            }
            Picker("Condition", selection: detail.condition) {
                ForEach(IngredientCondition.allCases) { Text($0.rawValue).tag($0) }
            }
            Toggle("Enter a nutrition label", isOn: Binding(
                get: { detail.wrappedValue.nutrition != nil },
                set: { detail.wrappedValue.nutrition = $0 ? saved?.label ?? NutritionFacts() : nil }
            ))
            if detail.wrappedValue.nutrition != nil {
                Picker("Label basis", selection: detail.perHundredGrams) {
                    Text("Per 100 g").tag(true)
                    Text("Per defined serving").tag(false)
                }
                if !detail.wrappedValue.perHundredGrams {
                    OptionalAmountField(title: "Weight of label serving (g)", value: detail.gramsPerLabelServing,
                                        defaultValue: saved?.portionGrams ?? 100)
                }
                DisclosureGroup("Nutrition label") {
                    Text("Leave unknown nutrients blank.")
                    NutrientFields(facts: Binding(
                        get: { detail.wrappedValue.nutrition ?? NutritionFacts() },
                        set: { detail.wrappedValue.nutrition = $0 }
                    ))
                }
            } else if let saved {
                LabeledContent("Using label for", value: saved.serving)
            }
        }
    }

    @State private var manualID = UUID()
    private var saved: Food? { foods.first { $0.id == ingredient.foodID } }
    private var details: Binding<IngredientDetail> {
        Binding(get: { ingredient.detail ?? IngredientDetail(quantity: ingredient.servings) },
                set: { ingredient.detail = $0 })
    }
}
