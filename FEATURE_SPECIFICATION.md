# Sadhane (ಸಾಧನೆ) feature specification

This specification records the requirements agreed after reviewing the existing app. It carries forward the current workflows and defines the next changes. Data model notes are proposals for implementation. Open decisions are listed at the end.

Sadhane remains a native, offline macOS application with local storage and no cloud synchronization or external backend. The Sadhane name, logo, and current interface remain the design baseline. UI designs will be supplied separately.

## 1. Weekly planner and calendar

**Retained scope.** Day, week, month, and year views, date navigation, time blocks, recurring activities, color-coded categories, drag-and-drop scheduling, weekly goals, and daily notes.

- Support all-day activities alongside timed activities. Store all-day dates as calendar days so they stay on the intended day across time-zone and daylight-saving changes.
- Duplicate an existing activity as an independent record. Preserve the source activity and give the copy its own identity and completion history.
- Assign a priority level to each activity.
- Support pending, in progress, completed, partially completed, skipped, and rescheduled statuses. Preserve which status applied to each occurrence and when it changed.
- Record planned start, end, and duration separately from actual start, end, and duration. Allow incomplete actual timing while work is underway. Keep unavailable historical timing unknown.
- Preserve the original planned times, subsequent schedule changes, and actual work or completion recorded before a reschedule. Moving a recurring occurrence must preserve its link to the series and leave other occurrences intact.

