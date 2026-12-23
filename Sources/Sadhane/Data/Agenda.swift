import SwiftUI

enum AgendaSource {
    case meal(FoodEntry), task(WorkTask), research(ResearchItem), project(ResearchProject), goal(PersonalGoal)
    case habit(Habit), session(StudySession), supplement(SupplementOccurrence)
}

struct AgendaEntry: Identifiable {
    var id: UUID
    var date: Date
    var name: String
    var category: ActivityCategory
    var done: Bool
    var source: AgendaSource
    var displayLabel: String?

    var canToggle: Bool {
        if case .habit(let habit) = source { return habit.tracking(on: date).link == nil && date.day <= Date.now.day }
        return true
    }


    var occurrenceKey: String {
        switch source {
        case .habit, .supplement: "\(id.uuidString):\(date.day.timeIntervalSinceReferenceDate)"
        case .research: "\(id.uuidString):\(date.timeIntervalSinceReferenceDate)"
        default: id.uuidString
        }
    }

    var label: String {
        switch source {
        case .meal(let entry): displayLabel ?? entry.meal.rawValue
        case .task: "Task due"
        case .research(let item): displayLabel ?? item.kind.rawValue
        case .project: "Project deadline"
        case .goal: "Goal target"
        case .habit(let habit): displayLabel ?? "\(habit.routine.rawValue) habit"
        case .session: "Study session"
        case .supplement(let row): "\(row.schedule.routine.rawValue) supplement · \(row.status.rawValue)"
        }
    }
}

extension LocalStore {
    func linkedAgenda(in interval: DateInterval) -> [AgendaEntry] {
        var rows = foodEntries(in: interval).filter { $0.dose == nil }.map {
            AgendaEntry(id: $0.id, date: $0.date, name: $0.title, category: .meal, done: $0.actual != nil,
                        source: .meal($0), displayLabel: mealTitle($0))
        }
        let supplements = all(FoodEntry.self).filter { $0.dose != nil }
        if !all(SupplementPlan.self).isEmpty {
            for day in interval.days {
                for row in supplementOccurrences(on: day, doses: supplements) {
                    let date = row.logged?.diaryDate ?? day.atClock(row.schedule.reminderClock
                        ?? supplementReminders.rule(row.schedule.routine).clock)
                    if interval.includes(date) {
                        rows.append(AgendaEntry(id: row.logged?.id ?? row.planID, date: date, name: row.schedule.title,
                                                category: .health, done: row.status == .taken, source: .supplement(row)))
                    }
                }
            }
        }
        for task in all(WorkTask.self) {
            if let date = task.due, interval.includes(date),
               taskBlock(task)?.start.sameDay(as: date) != true {
                rows.append(AgendaEntry(id: task.id, date: date, name: task.title, category: task.activityCategory, done: task.completed, source: .task(task)))
            }
        }
        for item in all(ResearchItem.self) where item.academic?.archived != true {
            if let date = item.due, interval.includes(date), !duplicateDeadline(item) {
                rows.append(AgendaEntry(id: item.id, date: date, name: item.title, category: .deadline,
                                        done: item.status == .done, source: .research(item)))
            }
            if let date = item.academic?.meeting?.date ?? item.academic?.activityDate,
               date != item.due, interval.includes(date) {
                rows.append(AgendaEntry(id: item.id, date: date, name: item.title, category: .study,
                                        done: item.status == .done, source: .research(item),
                                        displayLabel: item.kind.rawValue))
            }
        }
        for project in all(ResearchProject.self) where project.notebookStage != .archived {
            if let date = project.due?.atHour(9), interval.includes(date) {
                rows.append(AgendaEntry(id: project.id, date: date, name: project.title, category: .deadline,
                                        done: project.status == .done, source: .project(project)))
            }
        }
        for goal in all(PersonalGoal.self) {
            if let date = goal.due?.atHour(9), interval.includes(date) {
                let completed = goal.period(at: date).map { $0.completedAt != nil } ?? (goal.completedAt != nil)
                rows.append(AgendaEntry(id: goal.id, date: date, name: goal.title, category: .deadline,
                                        done: completed, source: .goal(goal)))
            }
        }
        let history = habitHistory
        for habit in all(Habit.self) {
            for day in interval.days where habit.scheduled(on: day) {
                let routine = get(HabitRoutine.self, habit.routineID)?.title ?? habit.routine.rawValue
                let clock = habit.alertRules.filter(\.enabled).map(\.clock).min() ?? habit.routine.hour * 60
                let date = day.atClock(clock)
                if interval.includes(date) {
                    rows.append(AgendaEntry(id: habit.id, date: date, name: habit.title, category: .health,
                                            done: history.status(habit, on: date) == .complete, source: .habit(habit),
                                            displayLabel: "\(routine) habit"))
                }
            }
        }
        for session in all(StudySession.self) where interval.includes(session.startedAt) {
            rows.append(AgendaEntry(id: session.id, date: session.startedAt, name: session.title, category: .study,
                                    done: true, source: .session(session)))
        }
        return rows.sorted { ($0.date, $0.name, $0.id.uuidString) < ($1.date, $1.name, $1.id.uuidString) }
    }

