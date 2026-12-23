import Foundation

struct WaterGoalPeriod: Codable, Equatable {
    var until: Date
    var goal: Double
}

struct HabitSources {
    var water: [String: Double] = [:]
    var waterGoal: Double = 2000
    var waterGoals: [WaterGoalPeriod] = []
    var doses: [String: [FoodEntry]] = [:]
    var supplements: [SupplementPlan] = []
    var study: [String: Double] = [:]
    var reading: [String: Double] = [:]
    var reflections: Set<String> = []

    init() {}

    @MainActor
    init(store: LocalStore) {
        waterGoal = store.waterSettings.goal
        waterGoals = store.preferences.waterGoalHistory ?? []
        water = Dictionary(grouping: store.all(WaterEntry.self), by: { $0.date.wellnessDayKey })
            .mapValues { $0.reduce(0) { $0 + $1.milliliters } }
        doses = Dictionary(grouping: store.all(FoodEntry.self).filter { $0.dose != nil },
                           by: { $0.dose?.dayKey ?? $0.date.wellnessDayKey })
        supplements = store.all(SupplementPlan.self)
        let sessions = store.all(StudySession.self)
        study = Self.minutes(sessions.filter(\.isStudy))
        reading = Self.minutes(sessions.filter { $0.paperID != nil })
        reflections = Set(store.all(JournalEntry.self).filter { $0.period == .daily && !$0.reflection.trimmed.isEmpty }
            .map { $0.date.wellnessDayKey })
    }

    private static func minutes(_ entries: [StudySession]) -> [String: Double] {
        Dictionary(grouping: entries, by: { $0.startedAt.wellnessDayKey })
            .mapValues { $0.reduce(0) { $0 + $1.minutes } }
    }

    func value(_ link: HabitLink, on date: Date) -> Double? {
        let key = date.wellnessDayKey
        switch link {
        case .water:
            let goal = waterGoals.first { date.day < $0.until.day }?.goal ?? waterGoal
            return water[key].map { $0 / max(1, goal) }
        case .morning, .afternoon:
            let routine: SupplementRoutine = link == .morning ? .morning : .afternoon
            let taken = doses[key, default: []].filter { $0.dose?.status == .taken && $0.dose?.routine == routine }
            let scheduled = supplements.filter { $0.schedule(on: date)?.routine == routine }.map(\.id)
            let takenIDs = Set(taken.compactMap { $0.dose?.planID })
            let expected = takenIDs.union(scheduled)
            return expected.isEmpty ? nil : Double(takenIDs.count) / Double(expected.count)
        case .study: return study[key]
        case .papers: return reading[key]
        case .reflection: return reflections.contains(key) ? 1 : nil
        }
    }
}
