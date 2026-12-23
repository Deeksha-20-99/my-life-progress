import Charts
import SwiftUI

enum ReportMetric: String, CaseIterable, Identifiable {
    case activities = "Time blocks", habits = "Habits", water = "Hydration", nutrition = "Nutrition"
    case study = "Study & research", tasks = "Tasks", goals = "Goals"
    var id: Self { self }
}

struct ReportPoint: Identifiable {
    var start: Date
    var actual: Double?
    var plan: Double?
    var nutritionCoverage: String?
    var id: Date { start }
}

struct ReportData {
    var calendar: [CalendarBlock]
    var habits: [Habit]
    var habitHistory: HabitHistory
    var water: [WaterEntry]
    var food: [FoodEntry]
    var study: [StudySession]
    var tasks: [WorkTask]
    var goals: [PersonalGoal]
    var journal: [JournalEntry]
    var waterGoal: Double
    var nutritionTarget: NutritionFacts

    init(
        calendar: [CalendarBlock] = [], habits: [Habit] = [], habitHistory: HabitHistory = HabitHistory([]),
        water: [WaterEntry] = [], food: [FoodEntry] = [], study: [StudySession] = [], tasks: [WorkTask] = [],
        goals: [PersonalGoal] = [], journal: [JournalEntry] = [], waterGoal: Double = 2000,
        nutritionTarget: NutritionFacts = NutritionFacts()
    ) {
        self.calendar = calendar
        self.habits = habits
        self.habitHistory = habitHistory
        self.water = water
        self.food = food
        self.study = study
        self.tasks = tasks
        self.goals = goals
        self.journal = journal
        self.waterGoal = waterGoal
        self.nutritionTarget = nutritionTarget
    }

    @MainActor init(store: LocalStore) {
        self.init(
            calendar: store.all(CalendarBlock.self), habits: store.all(Habit.self), habitHistory: store.habitHistory,
            water: store.all(WaterEntry.self), food: store.all(FoodEntry.self), study: store.all(StudySession.self),
            tasks: store.all(WorkTask.self), goals: store.all(PersonalGoal.self), journal: store.all(JournalEntry.self),
            waterGoal: store.waterSettings.goal, nutritionTarget: store.nutritionTargets
        )
    }

    func summary(_ metric: ReportMetric, nutrient: Nutrient, in interval: DateInterval, now: Date = .now) -> ReportPoint {
        let entries: (Double?, Double?)
        var nutritionCoverage: String?
        switch metric {
        case .activities:
            let planned = calendarOccurrences(calendar, in: interval)
            let complete = planned.filter(\.block.completed)
            let elapsed = planned.contains { $0.start < now }
            let blocks = Set(calendar.filter { !$0.cancelled }.map(\.id))
            let untimed = tasks.filter { task in
                guard let date = task.plannerDay, interval.includes(date) else { return false }
                return task.calendarID.map { !blocks.contains($0) } ?? true
            }
            let expected = planned.count + untimed.count
            let recorded = complete.count + untimed.filter(\.completed).count
            entries = (recorded == 0 && !elapsed && !untimed.contains { ($0.plannerDay ?? now).day < now.day } ? nil : Double(recorded),
                       expected == 0 ? nil : Double(expected))
        case .habits:
            let totals = habitHistory.totals(habits, days: interval.days, today: now)
            entries = totals.expected == 0 ? (nil, nil) : (Double(totals.completed) / Double(totals.expected) * 100, 100)
        case .water:
            let logged = water.filter { interval.includes($0.date) }
            let fraction = interval.duration / max(1, CalendarScale.day.interval(around: interval.start).duration)
            let days = interval.duration < 25 * 3600 && interval.days.count == 1 && interval.start != interval.start.day
                ? fraction : Double(interval.days.count)
            entries = (logged.isEmpty ? nil : logged.reduce(0) { $0 + $1.milliliters }, waterGoal * days)
        case .nutrition:
            let matching = food.filter { interval.includes($0.diaryDate) }
            let actual = NutritionFacts.sum(matching.compactMap(\.consumedFacts))
            nutritionCoverage = actual.coverage(nutrient)
            let planned = NutritionFacts.sum(matching.compactMap(\.plannedFacts)).amounts[nutrient]
            entries = (actual.amounts[nutrient], planned ?? nutritionTarget.amounts[nutrient].map { $0 * Double(interval.days.count) })
        case .study:
            let logged = study.filter { interval.includes($0.startedAt) }
            let planned = calendarOccurrences(calendar, in: interval).filter { $0.block.category == .study }
            entries = (logged.isEmpty ? nil : logged.reduce(0) { $0 + $1.minutes } / 60,
                       planned.isEmpty ? nil : planned.reduce(0) { $0 + Double($1.block.minutes) } / 60)
        case .tasks:
            entries = counts(interval, now: now, due: tasks.compactMap(\.due), completed: tasks.compactMap(\.completedAt))
        case .goals:
            let singleGoals = goals.filter { $0.recurring != true }
            let occurrences = goals.flatMap { goal in recurringGoalOccurrences(goal, in: interval) }
            entries = counts(
                interval, now: now,
                due: singleGoals.compactMap(\.due) + occurrences.map { $0.endsAt.addingTimeInterval(-1) },
                completed: singleGoals.compactMap(\.completedAt) + occurrences.compactMap {
                    guard let completed = $0.completedAt else { return nil }
                    return min(max(completed, $0.startsAt), $0.endsAt.addingTimeInterval(-1))
                }
            )
        }
        return ReportPoint(start: interval.start, actual: entries.0, plan: entries.1, nutritionCoverage: nutritionCoverage)
    }

