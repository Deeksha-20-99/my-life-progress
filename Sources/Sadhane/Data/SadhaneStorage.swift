import AppKit
import Foundation
import SQLite3

enum SadhaneStorage {
    static let backupExtension = "sadhane"
    static let backupTypeIdentifier = "local.sadhane.backup"

    // Only used to find data and backups from earlier releases.
    static let legacyBackupExtension = "lifeprogress"
    static let legacyDirectoryName = "LifeProgress"
    private static let legacyBundleIdentifier = "local.lifeprogress.planner"

    static func directory(in support: URL = .applicationSupportDirectory) -> URL {
        support.appending(path: "Sadhane", directoryHint: .isDirectory)
    }

    @MainActor
    static func prepareStore(in support: URL, verify: (URL) throws -> Void) throws -> URL {
        let manager = FileManager.default
        let directory = directory(in: support)
        let destination = directory.appending(path: "Planner.store")
        if manager.fileExists(atPath: destination.path) { return destination }

        try manager.createDirectory(at: directory, withIntermediateDirectories: true,
                                    attributes: [.posixPermissions: 0o700])
        let legacy = support.appending(path: legacyDirectoryName, directoryHint: .isDirectory)
            .appending(path: "Planner.store")
        guard manager.fileExists(atPath: legacy.path) else { return destination }
        if support.standardizedFileURL == URL.applicationSupportDirectory.standardizedFileURL,
           !NSRunningApplication.runningApplications(withBundleIdentifier: legacyBundleIdentifier).isEmpty {
            throw MigrationError.previousVersionRunning
        }

        let stagingDirectory = directory.appending(path: ".migration-\(UUID().uuidString)", directoryHint: .isDirectory)
        try manager.createDirectory(at: stagingDirectory, withIntermediateDirectories: false,
                                    attributes: [.posixPermissions: 0o700])
        defer { try? manager.removeItem(at: stagingDirectory) }
        let staging = stagingDirectory.appending(path: "Planner.store")
        try copyDatabase(from: legacy, to: staging)
        try verify(staging)
        try finishStaging(staging)
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: staging.path)

        // Publish the verified snapshot atomically. A concurrent launch must never replace it.
        if link(staging.path, destination.path) != 0 {
            let failure = errno
            guard failure == EEXIST, manager.fileExists(atPath: destination.path) else {
                throw POSIXError(POSIXErrorCode(rawValue: failure) ?? .EIO)
            }
        }
        return destination
    }

    private static func copyDatabase(from source: URL, to destination: URL) throws {
        let original = try openDatabase(source, flags: SQLITE_OPEN_READONLY)
        defer { sqlite3_close(original) }
        let copy = try openDatabase(destination, flags: SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE)
        defer { sqlite3_close(copy) }
        guard let snapshot = sqlite3_backup_init(copy, "main", original, "main") else {
            throw MigrationError.database(String(cString: sqlite3_errmsg(copy)))
        }
        let result = sqlite3_backup_step(snapshot, -1)
        let finish = sqlite3_backup_finish(snapshot)
        guard result == SQLITE_DONE, finish == SQLITE_OK else {
            let code = result == SQLITE_DONE ? finish : result
            throw MigrationError.database(String(cString: sqlite3_errstr(code)))
        }
    }

    private static func finishStaging(_ url: URL) throws {
        let database = try openDatabase(url, flags: SQLITE_OPEN_READWRITE)
        defer { sqlite3_close(database) }
        var statement: OpaquePointer?
        let result = sqlite3_prepare_v2(database, "PRAGMA journal_mode=DELETE", -1, &statement, nil)
        defer { sqlite3_finalize(statement) }
        guard result == SQLITE_OK, let statement, sqlite3_step(statement) == SQLITE_ROW,
              let mode = sqlite3_column_text(statement, 0), String(cString: mode) == "delete",
              sqlite3_step(statement) == SQLITE_DONE else {
            throw MigrationError.database("Couldn’t finish saving the copied database.")
        }
    }

    private static func openDatabase(_ url: URL, flags: Int32) throws -> OpaquePointer {
        var database: OpaquePointer?
        let result = sqlite3_open_v2(url.path, &database, flags, nil)
        guard result == SQLITE_OK, let database else {
            if let database { sqlite3_close(database) }
            throw MigrationError.database(String(cString: sqlite3_errstr(result)))
        }
        sqlite3_busy_timeout(database, 5000)
        return database
    }

    private enum MigrationError: LocalizedError {
        case previousVersionRunning
        case database(String)

        var errorDescription: String? {
            switch self {
            case .previousVersionRunning: "Quit the previous version of Sadhane, then reopen this version to transfer your data."
            case .database(let message): "Sadhane couldn’t copy the previous database. \(message)"
            }
        }
    }
}
