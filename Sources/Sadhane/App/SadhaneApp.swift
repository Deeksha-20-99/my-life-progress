import AppKit
import SwiftUI
import UserNotifications

enum AppBrand {
    static let english = "Sadhane"
    static let kannada = "ಸಾಧನೆ"
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? english

    static var bilingualName: String {
        name == kannada ? "\(kannada) (\(english))" : "\(english) (\(kannada))"
    }
}

enum Destination: String, CaseIterable, Identifiable {
    case today = "Today", planner = "Planner", water = "Hydration", nutrition = "Nutrition"
    case habits = "Habits", research = "Academic Handbook", goals = "Goals"
    case analytics = "Analytics", reminders = "Reminders", settings = "Settings"
    var id: Self { self }

    var icon: String {
        switch self {
        case .today: "sun.max"
        case .planner: "calendar"
        case .water: "drop"
        case .nutrition: "fork.knife"
        case .habits: "repeat"
        case .research: "graduationcap"
        case .goals: "target"
        case .analytics: "chart.bar.xaxis"
        case .reminders: "bell"
        case .settings: "gearshape"
        }
    }
}

#if !PLANNER_TESTS
@main
#endif
struct SadhaneApp: App {
    @NSApplicationDelegateAdaptor(PlannerDelegate.self) private var delegate
    @State private var delivery = ReminderDelivery.shared
    private let store: LocalStore?
    private let openingError: String?
    @State private var destination: Destination? = .today
    @State private var plannerWorkspace: PlannerWorkspace = .book
    @State private var plannerDate = Date.now
    @State private var plannerGoal: UUID?

    init() {
        do {
            let preview = ProcessInfo.processInfo.arguments.contains("--in-memory")
                || Bundle.main.object(forInfoDictionaryKey: "SadhaneInMemoryPreview") as? Bool == true
            store = try LocalStore(inMemory: preview)
            openingError = nil
        } catch {
            store = nil
            openingError = error.localizedDescription
        }
        PlannerDelegate.store = store
    }

    var body: some Scene {
        Window(AppBrand.name, id: "main") {
            if let store {
                RootView(destination: $destination, plannerWorkspace: $plannerWorkspace,
                         plannerDate: $plannerDate, plannerGoal: $plannerGoal)
                    .environment(store)
                    .environment(delivery)
            } else {
                ContentUnavailableView(
                    "Local database unavailable", systemImage: "externaldrive.badge.exclamationmark",
                    description: Text(openingError ?? "Restart \(AppBrand.name) to try again.")
                )
                .padding(35)
            }
        }
        .defaultSize(width: 1200, height: 820)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About \(AppBrand.name)") {
                    NSApp.orderFrontStandardAboutPanel(options: [.applicationName: AppBrand.bilingualName])
                }
            }
            CommandMenu("Navigate") {
                Button("Today") { destination = .today }.keyboardShortcut("1", modifiers: .command)
                Button("Planner") { plannerWorkspace = .book; destination = .planner }.keyboardShortcut("2", modifiers: .command)
                Button("Goals") { destination = .goals }.keyboardShortcut("3", modifiers: .command)
                Button("Planner Journal") { plannerWorkspace = .journal; destination = .planner }.keyboardShortcut("4", modifiers: .command)
                Divider()
                Button("Settings") { destination = .settings }.keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}

struct RootView: View {
    @Environment(LocalStore.self) private var store
    @Environment(ReminderDelivery.self) private var delivery
    @Environment(\.scenePhase) private var scenePhase
    @Binding var destination: Destination?
    @Binding var plannerWorkspace: PlannerWorkspace
    @Binding var plannerDate: Date
    @Binding var plannerGoal: UUID?
    @State private var reminderRefresh = Date.now

