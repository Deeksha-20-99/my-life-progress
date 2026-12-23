import Foundation

extension Double {
    var isPositiveAmount: Bool { isFinite && self > 0 }
}

struct MealCategory: Codable, Equatable, Identifiable {
    var id = UUID()
    var title: String
    var meal: Meal = .snacks
}

enum IngredientUnit: String, Codable, CaseIterable, Identifiable {
    case grams = "g", kilograms = "kg", milliliters = "mL", liters = "L"
    case cups = "cups", teaspoons = "tsp", tablespoons = "tbsp", pieces = "pieces", serving = "serving / custom"
    var id: Self { self }

    var grams: Double? {
        switch self {
        case .grams: 1
        case .kilograms: 1000
        default: nil
        }
    }
}

enum IngredientCondition: String, Codable, CaseIterable, Identifiable {
    case raw = "Raw", cooked = "Cooked", dry = "Dry", soaked = "Soaked"
    var id: Self { self }
}

struct IngredientDetail: Codable, Equatable {
    var name = ""
    var quantity: Double = 1
    var unit: IngredientUnit = .serving
    var customUnit = ""
    var condition: IngredientCondition = .raw
    var gramsPerUnit: Double?
    var nutrition: NutritionFacts?
    var perHundredGrams = false
    var gramsPerLabelServing: Double?

    var grams: Double? { (unit.grams ?? gramsPerUnit).map { $0 * quantity } }
    var labelGrams: Double? { perHundredGrams ? 100 : gramsPerLabelServing }
    var isValid: Bool {
        quantity.isPositiveAmount && (gramsPerUnit?.isPositiveAmount ?? true)
            && (gramsPerLabelServing?.isPositiveAmount ?? true)
    }
}

struct RecipePhoto: Codable, Equatable, Identifiable {
    var id = UUID()
    var image: Data
    var crop: PhotoCrop?
}

struct PhotoCrop: Codable, Equatable {
    var zoom = 1.0
    var horizontal = 0.5
    var vertical = 0.5
}

struct RecipeText: Codable, Equatable {
    var text = ""
    var formatting: Data?
}

struct RecipeStep: Codable, Equatable, Identifiable {
    var id = UUID()
    var text = RecipeText()
    var photos: [RecipePhoto] = []
}

struct RecipeDetail: Codable, Equatable {
    var description = ""
    var cookedGrams: Double?
    var prepMinutes: Int?
    var cookingMinutes: Int?
    var photos: [RecipePhoto] = []
    var primaryPhotoID: UUID?
    var steps: [RecipeStep] = []
    var cookingNotes = RecipeText()

    var primaryPhoto: RecipePhoto? {
        photos.first { $0.id == primaryPhotoID } ?? photos.first
    }
}

struct RecipeVersion: PlannerRecord {
    static let kind = "recipe-version"
    var id = UUID()
    var recipeID: UUID
    var recordedAt = Date.now
    var snapshot: Food
    var batch: NutritionFacts

    var isValidRecord: Bool { snapshot.id == recipeID && snapshot.kind == .recipe && snapshot.isValidRecord }

    func entry(on date: Date, meal: Meal = .breakfast) -> FoodEntry {
        FoodEntry(foodID: recipeID, title: snapshot.title, serving: snapshot.serving,
                  facts: snapshot.ingredients.isEmpty ? NutritionFacts() : batch.scaled(1 / snapshot.recipeYield), date: date, meal: meal, actual: 1,
                  sourceKind: .recipe, gramsPerServing: snapshot.servingGrams, recipeVersionID: id)
    }
}

extension LocalStore {
    func recipeVersions(_ id: UUID) -> [RecipeVersion] {
        all(RecipeVersion.self).filter { $0.recipeID == id }.sorted { $0.recordedAt > $1.recordedAt }
    }

    @discardableResult
    func saveRecipe(_ recipe: Food) -> Bool {
        var current = recipe
        let batch = current.batchFacts(using: all(Food.self))
        let comparison = get(Food.self, current.id)
        if comparison == current, let version = get(RecipeVersion.self, current.versionID), version.batch == batch {
            return true
        }
        var snapshot = current
        snapshot.versionID = nil
        let version = RecipeVersion(recipeID: current.id, snapshot: snapshot, batch: batch)
        current.versionID = version.id
        return putTogether([current, version])
    }

    func entry(for food: Food, date: Date, meal: Meal = .breakfast) -> FoodEntry {
        if food.kind == .recipe, saveRecipe(food),
           let version = get(RecipeVersion.self, get(Food.self, food.id)?.versionID) {
            return version.entry(on: date, meal: meal)
        }
        var entry = FoodEntry(date: date, meal: meal, actual: 1)
        entry.select(food, catalog: all(Food.self))
        return entry
    }
}