    func moveAgendaEntry(_ entry: AgendaEntry, to date: Date) -> Bool {
        switch entry.source {
        case .meal(var value):
            guard value.actual == nil else {
                errorMessage = "Edit the diary entry to change the time of a logged meal."
                return false
            }
            value.date = date
            return put(value)
        case .task(var value): value.due = date; return saveTask(value)
        case .research(var value):
            if value.academic?.meeting?.date == entry.date { value.academic?.meeting?.date = date }
            else if value.academic?.activityDate == entry.date { value.academic?.activityDate = date }
            else { value.due = date }
            return put(value)
        case .project(var value): value.due = date; return put(value)
        case .goal(var value): value.due = date; return saveGoal(value)
        case .habit, .session, .supplement: return false
        }
    }

    func toggleAgendaCompletion(_ entry: AgendaEntry) {
        switch entry.source {
        case .meal(let value):
            guard var meal = get(FoodEntry.self, value.id), meal.actual == nil else { return }
            meal.actual = meal.planned ?? 1
            put(meal)
        case .supplement(let row):
            guard row.day <= Date.now.day else { return }
            _ = recordSupplements([row], status: row.status == .taken ? .pending : .taken)
        case .task(let task):
            toggleTask(task)
        case .research(let value):
            guard var item = get(ResearchItem.self, value.id) else { return }
            item.status = item.status == .done ? .planned : .done
            if item.academic?.deadline != nil { item.academic?.deadline?.status = item.status == .done ? .complete : .preparing }
            if item.academic?.paper != nil {
                item.academic?.paper?.status = item.status == .done ? .completed : .toRead
                if item.status == .done { item.academic?.paper?.progress = 100 }
            }
            _ = saveAcademicItem(item)
        case .project(let value):
            guard var project = get(ResearchProject.self, value.id) else { return }
            project.status = project.status == .done ? .planned : .done
            if project.notebook != nil { project.notebook?.stage = project.status == .done ? .completed : .planning }
            _ = saveResearchNotebook(project)
        case .goal(let value):
            guard var goal = get(PersonalGoal.self, value.id) else { return }
            if var period = goal.period(at: entry.date) {
                period.completedAt = period.completedAt == nil ? .now : nil
                goal.updatePeriod(period)
            } else {
                goal.completedAt = goal.completedAt == nil ? .now : nil
            }
            saveGoal(goal, at: entry.date)
        case .habit(let habit):
            guard entry.date.day <= Date.now.day else { return }
            toggleHabit(habit, on: entry.date)
        case .session:
            break
        }
    }
}

struct AgendaEditor: View {
    @Environment(LocalStore.self) private var store
    var row: AgendaEntry

    var body: some View {
        switch row.source {
        case .meal(let value): FoodEntryEditor(entry: value)
        case .task(let value): TaskEditor(task: value)
        case .research(let value): AcademicRecordEditor(item: value)
        case .project(let value): ResearchNotebookEditor(project: value)
        case .goal(let value): GoalEditor(goal: value)
        case .habit(let habit):
            if let link = habit.tracking(on: row.date).link {
                VStack(alignment: .leading, spacing: 8) {
                    Text(habit.title).font(.title2.bold())
                    LabeledContent("Source", value: link.rawValue)
                    LabeledContent("Status", value: store.habitHistory.status(habit, on: row.date).rawValue)
                }.padding(20).frame(minWidth: 290)
            } else {
                HabitLogEditor(habit: habit, log: store.habitHistory.log(habit, on: row.date)
                               ?? HabitLog(habitID: habit.id, day: row.date.day))
            }
        case .session(let session): StudyEditor(session: session)
        case .supplement(let row): DoseEditor(row: row)
        }
    }
}