    var body: some View {
        let notificationPlan = store.reminderPlan(now: max(reminderRefresh, .now))
        NavigationSplitView {
            List(selection: $destination) {
                Section("Plan") {
                    navigation([.today, .planner, .goals])
                }
                Section("Track") {
                    navigation([.water, .nutrition, .habits, .research, .analytics])
                }
                Section("Manage") {
                    navigation([.reminders, .settings])
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 175, ideal: 205, max: 275)
        } detail: {
            detail(destination ?? .today)
                .navigationTitle(AppBrand.name)
        }
        .frame(minWidth: 680, minHeight: 480)
        .tint(.pine)
        .preferredColorScheme(colorScheme)
        .task(id: NotificationPlanKey(specs: notificationPlan, active: scenePhase == .active)) {
            await delivery.reconcile(notificationPlan, store: store)
        }
        .task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(60)) } catch { break }
                reminderRefresh = .now
            }
        }
        .task(id: store.focusState.end) {
            guard let end = store.focusState.end else { return }
            let seconds = max(0, end.timeIntervalSinceNow)
            do {
                try await Task.sleep(for: .seconds(seconds))
                try Task.checkCancellation()
                store.finishFocus(expectedEnd: end)
            } catch is CancellationError {
                return
            } catch {
                store.errorMessage = error.localizedDescription
            }
        }
        .alert(AppBrand.name, isPresented: Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } }
        )) {
            Button("OK") { store.errorMessage = nil }
        } message: {
            Text(store.errorMessage ?? "")
        }
    }

    private var colorScheme: ColorScheme? {
        switch store.preferences.appearance {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    private func navigation(_ destinations: [Destination]) -> some View {
        ForEach(destinations) { item in
            Label(item.rawValue, systemImage: item.icon).tag(item)
        }
    }

    @ViewBuilder private func detail(_ destination: Destination) -> some View {
        switch destination {
        case .planner: PlannerWorkspaceView(workspace: $plannerWorkspace, date: $plannerDate, goalFilter: $plannerGoal)
        case .water: HydrationView()
        case .nutrition: NutritionView()
        case .habits: HabitsView()
        case .research: AcademicHandbook()
        case .goals:
            TasksView(scope: .goals, openGoalTasks: { goal in
                plannerGoal = goal
                plannerWorkspace = .tasks
                self.destination = .planner
            })
        case .analytics: AnalyticsView()
        case .reminders: RemindersView()
        case .today: WelcomeView()
        case .settings: SettingsView()
        }
    }
}


private struct NotificationPlanKey: Equatable {
    var specs: [NotificationSpec]
    var active: Bool
}

final class PlannerDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    @MainActor static weak var store: LocalStore?

    func applicationWillFinishLaunching(_ notification: Notification) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let snooze = UNNotificationAction(identifier: "snooze", title: "Snooze")
        let dismiss = UNNotificationAction(identifier: "dismiss", title: "Dismiss")
        let water = UNNotificationAction(identifier: "record", title: "Log water preset")
        let dose = UNNotificationAction(identifier: "record", title: "Mark as taken")
        center.setNotificationCategories([
            UNNotificationCategory(identifier: "sadhane.water", actions: [water, snooze, dismiss], intentIdentifiers: []),
            UNNotificationCategory(identifier: "sadhane.supplements", actions: [dose, snooze, dismiss], intentIdentifiers: []),
            UNNotificationCategory(identifier: "sadhane.habit", actions: [
                UNNotificationAction(identifier: "record", title: "Mark complete"), snooze, dismiss
            ], intentIdentifiers: []),
            UNNotificationCategory(identifier: "sadhane.habit.linked", actions: [snooze, dismiss], intentIdentifiers: []),
            UNNotificationCategory(identifier: "sadhane.deadline", actions: [snooze, dismiss], intentIdentifiers: [])
        ])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let request = response.notification.request
        let identifier = request.identifier
        let choice = response.actionIdentifier
        guard ["dismiss", "record", "snooze"].contains(choice) else { return }
        if choice != "dismiss" {
            if let data = request.content.userInfo["wellnessAction"] as? Data,
               let action = try? JSONDecoder().decode(WellnessReminderAction.self, from: data) {
                await Self.perform(action, choice: choice, identifier: identifier)
            } else if let data = request.content.userInfo["handbookAction"] as? Data,
                      let action = try? JSONDecoder().decode(HandbookReminderAction.self, from: data) {
                await Self.performHandbook(action, choice: choice, identifier: identifier)
            }
        }
        center.removeDeliveredNotifications(withIdentifiers: [identifier])
    }

    @MainActor
    private static func performHandbook(_ action: HandbookReminderAction, choice: String, identifier: String) async {
        guard let store, store.respondToHandbookReminder(action, response: choice, id: identifier) else { return }
        await ReminderDelivery.shared.reconcile(store.reminderPlan(), store: store)
    }

    @MainActor
    private static func perform(_ action: WellnessReminderAction, choice: String, identifier: String) async {
        guard let store, store.respondToWellnessReminder(action, response: choice, identifier: identifier) else { return }
        await ReminderDelivery.shared.reconcile(store.reminderPlan(), store: store)
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