    func activityCounts(in interval: DateInterval) -> [Date: Int] {
        let linkedBlocks = Set(tasks.filter(\.completed).compactMap(\.calendarID))
        let dates = calendarOccurrences(calendar, in: interval)
            .filter { $0.block.completed && !linkedBlocks.contains($0.block.seriesID ?? $0.block.id) }.map(\.start)
            + water.map(\.date) + food.filter { $0.actual != nil }.map(\.diaryDate)
            + study.map(\.startedAt) + tasks.compactMap(\.completedAt) + goals.compactMap(\.completedAt)
            + journal.filter(\.hasContent).map(\.date)
            + habitHistory.logs.values.filter { $0.amount > 0 || $0.override == .complete || $0.override == .partial }.map(\.day)
        return Dictionary(grouping: dates.filter(interval.includes)) { $0.day }.mapValues(\.count)
    }

    private func recurringGoalOccurrences(_ goal: PersonalGoal, in interval: DateInterval) -> [GoalPeriodProgress] {
        var known = Dictionary((goal.periods ?? []).map { ($0.startsAt, $0) }, uniquingKeysWith: { first, _ in first })
        if goal.recurring == true, let cadence = goal.cadence {
            var cursor = max(interval.start, goal.createdAt)
            while cursor < interval.end {
                let range = cadence.interval(at: cursor)
                if let period = goal.period(at: cursor), known[period.startsAt] == nil { known[period.startsAt] = period }
                guard range.end > cursor else { break }
                cursor = range.end
            }
        }
        return known.values.filter { interval.includes($0.endsAt.addingTimeInterval(-1)) }
    }

    private func counts(_ interval: DateInterval, now: Date, due: [Date], completed: [Date]) -> (Double?, Double?) {
        let planned = due.filter(interval.includes)
        let actual = completed.filter(interval.includes)
        let elapsed = planned.contains { $0 < now }
        return (actual.isEmpty && !elapsed ? nil : Double(actual.count), planned.isEmpty ? nil : Double(planned.count))
    }
}

struct AnalyticsView: View {
    @Environment(LocalStore.self) private var store
    @State private var metric: ReportMetric = .activities
    @State private var nutrient: Nutrient = .energy
    @State private var anchor = Date.now
    @State private var scale: CalendarScale = .week
    @State private var custom = false
    @State private var first = Date.now.adding(.day, -29).day
    @State private var last = Date.now.day
    @State private var selection: Date?
    @State private var heatSelection: Date?

    private var range: DateInterval {
        guard custom else { return scale.interval(around: anchor) }
        return DateInterval(start: first.day, end: max(first.day, last.day).adding(.day, 1))
    }

    private var bucket: Calendar.Component {
        if !custom { return scale == .day ? .hour : (scale == .year ? .month : .day) }
        return range.duration > 110 * 86_400 ? .month : .day
    }

