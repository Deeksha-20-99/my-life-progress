import AppKit
import Foundation

enum TestFailure: Error {
    case expectation(String)
}

func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    guard condition() else { throw TestFailure.expectation(message) }
}

@main @MainActor
struct PlannerChecks {
    static func main() throws {
        let arguments = CommandLine.arguments
        if arguments.count == 3 && arguments[1] == "--reopen" {
            let store = try LocalStore(url: URL(fileURLWithPath: arguments[2]))
            try expect(store.preferences.appearance == .dark, "Appearance survives process restart.")
            try expect(store.preferences.bookAppearance?.marker(for: .tasks(.morning)).opacity == 0.4,
                       "A customized section marker survives process restart.")
            store.updatePreferences { $0.appearance = .light }
            try expect(store.preferences.appearance == .light, "A reopened store accepts updates.")
            try expect(store.put(CalendarBlock(title: "Created after restart")), "A reopened store accepts writes.")
            return
        }
        if arguments.contains("--memory-check") {
            let store = try LocalStore(inMemory: true)
            try expect(store.put(WaterEntry(milliliters: 350)), "An isolated in-memory store accepts writes.")
            return
        }

        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "Test.store")
        let store = try LocalStore(url: url)
        let now = Date.now.day.atHour(10)
        try check("calendar recurrence and occurrence-level moves") { try calendarRecurrence(at: now) }
        try check("dashboard customization persistence") { try dashboard(store) }
        try check("book fonts and backward-compatible marker preferences") { try bookTypography(store) }
        try check("hydration measurement and date boundaries") { try water(store, now: now) }
        try check("recipe yield, meal planning, portions and nutrition snapshots") { try nutrition(store, now: now) }
        try check("wellness undo, reminder conditions and replay") { try wellnessReminders(now: now) }
        try check("recipe coverage, conversion, versions and photo restore") { try recipeBook(now: now) }
        try check("supplements share planner and diary records without double counting") { try supplementDiary(now: now) }
        try check("habit schedules, streaks and status history") { try habits(now: now) }
        try check("focus timer pause, restart and one-time session recording") { try research(store, now: now) }
        try check("task recurrence, completion syncing and goal progress") { try tasks(store, now: now) }
        try check("planner consolidation preserves task identity and goal periods") { try plannerConsolidation(store, now: now) }
        try check("daily thoughts, historical habit targets and linked habit sources") { try welcomeAndHabits(now: now) }
        try check("academic links, reference interchange and embedded attachment restoration") { try handbook(now: now) }
        try check("handbook notifications share habit completion and deadline records") { try handbookReminders(now: now) }
        try check("journal entry and prompt persistence") { try journal(store, now: now) }
        try check("analytics preserves missing values and explicit zero") { try analytics(now: now) }
        try check("reminder recurrence, quiet hours and category preferences") { try reminders(now: now) }
        try check("backup recovery, import validation and local file permissions") { try persistence(store, directory: directory) }
        try check("Sadhane storage migration keeps the previous database and reopens the new one") {
            try storageRename(directory: directory)
        }
        try check("SwiftData restart and in-memory preview") {
            try runChild(["--reopen", url.path])
            try runChild(["--memory-check"])
        }
    }

    private static func check(_ name: String, _ body: () throws -> Void) throws {
        try body()
        print("Passed: \(name)")
    }

    private static func runChild(_ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        try expect(process.terminationStatus == 0, "The fresh process completed \(arguments[0]).")
    }

    private static func calendarRecurrence(at start: Date) throws {
        let block = CalendarBlock(title: "Reading", start: start, recurrence: .daily)
        let range = DateInterval(start: start.day, end: start.day.adding(.day, 3))
        let original = calendarOccurrences([block], in: range)
        try expect(original.count == 3, "A daily block appears once per day.")
        var moved = original[1].editable(day: start.adding(.day, 2))
        moved.completed = true
        let changed = calendarOccurrences([block, moved], in: range)
        try expect(changed.count == 3, "Moving one occurrence keeps the remaining series.")
        try expect(changed.filter { $0.block.completed }.count == 1, "Completion applies to one occurrence.")
        try expect(!changed.contains { $0.start.sameDay(as: start.adding(.day, 1)) }, "The original slot is cleared.")
        moved.cancelled = true
        try expect(calendarOccurrences([block, moved], in: range).count == 2, "Cancelling an occurrence preserves its exception.")
    }

    private static func dashboard(_ store: LocalStore) throws {
        store.updatePreferences { preferences in
            preferences.appearance = .dark
            preferences.cards = [.water, .schedule, .nutrition]
        }
        try expect(store.preferences.cards == [.water, .schedule, .nutrition], "Dashboard visibility and order are saved.")
    }

    private static func bookTypography(_ store: LocalStore) throws {
        let defaults = BookAppearance()
        try expect(defaults.nativeFont().pointSize == 12, "Body size defaults to 12 pt.")
        try expect(defaults.nativeFont(.title).pointSize == 24, "Page titles default to 24 pt.")
        try expect(defaults.nativeFont(.section).pointSize == 14, "Section headings default to 14 pt.")
        if NSFont(name: "ComicSansMS", size: 12) != nil {
            try expect(defaults.nativeFont().fontName == "ComicSansMS", "Body text selects the actual Comic Sans MS face.")
        }
        if NSFont(name: "ComicSansMS-Bold", size: 14) != nil {
            try expect(defaults.nativeFont(.section).fontName == "ComicSansMS-Bold", "Headings use the Comic Sans MS bold face.")
        }

        var previousAppearance = defaults
        previousAppearance.fontFamily = "Menlo"
        previousAppearance.fontSize = 16
        let legacy = try JSONEncoder().encode(previousAppearance)
        var appearance = try JSONDecoder().decode(BookAppearance.self, from: legacy)
        let morning = BookHeading.tasks(.morning)
        let notes = BookHeading.journal(.notes)
        try expect(appearance.marker(for: morning) == morning.defaultMarker, "Missing marker settings use the new defaults.")
        try expect(appearance.marker(for: notes) == notes.defaultMarker, "Existing journals inherit the default marker.")
        appearance.setMarker(BookMarkerStyle(color: BookColor(0xCFACFF), opacity: 0.4, enabled: false), for: morning)
        appearance.notebookLines = false
        let styled = NSAttributedString(string: "Previously formatted", attributes: [
            .font: previousAppearance.nativeFont(),
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .backgroundColor: NSColor.yellow
        ])
        let rtf = styled.rtf(from: NSRange(location: 0, length: styled.length), documentAttributes: [:])
        try expect(rtf != nil, "The existing journal text has recoverable rich formatting.")
        let entry = JournalEntry(date: Date.now.day.adding(.day, -1), period: .daily, notes: styled.string,
                                 formatting: [JournalSection.notes.rawValue: rtf].compactMapValues { $0 })
        try expect(store.put(entry), "The styled journal entry is stored.")
        store.updatePreferences { $0.bookAppearance = appearance }
        let saved = store.preferences.bookAppearance
        try expect(saved == appearance && saved?.fontFamily == "Menlo" && saved?.fontSize == 16,
                   "Book preferences preserve the customized font and marker settings.")
        try expect(saved?.marker(for: notes) == notes.defaultMarker, "Changing one marker leaves other sections unchanged.")
        try expect(store.get(JournalEntry.self, entry.id)?.formatting == entry.formatting,
                   "Changing book typography leaves previously styled journal text intact.")
    }

    private static func water(_ store: LocalStore, now: Date) throws {
        let first = WaterEntry(date: now, milliliters: 2 * WaterUnit.ounces.factor)
        let tomorrow = WaterEntry(date: now.day.adding(.day, 1), milliliters: 1000)
        try expect(store.putTogether([first, tomorrow]), "Water intake is saved.")
        let day = CalendarScale.day.interval(around: now)
        try expect(store.waterEntries(in: day) == [first], "Midnight belongs to the following day.")
        try expect(WaterUnit.ounces.label(first.milliliters) == "2 fl oz", "Fluid ounces round-trip from the canonical volume.")
    }

    private static func nutrition(_ store: LocalStore, now: Date) throws {
        var dal = Food(title: "Dal", serving: "100 g", label: NutritionFacts(amounts: [.energy: 100, .protein: 6]))
        let recipe = Food(title: "Dal tadka", kind: .recipe, serving: "1 bowl", recipeYield: 4,
                          ingredients: [RecipeIngredient(foodID: dal.id, servings: 8)], vegetarian: true)
        var diary = FoodEntry(date: now, meal: .lunch, planned: 2, actual: 1.5)
        diary.select(recipe, catalog: [dal, recipe])
        try expect(store.putTogether([dal, recipe, diary]), "The meal and its ingredient catalog are saved.")
        try expect(diary.plannedFacts?.amounts[.energy] == 400, "The planned portion uses the recipe yield.")
        try expect(diary.consumedFacts?.amounts[.protein] == 18, "The recorded portion scales each nutrient.")
        dal.label.amounts[.protein] = 9
        try expect(store.put(dal), "Ingredient can be revised.")
        let total = store.nutrition(in: CalendarScale.day.interval(around: now))
        try expect(total.amounts[.protein] == 18 && total.amounts[.sodium] == nil, "Historical nutrition remains a snapshot.")
        try expect(store.linkedAgenda(in: CalendarScale.day.interval(around: now)).contains { $0.id == diary.id },
                   "The calendar reads the food diary record directly.")
    }

    private static func wellnessReminders(now: Date) throws {
        let store = try LocalStore(inMemory: true)
        store.updatePreferences {
            $0.water = WaterSettings(goal: 450)
            $0.reminders = ReminderSettings(enabled: true, quiet: true)
            $0.hydrationReminder = HydrationReminder(enabled: true, intervals: false, times: [720, 720, 1320])
        }
        let day = CalendarScale.day.interval(around: now)
        func today() -> [NotificationSpec] {
            store.wellnessNotificationSpecs(now: now).filter { $0.fireDate.map(day.includes) == true }
        }
        try expect(today().count == 1, "Repeated times and quiet hours produce only one reminder.")
        let glass = WaterEntry(date: now, milliliters: 250)
        try expect(store.saveWater(glass), "A drink can be logged.")
        var revised = glass
        revised.milliliters = 500
        try expect(store.saveWater(revised), "A drink can be edited.")
        try expect(today().isEmpty, "A completed goal cancels today's water reminders.")
        store.deleteWater(revised)
        store.undoWater()
        try expect(store.waterEntries(in: day) == [revised], "Undo restores a deleted drink with its identity.")
        store.undoWater()
        try expect(store.waterEntries(in: day) == [glass], "Undo restores the original edit values.")
        store.undoWater()
        try expect(store.waterEntries(in: day).isEmpty, "Undo removes a new drink.")
        try expect(store.respondToWellnessReminder(.water, response: "snooze", identifier: "life.test", now: now),
                   "Notification snooze is accepted.")
        try expect(today().contains { $0.fireDate == now.addingTimeInterval(15 * 60) },
                   "Snooze uses the selected duration.")
        try expect(store.respondToWellnessReminder(.water, response: "record", identifier: "life.test", now: now)
                   && store.respondToWellnessReminder(.water, response: "record", identifier: "life.test", now: now),
                   "The quick-log action is safe to repeat.")
        try expect(store.waterEntries(in: day).map(\.milliliters) == [240], "One action yields one preset water entry.")
        store.updatePreferences { $0.hydrationReminder?.pausedUntil = now.atHour(13) }
        try expect(today().isEmpty, "Temporary pause suppresses earlier water reminders.")
    }

    private static func recipeBook(now: Date) throws {
        let store = try LocalStore(inMemory: true)
        let flour = RecipeIngredient(foodID: UUID(), detail: IngredientDetail(
            name: "Flour", quantity: 2, unit: .cups, condition: .dry, gramsPerUnit: 120,
            nutrition: NutritionFacts(amounts: [.energy: 350, .sugar: 0]), perHundredGrams: true
        ))
        let liquid = RecipeIngredient(foodID: UUID(), detail: IngredientDetail(
            name: "Oil", quantity: 1, unit: .tablespoons, nutrition: NutritionFacts(amounts: [.energy: 700]),
            perHundredGrams: true
        ))
        let data = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/nT8AAAAASUVORK5CYII=")!
        let photo = RecipePhoto(image: data, crop: PhotoCrop(zoom: 2))
        var recipe = Food(title: "Flatbread", kind: .recipe, recipeYield: 4, ingredients: [flour, liquid],
                          recipe: RecipeDetail(cookedGrams: 320, photos: [photo], primaryPhotoID: photo.id,
                                               steps: [RecipeStep(text: RecipeText(text: "Mix."), photos: [photo])]))
        let batch = recipe.batchFacts(using: [])
        try expect(batch.amounts[.energy] == 840 && batch.known(.energy) == 1 && batch.sources == 2,
                   "The flour's own conversion is used, with no conversion guessed for oil.")
        try expect(batch.amounts[.sugar] == 0 && batch.amounts[.addedSugar] == nil,
                   "Known zero stays distinct from unavailable nutrition.")
        try expect(store.saveRecipe(recipe), "The recipe and first version save together.")
        let saved = store.get(Food.self, recipe.id)!
        var logged = store.entry(for: saved, date: now)
        logged.actual = 0.5
        try expect(store.put(logged), "A logged recipe portion is saved.")
        try expect(logged.gramsPerServing == 80 && logged.consumedFacts?.amounts[.energy] == 105,
                   "The snapshot supports gram conversion and fractional servings.")
        recipe = saved
        recipe.recipeYield = 2
        recipe.recipe?.photos = []
        try expect(store.saveRecipe(recipe) && store.recipeVersions(recipe.id).count == 2,
                   "Editing the cookbook creates a new version.")
        try expect(store.nutrition(in: CalendarScale.day.interval(around: now)).amounts[.energy] == 105,
                   "New recipe versions leave past intake unchanged.")
        let older = store.get(RecipeVersion.self, logged.recipeVersionID)!
        try expect(older.snapshot.recipe?.photos.first == photo, "Original photo and crop remain with the version.")
        let restored = try LocalStore(inMemory: true)
        try restored.importData(store.exportData(), replace: true)
        let recovered = restored.get(RecipeVersion.self, older.id)?.snapshot.recipe
        try expect(recovered?.photos.first == photo && recovered?.steps.first?.photos.first == photo,
                   "Local backup restores cookbook and step photographs.")
    }

    private static func supplementDiary(now: Date) throws {
        let store = try LocalStore(inMemory: true)
        var plan = SupplementPlan(schedule: SupplementSchedule(
            title: "Vitamin", facts: NutritionFacts(amounts: [.vitaminC: 50]), starts: now.adding(.day, -2)
        ))
        try expect(store.saveSupplement(plan), "A schedule can be stored.")
        store.updatePreferences {
            $0.reminders = ReminderSettings(enabled: true)
            $0.supplementReminders = SupplementReminders(morning: RoutineReminder(enabled: true, clock: 660))
        }
        let day = CalendarScale.day.interval(around: now)
        let pending = store.linkedAgenda(in: day).first!
        try expect(!pending.done && pending.label.contains("Pending"), "Planner reads the scheduled dose without adding a food entry.")
        let alert = store.wellnessNotificationSpecs(now: now).first { $0.fireDate.map(day.includes) == true }!
        store.toggleAgendaCompletion(pending)
        let row = store.supplementOccurrences(on: now).first!
        try expect(row.status == .taken && row.logged?.dose?.takenAt != nil, "Planner completion records one timestamped dose.")
        try expect(store.respondToWellnessReminder(alert.action!, response: "record", identifier: alert.id, now: now),
                   "A stale notification action for the same dose is safe.")
        try expect(store.foodEntries(in: day).count == 1 && store.nutrition(in: day).amounts[.vitaminC] == 50,
                   "Dashboard and Food Diary totals use the same dose exactly once.")
        let analytics = ReportData(store: store).summary(.nutrition, nutrient: .vitaminC, in: day)
        try expect(analytics.actual == 50 && store.linkedAgenda(in: day).filter(\.done).count == 1,
                   "Analytics and Planner reflect the shared intake.")
        try expect(store.wellnessNotificationSpecs(now: now).allSatisfy { $0.fireDate.map(day.includes) != true },
                   "A taken dose cancels its upcoming reminder.")
        var duplicate = row.logged!
        duplicate.id = UUID()
        try expect(!store.put(duplicate), "The store rejects the same plan and day under a different ID.")
        plan.schedule.routine = .afternoon
        plan.schedule.facts = NutritionFacts(amounts: [.vitaminC: 100])
        try expect(store.saveSupplement(plan, now: now.adding(.day, 1)), "Changing a schedule records its previous version.")
        try expect(store.supplementOccurrences(on: now.adding(.day, -1)).first?.schedule.routine == .morning,
                   "Editing the routine preserves past scheduled days.")
        try expect(store.nutrition(in: day).amounts[.vitaminC] == 50, "Editing the supplement leaves historical intake unchanged.")
        try expect(store.recordSupplements([row], status: .skipped), "The dose can be corrected to skipped.")
        try expect(store.nutrition(in: day).amounts[.vitaminC] == nil, "Skipped doses contribute no nutrition.")
    }

    private static func welcomeAndHabits(now: Date) throws {
        let store = try LocalStore(inMemory: true)
        let yesterday = now.adding(.day, -1)
        let first = RecipeText(text: "Begin here", formatting: Data([4, 8]))
        store.saveThought(on: yesterday, entry: first)
        try expect(store.thought(on: now).entry.text.isEmpty, "A new date has a blank thought.")
        store.saveThought(on: yesterday, entry: RecipeText(text: "Revised", formatting: first.formatting))
        try expect(store.all(DailyThought.self).count == 1, "Editing a date reuses its daily thought.")
        try expect(store.thought(on: yesterday).entry.formatting == first.formatting, "Thought formatting survives updates.")
        var practice = Habit(title: "Reading", measure: .quantity, target: 10, unit: "pages",
                             schedule: HabitSchedule(from: now.adding(.day, -4).day))
        try expect(store.saveHabit(practice, now: yesterday), "The original habit is saved.")
        let log = HabitLog(habitID: practice.id, day: yesterday, amount: 10)
        try expect(store.saveHabitLog(log), "An earlier day's habit log is editable.")
        practice.target = 20
        try expect(store.saveHabit(practice, now: now), "A new target records its effective date.")
        let current = store.get(Habit.self, practice.id)!
        try expect(store.habitHistory.status(current, on: yesterday) == .complete, "A target edit preserves historical completion.")
        let linked = Habit(title: "Water", schedule: HabitSchedule(from: now.day), link: .water)
        try expect(store.saveHabit(linked, now: now), "A hydration habit is saved.")
        try expect(store.put(WaterEntry(date: now, milliliters: 2100)), "Hydration data is recorded once.")
        try expect(store.habitHistory.status(linked, on: now) == .complete, "The linked habit derives its completion from hydration.")
        store.toggleHabit(linked, on: now)
        try expect(store.all(HabitLog.self).count == 1, "An automatic habit cannot create an independent log.")
        let day = CalendarScale.day.interval(around: now)
        try expect(store.linkedAgenda(in: day).contains { $0.id == linked.id && $0.done && !$0.canToggle },
                   "Planner reads the linked habit state directly.")
        let backup = try store.exportData()
        let recovered = try LocalStore(inMemory: true)
        try recovered.importData(backup, replace: true)
        try expect(recovered.thought(on: yesterday).entry.text == "Revised", "Daily thoughts are included in local backups.")
    }

    private static func handbook(now: Date) throws {
        let store = try LocalStore(inMemory: true)
        var project = ResearchProject(title: "Thesis", notebook: ResearchNotebookData(stage: .idea))
        try expect(store.saveResearchNotebook(project), "An idea starts as a notebook.")
        project.notebook?.stage = .writing
        let attachment = AcademicAttachment(filename: "observations.txt", contents: Data("trial results".utf8))
        project.notebook?.pages = [NotebookPage(title: "First trial", attachments: [attachment])]
        try expect(store.saveResearchNotebook(project), "A notebook can advance to writing.")
        try expect(store.all(ResearchProject.self).count == 1, "Changing stage does not create a second project.")
        var meeting = ResearchItem(projectID: project.id, title: "Thesis meeting", kind: .meeting,
                                   checklist: [CheckItem(title: "Revise introduction")])
        meeting.academic = AcademicItemData(meeting: MeetingData(date: now, followUp: now.atHour(14)))
        try expect(store.saveAcademicItem(meeting), "A meeting is saved.")
        let action = meeting.checklist[0].id
        let taskID = store.linkMeetingAction(meeting: meeting, actionID: action)
        try expect(taskID != nil && taskID == store.linkMeetingAction(meeting: meeting, actionID: action),
                   "Converting the same meeting action returns one shared Planner task.")
        let task = store.get(WorkTask.self, taskID)!
        try expect(task.projectID == project.id && task.researchItemID == meeting.id, "The task keeps its meeting and project links.")
        try expect(store.linkedAgenda(in: CalendarScale.day.interval(around: now)).contains { $0.id == task.id },
                   "The shared task appears for its planned deadline.")
        let bib = "@article{key, title = {A {Nested} Title}, author = {Doe, Jane and Lee, Kim}, year = 2024, doi={10.1111/example}}"
        let record = PaperReferenceFormat.bib.read(bib).first!
        try expect(record.academic?.paper?.authorList.count == 2 && record.academic?.paper?.year == 2024,
                   "BibTeX imports the authors and date.")
        let ris = PaperReferenceFormat.ris.read(PaperReferenceFormat.ris.write([record])).first!
        try expect(PaperReferenceFormat.duplicates(ris, record), "RIS round trips the DOI and duplicate detection.")
        try expect(record.citation(.apa).contains("Doe, J.") && record.citation(.ieee).contains("J. Doe"),
                   "Citation styles render stored author names without fabricated publication details.")
        let restored = try LocalStore(inMemory: true)
        try restored.importData(store.exportData(), replace: true)
        try expect(restored.get(ResearchProject.self, project.id)?.notebook?.pages.first?.attachments.first == attachment,
                   "Embedded academic attachments are restored with their notebook.")
    }

    private static func handbookReminders(now: Date) throws {
        let store = try LocalStore(inMemory: true)
        store.updatePreferences { $0.reminders = ReminderSettings(enabled: true, quiet: true) }
        let clock = 12 * 60
        let habit = Habit(title: "Read", schedule: HabitSchedule(from: now.day),
                          reminders: [HabitAlertRule(clock: clock), HabitAlertRule(clock: clock), HabitAlertRule(clock: 23 * 60)])
        try expect(store.saveHabit(habit), "The habit reminder rules are stored.")
        let day = CalendarScale.day.interval(around: now)
        let specs = store.handbookNotificationSpecs(now: now).filter { $0.fireDate.map(day.includes) == true }
        try expect(specs.count == 1, "Duplicate times and quiet hours do not create extra notifications.")
        let action = specs.first!.handbookAction!
        try expect(store.respondToHandbookReminder(action, response: "record", id: specs[0].id, now: now)
                   && store.respondToHandbookReminder(action, response: "record", id: specs[0].id, now: now),
                   "Replaying completion uses the same record.")
        try expect(store.all(HabitLog.self).count == 1, "Notification completion creates a single manual habit log.")
        try expect(store.handbookNotificationSpecs(now: now).allSatisfy { $0.fireDate.map(day.includes) != true },
                   "Completing a habit cancels remaining reminders on that day.")
        let manuscript = ResearchItem(title: "Paper", kind: .manuscript, due: now.atHour(18))
        let alert = AcademicAlert(date: now.atHour(15), snooze: 20)
        var deadline = ResearchItem(title: "Submission", kind: .submission, due: manuscript.due,
                                    academic: AcademicItemData(deadline: DeadlineData(manuscriptID: manuscript.id,
                                                                                    alerts: [alert])))
        try expect(store.putTogether([manuscript, deadline]), "The deadline shares its manuscript reference.")
        try expect(store.linkedAgenda(in: day).filter { $0.id == manuscript.id || $0.id == deadline.id }.count == 1,
                   "The associated submission is the single Planner deadline.")
        let alerts = store.reminderPlan(now: now).filter { $0.fireDate.map(day.includes) == true }
        try expect(alerts.count == 1 && alerts[0].fireDate == alert.date,
                   "An explicit deadline reminder replaces the generic reminders for the same submission.")
        deadline.academic?.deadline?.status = .complete
        try expect(store.saveAcademicItem(deadline), "Submission completion is recorded.")
        try expect(store.reminderPlan(now: now).allSatisfy { $0.fireDate.map(day.includes) != true },
                   "Completed submissions have no remaining scheduled reminders.")
    }

    private static func habits(now: Date) throws {
        let start = now.adding(.day, -2)
        let habit = Habit(title: "Reading", measure: .duration, target: 20, schedule: HabitSchedule(from: start))
        let history = HabitHistory([
            HabitLog(habitID: habit.id, day: start, amount: 10),
            HabitLog(habitID: habit.id, day: start.adding(.day, 1), amount: 20)
        ])
        try expect(history.status(habit, on: start, today: now) == .partial, "A sub-target duration is partial.")
        try expect(history.status(habit, on: now, today: now) == .pending, "Today's unlogged habit remains pending.")
        try expect(history.status(habit, on: start.adding(.day, -1), today: now) == .unscheduled, "Days before the schedule stay unscheduled.")
        try expect(history.streak(habit, today: now) == 1, "Today's pending habit leaves yesterday's streak intact.")
    }

    private static func research(_ store: LocalStore, now: Date) throws {
        var timer = FocusState(workMinutes: 25, restMinutes: 5, label: "Reading")
        timer.start(at: now)
        timer.pause(at: now.addingTimeInterval(300))
        try expect(timer.remaining(at: now.addingTimeInterval(600)) == 1200, "Paused countdown is stable.")
        timer.start(at: now.addingTimeInterval(600))
        guard let end = timer.end else { throw TestFailure.expectation("Timer resumed.") }
        try expect(store.put(timer), "Timer is persisted.")
        store.finishFocus(expectedEnd: end)
        store.finishFocus(expectedEnd: end)
        try expect(store.all(StudySession.self).map(\.minutes) == [25], "One focus completion produces exactly one study session.")
        try expect(store.focusState.phase == .rest, "Completed focus advances to the break.")
    }

    private static func tasks(_ store: LocalStore, now: Date) throws {
        let goal = PersonalGoal(title: "Submit manuscript", milestones: [GoalMilestone(title: "Draft", complete: true)])
        let task = WorkTask(title: "Revise", due: now, estimatedMinutes: 45, repeatRule: .weekly, goalID: goal.id)
        try expect(store.putTogether([goal, task]), "Goal and linked task save.")
        try expect(store.scheduleTask(task, at: now), "Task can create a linked calendar block.")
        guard let scheduled = store.get(WorkTask.self, task.id),
              var block = store.get(CalendarBlock.self, scheduled.calendarID) else {
            throw TestFailure.expectation("The linked block is available.")
        }
        try expect(block.minutes == 45, "Time blocking uses the task estimate.")
        block.completed = true
        try expect(store.saveBlock(block), "Calendar completion is persisted.")
        try expect(store.get(WorkTask.self, task.id)?.completed == true, "Calendar completion updates the source task.")
        guard let complete = store.get(WorkTask.self, task.id) else { throw TestFailure.expectation("Task remains available.") }
        store.toggleTask(complete, at: now)
        if let reopened = store.get(WorkTask.self, task.id) { store.toggleTask(reopened, at: now) }
        let repeatCopies = store.all(WorkTask.self).filter { $0.previousOccurrenceID == task.id }
        try expect(repeatCopies.count == 1 && repeatCopies.first?.due == now.adding(.day, 7), "Recurring completion is idempotent.")
        try expect(goal.progress(tasks: [complete]) == 1, "Goal milestones and linked task completion contribute to progress.")
    }

    private static func plannerConsolidation(_ store: LocalStore, now: Date) throws {
        let tomorrow = now.adding(.day, 1)
        let goal = PersonalGoal(title: "Read daily", cadence: .daily, recurring: true)
        let task = WorkTask(title: "Read", goalID: goal.id, plannerDay: now.day, plannerSection: .morning)
        try expect(store.put(goal), "Recurring goal is saved.")
        try expect(store.saveTask(task), "Planner stores the task as an existing task record.")
        try expect(store.moveTask(task.id, to: tomorrow, section: .evening), "The task moves to a new day and section.")
        guard let moved = store.get(WorkTask.self, task.id) else {
            throw TestFailure.expectation("The same task is available after the move.")
        }
        try expect(moved.plannerDay == tomorrow.day && moved.plannerSection == .evening, "The new plan is visible.")
        try expect(moved.planHistory?.last?.previous.day == now.day, "The previous planned day is retained.")
        store.toggleTask(moved, at: tomorrow)
        let restoredGoal = store.get(PersonalGoal.self, goal.id)
        try expect(restoredGoal?.progress(tasks: store.all(WorkTask.self), at: tomorrow) == 1, "Completion updates its goal period.")
        try expect(restoredGoal?.progress(tasks: store.all(WorkTask.self), at: now) == nil, "The earlier period receives no completion credit.")
        try expect(store.all(WorkTask.self).filter { $0.goalID == goal.id }.count == 1, "The move and completion do not duplicate the task.")
    }

    private static func journal(_ store: LocalStore, now: Date) throws {
        let prompt = JournalPrompt(question: "What went well?")
        var entry = store.journal(for: now, period: .daily)
        entry.mood = .good
        entry.answers = [PromptAnswer(id: prompt.id, prompt: prompt.question, text: "Finished a draft.")]
        try expect(store.putTogether([prompt, entry]), "Journal entries and prompts are saved.")
        try expect(store.journal(for: now, period: .daily).words.matches("finished"), "Prompt answers are searchable.")
        try expect(store.journal(for: now, period: .weekly).id != entry.id, "Weekly reflections have their own record.")
    }

    private static func analytics(now: Date) throws {
        let day = CalendarScale.day.interval(around: now)
        let zero = FoodEntry(title: "Skipped portion", facts: NutritionFacts(amounts: [.energy: 200]),
                             date: now, planned: 1, actual: 0)
        let data = ReportData(food: [zero])
        let reported = data.summary(.nutrition, nutrient: .energy, in: day, now: now)
        let missing = data.summary(.nutrition, nutrient: .protein, in: day, now: now)
        try expect(reported.actual == 0 && reported.plan == 200, "An explicit zero portion stays zero.")
        try expect(missing.actual == nil, "An unrecorded nutrient remains missing.")
        try expect(data.summary(.water, nutrient: .energy, in: day, now: now).actual == nil, "Water with no entries is missing.")
    }

    private static func reminders(now: Date) throws {
        let interval = ReminderRule(title: "Water", category: .water, repeatMode: .interval,
                                    date: now.atHour(6), everyHours: 2, throughHour: 22)
        let settings = ReminderSettings(enabled: true, quiet: true)
        let specs = reminderSpecs(interval, settings: settings, now: now)
        try expect(specs.count == 7, "Quiet hours suppress the 6:00 and 22:00 reminders.")
        try expect(specs.allSatisfy { $0.title == AppBrand.name }, "Private delivery hides details.")
        var muted = settings
        muted.muted.insert(.water)
        try expect(reminderSpecs(interval, settings: muted, now: now).isEmpty, "Muted reminder categories produce no notifications.")
    }

    private static func storageRename(directory: URL) throws {
        let support = directory.appending(path: "Storage migration", directoryHint: .isDirectory)
        let legacy = support.appending(path: SadhaneStorage.legacyDirectoryName, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
        let legacyURL = legacy.appending(path: "Planner.store")
        let earlier = try LocalStore(url: legacyURL)
        let task = WorkTask(title: "Existing local task")
        let preference = Preferences(appearance: .dark, reminders: ReminderSettings(enabled: true))
        try expect(earlier.putTogether([task, preference]), "The previous version has data to migrate.")

        let migrated = try LocalStore(applicationSupport: support)
        try expect(migrated.get(WorkTask.self, task.id) == task, "Migration preserves existing records and IDs.")
        try expect(migrated.preferences == preference, "Migration preserves appearance and reminder preferences.")
        try expect(FileManager.default.fileExists(atPath: legacyURL.path), "The original store remains available.")
        let destination = SadhaneStorage.directory(in: support).appending(path: "Planner.store")
        let attributes = try FileManager.default.attributesOfItem(atPath: destination.path)
        try expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600, "The migrated store is private to its owner.")
        try expect(migrated.remove(task), "The migrated database is writable.")
        let reopened = try LocalStore(applicationSupport: support)
        try expect(reopened.get(WorkTask.self, task.id) == nil, "Reopening never imports over the current Sadhane store.")
        try expect(earlier.get(WorkTask.self, task.id) == task, "Changes in Sadhane leave the previous store intact.")

        let corruptSupport = directory.appending(path: "Failed migration", directoryHint: .isDirectory)
        let corruptLegacy = corruptSupport.appending(path: SadhaneStorage.legacyDirectoryName, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: corruptLegacy, withIntermediateDirectories: true)
        try Data("Invalid database".utf8).write(to: corruptLegacy.appending(path: "Planner.store"))
        do {
            _ = try LocalStore(applicationSupport: corruptSupport)
            throw TestFailure.expectation("Invalid old data must not open as an empty Sadhane database.")
        } catch is TestFailure {
            throw TestFailure.expectation("Migration silently opened an invalid old database.")
        } catch {
            let badDestination = SadhaneStorage.directory(in: corruptSupport).appending(path: "Planner.store")
            try expect(!FileManager.default.fileExists(atPath: badDestination.path), "A failed migration publishes no store.")
        }
    }

    private static func persistence(_ store: LocalStore, directory: URL) throws {
        let backup = try store.exportData()
        let url = directory.appending(path: "Planner.sadhane")
        try BackupIO.write(backup, to: url)
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        try expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600, "Export is readable only by its owner.")
        store.remove(store.preferences)
        try expect(store.preferences.appearance == .system, "Preferences were removed for the restore check.")
        try store.importData(Data(contentsOf: url), replace: true)
        try expect(store.preferences.appearance == .dark, "Appearance survives restoration.")
        let saved = store.all(WorkTask.self).count
        do {
            try store.importData(Data("{\"version\":999,\"exportedAt\":0,\"records\":[]}".utf8), replace: true)
            throw TestFailure.expectation("Unsupported backup should fail.")
        } catch StoreError.unsupportedBackup {
            try expect(store.all(WorkTask.self).count == saved, "Invalid restores leave the existing database intact.")
        }
    }
}
