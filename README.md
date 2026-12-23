# Sadhane (ಸಾಧನೆ)
Sadhane is a native, offline personal planner for macOS 26 and later. It uses SwiftUI, SwiftData, Swift Charts, and UserNotifications. The app has no third-party dependencies.

## Build and open

Use Swift 6.2 or later with the macOS 26 SDK. Full Xcode is optional. The build script can use the macOS 26 SDK installed with Command Line Tools.

```sh
./Scripts/build-app.sh
open "dist/Sadhane.app"
```

The script creates an ad hoc signed app for local use. Pass `debug` to build a debug bundle. The build and test commands work offline. If an outer execution sandbox prevents SwiftPM from starting its own sandbox, use `SADHANE_NESTED_SANDBOX=1 ./Scripts/build-app.sh`.

## Using the app

- Use **Today** to write and revisit your Thought of the Day.
- Use the **Planner** daily book to organize tasks by time of day, write notes and reflections, and open scheduled activities. Drag tasks onto a book section or date. The Planner also contains all tasks, a dedicated journal page, and the original day, week, month, and year calendar views.
- Use **Hydration**, **Nutrition**, and **Habits** to log entries and review their history. Create recipe ingredients in the food library, then add them to a recipe and specify its serving yield.
- Use **Academic Handbook** to organize research notebooks, read papers, and log study time. The focus timer keeps its progress if you navigate away. Use **Goals** to review milestones, achievement history, and linked tasks. Linked tasks open in the Planner.
- Journal entries in Planner save as you type. **Analytics** provides date ranges, period comparisons, and an activity heatmap. Select chart intervals to inspect recorded values.
- Enable **Reminders** in the app to request macOS notification permission. Configure schedules, category preferences, and quiet hours there.

Keyboard shortcuts include ⌘1 for Today, ⌘2 for Planner, ⌘3 for Goals, ⌘4 for the Planner journal, and ⌘, for Settings. ⌘N adds a record in views that have a primary new-record action.

## Local data and backups

The database lives in `~/Library/Application Support/Sadhane`. On first launch after the rename, Sadhane copies the previous database when the new database is absent. It keeps the original database in place. Existing reminders retain their settings. macOS may ask for notification permission again under the new app identifier.

Settings exports `.sadhane` backups and can still import older backups. A restore saves a recovery backup in the local `Recovery` folder first. Exported files contain planner and health information and use owner-only file permissions.

## Verification

```sh
./Scripts/test.sh
```

The checks use temporary and in-memory databases. They exercise local persistence across a process restart, backup and restore, recurring blocks and tasks, recipe nutrition, habit history, a persisted focus timer, calendar links, analytics, and reminder scheduling.