    var body: some View {
        let data = ReportData(store: store)
        let report = range
        let previous = previousRange(report)
        let current = data.summary(metric, nutrient: nutrient, in: report)
        let prior = data.summary(metric, nutrient: nutrient, in: previous)
        let chartData = intervals(report).map { data.summary(metric, nutrient: nutrient, in: $0) }
        ModulePage(title: "Analytics", subtitle: "Compare recorded progress with plans and previous periods.") {
            controls
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 148), spacing: 12)], spacing: 12) {
                stat("Recorded", icon: "checkmark.circle", value: current.actual)
                stat("Planned / target", icon: "target", value: current.plan)
                stat("Previous period", icon: "arrow.uturn.backward", value: prior.actual)
                stat("Change", icon: "arrow.up.arrow.down", value: difference(current.actual, prior.actual))
            }
            Surface(title: metric.rawValue, icon: "chart.bar.xaxis") {
                if let coverage = current.nutritionCoverage {
                    Text("Recorded \(nutrient.rawValue.lowercased()) coverage · \(coverage)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if chartData.allSatisfy({ $0.actual == nil }) {
                    EmptyLine("No recorded values in this period.")
                }
                if chartData.contains(where: { $0.actual != nil || $0.plan != nil }) {
                    chart(chartData, range: report)
                }
                Text("Comparison period \(previous.start.formatted(date: .abbreviated, time: .omitted)) – \(previous.end.adding(.day, -1).formatted(date: .abbreviated, time: .omitted))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            heatmap(data)
        }
        .onChange(of: report) { _, _ in selection = nil }
        .onChange(of: metric) { _, _ in selection = nil }
    }

    private var controls: some View {
        Surface(title: "Report range", icon: "calendar") {
            ViewThatFits(in: .horizontal) {
                HStack { dateControls; Spacer(); metricControls }
                VStack(alignment: .leading, spacing: 10) { dateControls; metricControls }
            }
            if custom {
                HStack {
                    DatePicker("From", selection: $first, displayedComponents: .date)
                    DatePicker("Through", selection: $last, in: first.day..., displayedComponents: .date)
                }
                .onChange(of: first) { _, value in if last < value { last = value } }
            }
        }
    }

    private var dateControls: some View {
        HStack {
            Toggle("Custom dates", isOn: $custom)
            if !custom {
                DatePicker("Date", selection: $anchor, displayedComponents: .date).labelsHidden()
                Picker("Period", selection: $scale) {
                    ForEach(CalendarScale.allCases) { Text($0.rawValue).tag($0) }
                }.labelsHidden().pickerStyle(.segmented).frame(width: 200)
            }
        }
    }

    private var metricControls: some View {
        HStack {
            Picker("Metric", selection: $metric) {
                ForEach(ReportMetric.allCases) { Text($0.rawValue).tag($0) }
            }
            if metric == .nutrition {
                Picker("Nutrient", selection: $nutrient) {
                    ForEach(Nutrient.allCases) { Text($0.rawValue).tag($0) }
                }
            }
        }
    }

    private func stat(_ title: String, icon: String, value: Double?) -> some View {
        Surface(title: title, icon: icon) {
            Text(label(value)).font(.system(.title2, design: .rounded).weight(.semibold)).monospacedDigit()
        }
    }

    private func chart(_ points: [ReportPoint], range: DateInterval) -> some View {
        let selected = selection.flatMap { date in
            points.last { $0.start <= date }.flatMap { range.includes(date) ? $0 : nil }
        }
        return VStack(alignment: .leading, spacing: 6) {
            Chart {
                ForEach(points) { point in
                    if let plan = point.plan {
                        BarMark(x: .value("Date", point.start, unit: bucket), y: .value("Value", displayed(plan)))
                            .position(by: .value("Series", "Planned / target")).foregroundStyle(by: .value("Series", "Planned / target"))
                    }
                    if let actual = point.actual {
                        BarMark(x: .value("Date", point.start, unit: bucket), y: .value("Value", displayed(actual)))
                            .position(by: .value("Series", "Recorded")).foregroundStyle(by: .value("Series", "Recorded"))
                        if actual == 0 {
                            PointMark(x: .value("Date", point.start, unit: bucket), y: .value("Value", 0))
                                .foregroundStyle(Color.pine)
                        }
                    }
                }
                if let selected {
                    RuleMark(x: .value("Selected", selected.start, unit: bucket)).foregroundStyle(.secondary)
                }
            }
            .chartForegroundStyleScale(["Planned / target": Color.gray.opacity(0.45), "Recorded": Color.pine])
            .chartXScale(domain: range.start...range.end)
            .chartXSelection(value: $selection)
            .frame(height: 240)
            if let selected {
                Text("\(selected.start.formatted(date: .abbreviated, time: bucket == .hour ? .shortened : .omitted)) · Recorded \(label(selected.actual)) · Planned \(label(selected.plan))")
                    .font(.caption).foregroundStyle(.secondary)
                if let coverage = selected.nutritionCoverage {
                    Text("Nutrition coverage · \(coverage)").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func heatmap(_ data: ReportData) -> some View {
        let end = min(range.end.adding(.day, -1).day, Date.now.day).adding(.day, 1)
        let start = max(end.adding(.day, -371), range.start.day)
        let interval = DateInterval(start: min(start, end), end: end)
        let days = interval.days
        let counts = data.activityCounts(in: interval)
        let displayStart = CalendarScale.week.interval(around: interval.start).start
        let columns = stride(from: 0, to: max(0, Calendar.current.dateComponents([.day], from: displayStart, to: end).day ?? 0), by: 7)
        return Surface(title: "Activity heatmap", icon: "square.grid.3x3") {
            if days.isEmpty { EmptyLine("No elapsed days in this period.") }
            else {
                ScrollView(.horizontal) {
                    HStack(spacing: 4) {
                        ForEach(Array(columns), id: \.self) { offset in
                            VStack(spacing: 4) {
                                ForEach(0..<7) { row in
                                    let date = displayStart.adding(.day, offset + row)
                                    let count = counts[date]
                                    if interval.includes(date) {
                                        Button {
                                            heatSelection = date
                                        } label: {
                                            RoundedRectangle(cornerRadius: 3)
                                                .fill(count.map { Color.pine.opacity(min(0.95, 0.23 + Double($0) * 0.12)) } ?? Color.rule)
                                                .overlay { if heatSelection == date { RoundedRectangle(cornerRadius: 3).strokeBorder(Color.primary, lineWidth: 1) } }
                                                .frame(width: 16, height: 16)
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel(activityLabel(date, count: count))
                                        .help(activityLabel(date, count: count))
                                    } else {
                                        Color.clear.frame(width: 16, height: 16).accessibilityHidden(true)
                                    }
                                }
                            }
                        }
                    }
                }
                if let heatSelection, interval.includes(heatSelection) {
                    Text(activityLabel(heatSelection, count: counts[heatSelection])).font(.caption)
                } else {
                    Text("Select a day to see its recorded activity.").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func activityLabel(_ date: Date, count: Int?) -> String {
        "\(date.formatted(date: .abbreviated, time: .omitted)) · \(count.map { "\($0) recorded activities" } ?? "No recorded activity")"
    }

    private func intervals(_ full: DateInterval) -> [DateInterval] {
        guard bucket != .day else {
            return full.days.map { CalendarScale.day.interval(around: $0) }
        }
        var bins: [DateInterval] = []
        var date = full.start
        while date < full.end {
            let step = Calendar.current.dateInterval(of: bucket, for: date)?.end ?? date.adding(bucket, 1)
            if step <= date { break }
            bins.append(DateInterval(start: date, end: min(step, full.end)))
            date = step
        }
        return bins
    }

    private func previousRange(_ interval: DateInterval) -> DateInterval {
        if !custom { return scale.interval(around: interval.start.adding(.day, -1)) }
        return DateInterval(start: interval.start.adding(.day, -interval.days.count), end: interval.start)
    }

    private func difference(_ value: Double?, _ previous: Double?) -> Double? {
        guard let value, let previous else { return nil }
        return value - previous
    }

    private func displayed(_ value: Double) -> Double {
        metric == .water ? value / store.waterSettings.unit.factor : value
    }

    private func label(_ value: Double?) -> String {
        guard let value else { return "No data" }
        switch metric {
        case .water: return store.waterSettings.unit.label(value)
        case .habits: return "\(number(value))%"
        case .nutrition: return "\(number(value, digits: 2)) \(nutrient.unit)"
        case .study: return "\(number(value, digits: 2)) h"
        default: return number(value, digits: 0)
        }
    }
}