**Data model and dependencies.** The current `CalendarBlock` stores one start and duration, a completed flag, and optional series linkage. Introduce stable occurrence identity independent of the scheduled time, an all-day date representation, priority and status, and dated schedule and status history. Actual timing belongs to the occurrence or attempt on which it was recorded. Calendar queries need to handle activities spanning a day boundary. Dashboard, analytics, linked tasks, and notification reconciliation depend on occurrence identity and status. [Calendar models](Sources/Sadhane/Data/CalendarModels.swift#L69), [linked agenda](Sources/Sadhane/Data/Agenda.swift#L26)

## 2. Personalized daily dashboard

**Retained scope.** Today’s schedule and priorities, hydration and nutrition summaries, daily habits, research progress, upcoming deadlines and reminders, quick logging, and customizable, rearrangeable modules.

- Show separate pending, completed, and overdue task counts. Display overdue tasks independently so they remain visible when there are also pending tasks.
- Show planned versus actual progress for today using the planner’s occurrence and timing records. Distinguish known progress from missing actual data.

**Data model and dependencies.** Derive counts from task state, deadline, and completion time, and daily progress from the same aggregation rules used by Analytics. Dashboard summaries should reuse the source records. The existing task filter includes overdue tasks in pending, so the dashboard needs its own agreed scope and count rules. [Current dashboard counts](Sources/Sadhane/Features/DashboardView.swift#L137), [task status logic](Sources/Sadhane/Features/Tasks.swift#L37)

## 3. Water tracking

**Retained scope.** Custom daily goals and vessel sizes, quick and custom logging, timestamped history, editing and deletion, mL/L/fl oz, daily through yearly trends, and hydration reminders.

- Show remaining water in the chosen unit. Remaining quantity reaches zero when the goal is met. The logged total still reflects amounts beyond the goal.
- Show a numeric goal completion percentage calculated from the recorded total and the applicable daily goal.
- Support undo for logging, editing, and deletion. An undo restores the prior amount, vessel, timestamp, and record identity where applicable. Recalculate every affected day, including both dates when an edit moves an entry.

**Data model and dependencies.** Reuse the timestamped water entry and canonical volume in milliliters. Remaining quantity and percentage are derived values. Undo needs the before and after state of each successful write and a consistent way to restore it. Persisted undo history and dated goal settings depend on the decisions below. [Water entries and preferences](Sources/Sadhane/Features/Hydration.swift#L21)

## 4. Diet and nutrition

**Retained scope.** Meal diary and advance planning, custom foods and labels, homemade Indian and vegetarian meals, planned and actual portions, favorites and frequently logged foods, supplements, nutrient targets, and historical trends. Retain calories, macronutrients, fiber, sugar, saturated fat, sodium, cholesterol, vitamins, and minerals.

- Represent an unknown nutrient separately from an explicitly recorded zero at the food, ingredient, recipe, meal, and report levels.
- Indicate when a nutrient total is incomplete. A sum based on known contributors is a partial total. A nutrient with no known contributors remains unknown.
- Report nutrient-specific coverage wherever totals combine multiple relevant inputs. State what the coverage measures so the result can be interpreted consistently.
- Support reusable recipes with editable ingredient selections, quantities, serving sizes, and batch yield. Calculate nutrients per serving from the ingredient quantities. Preserve the nutrition and serving details associated with previously logged portions.

**Data model and dependencies.** Extend the existing optional nutrient amounts and ingredient quantities with enough coverage information to survive recipe calculation and food-entry snapshots. Recipe edits need a defined version boundary for existing meal plans. Carry completeness information into the diary, Dashboard, Analytics, and backup exports. [Nutrition facts, recipes, and log snapshots](Sources/Sadhane/Features/Nutrition.swift#L27)

## 5. Habits and routines

**Retained scope.** Custom habits and categories, morning/afternoon/evening routines, completion, quantity, frequency and duration measures, scheduled-day statuses, weekly and monthly matrices, completion rates, and individual reminders.

- Report current and longest streaks. Preserve historical streak records with enough date and schedule information to explain how each streak was calculated.
- Skipped occurrences preserve streak continuity and add no completed occurrence to the streak or the completion-rate numerator.
- Exclude not-scheduled days from the completion-rate calculation. A period with no eligible occurrences has no completion-rate value.
- Support daily, selected-weekday, interval-based, and monthly recurrence. Preserve the effective schedule when a recurrence or target changes.

**Data model and dependencies.** Extend dated habit schedules with recurrence parameters and retain the target and measurement rules used for historical occurrences. Current logs can be evaluated against the habit’s latest target, so history needs explicit provenance. Streak records may be derived from preserved schedules and logs or persisted as summaries. Both approaches must support backdated corrections and feed the same results to Habits and Analytics. [Schedules and habit history](Sources/Sadhane/Features/Habits.swift#L51)

## 6. Academic and research progress

**Retained scope.** Research projects and milestones, study logging, customizable focus and Pomodoro timers, paper lists and notes, literature reviews, experiments, coding activities, conference and submission deadlines, and meeting notes and action items.

- Organize manuscripts into sections and subsections with independent statuses, progress, and section-level word-count targets.
- Preserve manuscript revision history and associate revisions with the manuscript or affected section so earlier progress can be reviewed.
- Record estimated and actual duration separately for individual research activities and study sessions, including timer-created sessions. Existing recorded study duration remains available.
- Report project-level and activity-level progress, including estimated versus actual time and manuscript section progress where applicable.

**Data model and dependencies.** The current research item has a stage and aggregate word-count fields. Add ordered section identities and parent relationships, section progress, and dated revisions. Research activities and study sessions need separate estimated and actual durations. Define how an activity may link to a planner block, task, or focus session so a single interval can contribute to multiple views without being counted twice in project totals. [Research items and study sessions](Sources/Sadhane/Features/Research.swift#L45)

## 7. Tasks and goals

**Retained scope.** Tasks, subtasks, and checklists, categories, tags, priorities, due dates, recurrence, estimated and actual durations, status views, search and filters, project and goal links, and planner integration.

- Provide user-selectable sorting by priority, deadline, creation date, completion date, and title.
- Support daily, weekly, monthly, quarterly, and yearly goals, with both one-time and recurring goals.
- Give each recurring goal period its own targets, milestones, and progress record. Beginning a new period must leave earlier periods available for review and comparison.
- Preserve historical goal and milestone progress when a goal template changes. Retain dated progress changes so earlier milestones can be reviewed as they stood in that period.

**Data model and dependencies.** Store a goal definition separately from its period instances and dated milestone progress. Task links need to identify the credited goal period when applicable. Define how existing short- and long-term goals map into the new model while preserving their labels, deadlines, milestones, and completion data. Existing task fields cover all five sort keys. A new sort preference is needed if the selection should survive restart. [Tasks and goal model](Sources/Sadhane/Features/Tasks.swift#L14)

## 8. Journaling

**Retained scope.** Dated diary entries, morning intentions, evening reflections, gratitude, accomplishments, mood, free-form notes, custom prompts, search, and automatic saving.

- Add dedicated challenges and lessons learned fields.
- Support customizable journal sections with stable identities and applicability to daily, weekly, or monthly entries.
- Preserve previous daily, weekly, and monthly reflections when a new period begins or a section is renamed, reordered, or retired. Saved content remains readable and searchable.

**Data model and dependencies.** Extend journal entries with the dedicated fields and stored values for custom sections. Keep section definitions distinct from saved entry content and retain historical labels or definitions as needed. Existing reflections already have period keys. Template changes should preserve those records. [Journal entries and period lookup](Sources/Sadhane/Features/Journal.swift#L34)

## 9. Analytics

**Retained scope.** Daily through yearly summaries, custom date ranges, planned versus actual measures, hydration and nutrition trends, habit completion rates, study and research hours, task and goal completion, activity heatmaps, interactive charts, and historical comparisons based on recorded data.

- Report current and longest habit streaks and support review of historical streaks.
- Report historical milestone-level goal progress and compare independent goal periods.
- Compare planned and actual activity duration. Preserve the ability to trace comparisons to the underlying plans and work records when an activity has moved.
- Distinguish missing, incomplete, and explicitly zero-valued data in summaries, charts, and comparisons. Carry coverage information into aggregates where applicable.

**Data model and dependencies.** Extend report values with completeness and coverage metadata. Analytics depends on dated plans and actuals, habit schedule and streak history, nutrient coverage, goal period instances, and milestone progress. Previous-period or cross-period comparisons should use consistent aggregation rules and retain the measurement context for historical results. [Current analytics calculations](Sources/Sadhane/Features/Analytics.swift#L49)

## 10. Reminders and notifications

**Retained scope.** Local reminders for hydration, meals, supplements, habits, tasks, academic deadlines, study, and journaling, with custom schedules, quiet hours, and individual notification preferences.

- Add a dedicated daily planning reminder with its own settings.
- Support fixed-time reminders and reminders whose eligibility or timing depends on an item’s completion state.
- Allow notification timing to be set for an individual deadline. Support per-item overrides of inherited reminder settings.
- Reconcile pending notifications when an item is completed, reopened, rescheduled, muted, or deleted. Repeated reconciliations should leave one active request per intended reminder.
- Verify actual delivery on a signed macOS build with notification permission enabled. Include foreground, background, and app-quit delivery for scheduled alerts. Verify that completion, rescheduling, overrides, and quiet hours suppress or replace alerts as expected. Observe a delivered alert or Notification Center entry for delivery cases. Record the macOS version and relevant notification settings.

**Data model and dependencies.** Add a dedicated planning category, reminder timing and completion conditions, stable links to affected items or occurrences, and override values with an explicit precedence policy. A request already scheduled with macOS can deliver while Sadhane is closed. The spec must define when Sadhane evaluates completion conditions and cancels outstanding requests. The current automated checks cover scheduling logic. System delivery remains an acceptance requirement. [Current reminder scheduling](Sources/Sadhane/Features/Reminders.swift#L159), [Apple local notification scheduling](https://developer.apple.com/documentation/usernotifications/scheduling-a-notification-locally-from-your-app)

## 11. Privacy and data management

**Retained scope.** Local SwiftData storage, offline operation, restrictive local file permissions, backup export, merge import, restore, and pre-restore recovery copies.

- Offer password-protected encrypted backup export as an option. The backup must support local import or restoration with the correct password on another supported Mac.
- Authenticate and validate encrypted backups before changing the database. A wrong password, corrupted file, or unsupported version must leave existing records unchanged. Keep passwords and decrypted backup contents out of logs and persistent temporary files.
- Preserve existing user data, record identities, links, preferences, and historical records across upgrades, regular edits, and backup round trips. Keep the existing store and version 1 backup import compatible.
- Keep storage, migration, encryption, and restoration local. The optional backup protection applies to the backup file. Live database encryption is outside this requirement.

**Data model and dependencies.** SwiftData wraps records with a stable ID, a record kind, and a Codable payload. Compatibility needs to cover payload decoding as well as the backup container version. Introduce a versioned encrypted backup format using established authenticated encryption and password-based key derivation from reviewed libraries. Decide the supported system APIs or libraries before implementation. [Record payloads](Sources/Sadhane/Data/LocalStore.swift#L14), [backup format](Sources/Sadhane/Data/LocalStore.swift#L214), [NIST password-based key derivation](https://csrc.nist.gov/pubs/sp/800/132/final), [OWASP cryptographic storage guidance](https://cheatsheetseries.owasp.org/cheatsheets/Cryptographic_Storage_Cheat_Sheet.html)

## Compatibility and cross-feature acceptance

- **Legacy records.** Migrate known fields and relationships without backfilling unsupported detail. Existing planned durations remain planned. Legacy completion flags can map to statuses. Missing actual times, revision history, and historical milestone dates remain unknown. A legacy nutrient aggregate with unavailable contributor information keeps that coverage unknown.
- **Stable period identity.** Define local day, week, month, quarter, and year boundaries consistently wherever they apply. Test daylight-saving changes, time-zone changes, leap dates, month-end recurrence, and work spanning midnight. Persist enough context to keep prior periods stable after settings change.
- **Single source of recorded work.** Dashboard and Analytics consume the same underlying records as entry views. An activity linked to a task or study session keeps both its planning and work history while contributing only once to each metric.
- **Upgrade and backup checks.** Use representative version 1 fixtures with recurring activities, nutrient blanks and zeroes, goal milestones, and all three journal periods. Check upgrade, export, re-import, and restore outcomes, including links and historical reports. Check interrupted operations, older backups merged over edited data, wrong passwords, and malformed payloads before approving a release.

## Open decisions

| Topic | Decision needed |
| --- | --- |
| Activity status and time | Confirm priority levels and allowed transitions. Decide whether rescheduled describes the prior attempt, the current occurrence, or both. Define whether duplicate includes a selected occurrence or a series and which settings carry over. Choose how manually entered duration reconciles with start and end, including pauses and all-day work. |
| Daily dashboard and comparisons | Decide which dates and tasks the counts include, whether pending excludes overdue, and what daily progress summarizes. Choose whether planned versus actual uses the original plan, the latest plan, or both views. |
| Hydration undo and goals | Decide whether undo covers the most recent change or a sequence of changes, whether it persists across restart, and what happens after a conflicting edit or restore. Confirm whether historical percentages use the goal effective on each day. |
| Nutrition coverage | Choose the denominator for coverage, such as relevant ingredient or meal-entry count. Define how zero-sized portions affect coverage and whether saved meal plans use the recipe version they were planned with or follow later recipe edits until logged. |
| Habit schedules and streaks | Define interval units and anchors, month-day rules for short months, and how to handle edits or corrections to closed periods. Confirm whether skipped days stay in the completion-rate denominator and whether partial days end a streak. |
| Manuscript revisions and progress | Decide whether revisions contain full section text, notes and metadata, or both. Define how word counts are entered or derived and how child section progress rolls up to parent sections. |
| Task sorting and goal periods | Decide sort direction defaults, ordering of undated and incomplete tasks, and whether sort is saved. Define calendar versus rolling periods, week and quarter boundaries, missed periods when the app is closed, and how carried-over work is credited. |
| Journal history | Decide whether section customization applies globally or per period. Clarify whether history means preserving prior period entries or also retaining revisions within an entry. Define section removal behavior and its effect on past entries. |
| Completion-dependent reminders | Decide whether these alerts fire only if work is unfinished, trigger after completion, or support both. Define evaluation while the app is closed, override precedence, lead-time or absolute-time options, and whether quiet hours skip or defer delivery. |
| Backup and historical retention | Decide whether automatic pre-restore recovery copies also use encryption and what password recovery policy applies. Confirm merge behavior when an older backup conflicts with newer history, and which explicit deletion or retention rules apply to historical records. |
