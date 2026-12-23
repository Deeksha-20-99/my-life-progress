import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum BackupIO {
    static let contentType = UTType(SadhaneStorage.backupTypeIdentifier)
        ?? UTType(filenameExtension: SadhaneStorage.backupExtension, conformingTo: .json)
        ?? .json

    static var readableTypes: [UTType] {
        [contentType, UTType(filenameExtension: SadhaneStorage.legacyBackupExtension, conformingTo: .json) ?? .json, .json]
    }

    static func write(_ data: Data, to url: URL) throws {
        let target = url.deletingLastPathComponent()
        let temporary = target.appending(path: ".sadhane-\(UUID().uuidString)")
        let manager = FileManager.default
        guard manager.createFile(atPath: temporary.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteNoPermission)
        }
        defer { try? manager.removeItem(at: temporary) }
        let file = try FileHandle(forWritingTo: temporary)
        do {
            try file.write(contentsOf: data)
            try file.synchronize()
            try file.close()
        } catch {
            try? file.close()
            throw error
        }
        if rename(temporary.path, url.path) != 0 {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    static func recoveryBackup(_ data: Data) throws {
        let directory = SadhaneStorage.directory()
            .appending(path: "Recovery", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        let date = Date.now.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: true)
            .timeSeparator(.omitted).dateSeparator(.dash))
        try write(data, to: directory.appending(path: "Before restore \(date).\(SadhaneStorage.backupExtension)"))
    }
}

struct SettingsView: View {
    @Environment(LocalStore.self) private var store
    @State private var editWater = false
    @State private var editNutrition = false
    @State private var editReminders = false
    @State private var pendingRestore: URL?
    @State private var status = ""

    var body: some View {
        ModulePage(title: "Settings", subtitle: "Personalize \(AppBrand.name) and manage local data.") {
            Surface(title: "Appearance", icon: "circle.lefthalf.filled") {
                Picker("Theme", selection: Binding(
                    get: { store.preferences.appearance },
                    set: { theme in store.updatePreferences { $0.appearance = theme } }
                )) { ForEach(Appearance.allCases) { Text($0.rawValue).tag($0) } }
                    .pickerStyle(.segmented).frame(maxWidth: 325)
            }
            Surface(title: "Targets & notifications", icon: "target") {
                HStack {
                    Button("Hydration settings", systemImage: "drop") { editWater = true }
                    Button("Nutrition targets", systemImage: "fork.knife") { editNutrition = true }
                    Button("Notifications", systemImage: "bell") { editReminders = true }
                }
            }
            Surface(title: "Local data", icon: "externaldrive") {
                Text("Your planner database is stored in your Mac user account. A backup includes your entries and preferences. Keep its file private.")
                    .foregroundStyle(.secondary)
                HStack {
                    Button("Export backup…", systemImage: "square.and.arrow.up") { export() }
                    Button("Import and merge…", systemImage: "square.and.arrow.down") { chooseBackup(replace: false) }
                    Button("Restore from backup…", systemImage: "clock.arrow.circlepath") { chooseBackup(replace: true) }
                }
                if !status.isEmpty { Label(status, systemImage: "checkmark.circle").foregroundStyle(Color.pine) }
            }
        }
        .sheet(isPresented: $editWater) { WaterSettingsEditor(settings: store.waterSettings) }
        .sheet(isPresented: $editNutrition) { NutritionTargetsEditor(facts: store.nutritionTargets) }
        .sheet(isPresented: $editReminders) { ReminderSettingsEditor(settings: store.reminderSettings) }
        .confirmationDialog("Replace the local planner with this backup?", isPresented: Binding(
            get: { pendingRestore != nil }, set: { if !$0 { pendingRestore = nil } }
        ), titleVisibility: .visible, presenting: pendingRestore) { url in
            Button("Restore Backup", role: .destructive) { importBackup(url, replace: true) }
        } message: { url in
            Text("\(AppBrand.name) saves a recovery copy first, then restores \(url.lastPathComponent).")
        }
    }

    private func export() {
        let panel = NSSavePanel()
        panel.title = "Export \(AppBrand.name) Backup"
        panel.nameFieldStringValue = "\(AppBrand.name) \(Date.now.formatted(.iso8601.year().month().day())).\(SadhaneStorage.backupExtension)"
        panel.allowedContentTypes = [BackupIO.contentType]
        panel.canCreateDirectories = true
        panel.begin { response in
            MainActor.assumeIsolated {
                guard response == .OK, let url = panel.url else { return }
                if store.save({ try BackupIO.write(store.exportData(), to: url) }) {
                    status = "Exported \(url.lastPathComponent)"
                }
            }
        }
    }

    private func chooseBackup(replace: Bool) {
        let panel = NSOpenPanel()
        panel.title = replace ? "Choose a Backup to Restore" : "Choose a Backup to Merge"
        panel.allowedContentTypes = BackupIO.readableTypes
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.begin { response in
            MainActor.assumeIsolated {
                guard response == .OK, let url = panel.url else { return }
                if replace { pendingRestore = url } else { importBackup(url, replace: false) }
            }
        }
    }

    private func importBackup(_ url: URL, replace: Bool) {
        if store.save({
            let data = try Data(contentsOf: url)
            if replace { try BackupIO.recoveryBackup(store.exportData()) }
            try store.importData(data, replace: replace)
        }) {
            status = replace ? "Restored \(url.lastPathComponent)" : "Merged \(url.lastPathComponent)"
        }
    }
}
