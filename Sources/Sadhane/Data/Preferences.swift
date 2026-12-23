import Foundation

enum Appearance: String, Codable, CaseIterable, Identifiable {
    case system = "System", light = "Light", dark = "Dark"
    var id: Self { self }
}

enum DashboardCard: String, Codable, CaseIterable, Identifiable {
    case schedule = "Schedule", priorities = "Priorities", water = "Hydration", nutrition = "Nutrition"
    case habits = "Habits", research = "Research", deadlines = "Deadlines", reminders = "Reminders"
    var id: Self { self }

    var icon: String {
        switch self {
        case .schedule: "calendar"
        case .priorities: "checklist"
        case .water: "drop"
        case .nutrition: "fork.knife"
        case .habits: "repeat"
        case .research: "graduationcap"
        case .deadlines: "flag"
        case .reminders: "bell"
        }
    }
}

struct Preferences: PlannerRecord {
    static let kind = "preferences"
    static let key = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1))
    var id = Self.key
    var appearance: Appearance = .system
    var cards = DashboardCard.allCases
    var water: WaterSettings?
    var waterGoalHistory: [WaterGoalPeriod]?
    var nutritionAppearance: BookAppearance?
    var mealCategories: [MealCategory]?
    var hydrationReminder: HydrationReminder?
    var supplementReminders: SupplementReminders?
    var handbookSnoozes: [HandbookSnooze]?
    var reminderSnoozes: [WellnessSnooze]?
    var nutritionTargets: NutritionFacts?
    var reminders: ReminderSettings?
    var welcomeAppearance: BookAppearance?
    var habitAppearance: BookAppearance?
    var handbookAppearance: BookAppearance?
    var paperTable: PaperTableSettings?
    var handbookChapters: [HandbookChapterSetting]?
    var bookAppearance: BookAppearance?
    var journalSections: [JournalSectionSetting]?

    var isValidRecord: Bool {
        id == Self.key && Set(cards).count == cards.count
            && (water?.isValid ?? true) && (reminders?.isValid ?? true)
            && (hydrationReminder?.isValid ?? true) && (supplementReminders?.isValid ?? true)
    }
}

extension LocalStore {
    var preferences: Preferences { self.get(Preferences.self, Preferences.key) ?? Preferences() }

    func updatePreferences(_ change: (inout Preferences) -> Void) {
        var value = preferences
        change(&value)
        put(value)
    }
}
