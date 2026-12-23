import AppKit
import SwiftUI

enum PlannerSection: String, Codable, CaseIterable, Identifiable {
    case main = "Main tasks"
    case morning = "Morning"
    case afternoon = "Afternoon"
    case evening = "Evening"
    case night = "Night"
    case remaining = "Remaining tasks"

    var id: Self { self }

    static func forTime(_ date: Date) -> Self {
        switch Calendar.current.component(.hour, from: date) {
        case 5..<12: .morning
        case 12..<17: .afternoon
        case 17..<21: .evening
        default: .night
        }
    }
}

struct TaskPlanState: Codable, Equatable {
    var day: Date?
    var start: Date?
    var due: Date?
    var plannedMinutes: Double
    var actualMinutes: Double
    var completedAt: Date?
    var section: PlannerSection?

    init(task: WorkTask, block: CalendarBlock?) {
        day = task.plannerDay
        start = block?.start
        due = task.due
        plannedMinutes = block.map { Double($0.minutes) } ?? task.estimatedMinutes
        actualMinutes = task.actualMinutes
        completedAt = task.completedAt
        section = task.plannerSection
    }

    var placement: Date? { start ?? day ?? due }
}

struct TaskPlanRevision: Codable, Equatable, Identifiable {
    var id = UUID()
    var recordedAt = Date.now
    var previous: TaskPlanState
}

enum BookLayout: String, Codable, CaseIterable, Identifiable {
    case spread = "Open book"
    case single = "Single page"
    var id: Self { self }
}

struct BookColor: Codable, Equatable {
    var rgb: UInt32

    var color: Color {
        Color(red: Double(rgb >> 16 & 255) / 255,
              green: Double(rgb >> 8 & 255) / 255,
              blue: Double(rgb & 255) / 255)
    }

    init(_ rgb: UInt32) { self.rgb = rgb }

    init(_ color: Color) {
        let color = NSColor(color).usingColorSpace(.sRGB) ?? .black
        func channel(_ value: CGFloat) -> UInt32 { UInt32((min(1, max(0, value)) * 255).rounded()) }
        let red = channel(color.redComponent)
        let green = channel(color.greenComponent)
        let blue = channel(color.blueComponent)
        rgb = red << 16 | green << 8 | blue
    }
}

enum BookTextRole {
    case title, section, body

    func size(relativeTo bodySize: Double) -> CGFloat {
        switch self {
        case .title: CGFloat(bodySize * 2)
        case .section: CGFloat(bodySize * 14 / 12)
        case .body: CGFloat(bodySize)
        }
    }
}

struct BookMarkerStyle: Codable, Equatable {
    var color: BookColor
    var opacity = 0.78
    var enabled = true

    var visibleColor: Color { color.color.opacity(min(1, max(0, opacity))) }
}

struct BookHeading: Identifiable {
    var id: String
    var title: String
    var color: BookColor

    var defaultMarker: BookMarkerStyle { BookMarkerStyle(color: color) }

    static let priorities = Self(id: "planner.priorities", title: "Main priorities", color: BookColor(0xFBE59A))
    static let inbox = Self(id: "planner.inbox", title: "Unscheduled inbox", color: BookColor(0xD7E9F1))
    static let activities = Self(id: "planner.activities", title: "Scheduled activities", color: BookColor(0xD0E4C7))
    static let notes = Self(id: "planner.notes", title: "Daily notes", color: BookColor(0xBDE7DF))

    static func tasks(_ section: PlannerSection) -> Self {
        let pastel: UInt32
        switch section {
        case .main: pastel = 0xFFF0A8
        case .morning: pastel = 0xFFD9C0
        case .afternoon: pastel = 0xD4EDC3
        case .evening: pastel = 0xCBE5FA
        case .night: pastel = 0xE5D6FA
        case .remaining: pastel = 0xF8CFE1
        }
        return Self(id: "planner.tasks.\(section.rawValue)", title: section.rawValue, color: BookColor(pastel))
    }

    static func journal(_ section: JournalSection) -> Self {
        let pastel: UInt32
        switch section {
        case .intentions: pastel = 0xFFF0A8
        case .notes: pastel = 0xBDE7DF
        case .gratitude: pastel = 0xFFD9C0
        case .mood: pastel = 0xE5D6FA
        case .accomplishments: pastel = 0xD4EDC3
        case .challenges: pastel = 0xF8CFE1
        case .lessons: pastel = 0xFBE59A
        case .reflection: pastel = 0xCBE5FA
        case .weekly: pastel = 0xD7E9F1
        case .monthly: pastel = 0xE7DCF2
        }
        return Self(id: "journal.\(section.rawValue)", title: section.rawValue, color: BookColor(pastel))
    }

    static func prompt(id: UUID, title: String) -> Self {
        Self(id: "journal.prompt.\(id.uuidString)", title: title, color: BookColor(0xD9EBDA))
    }
}

struct BookAppearance: Codable, Equatable {
    static let comicSansFamily = "Comic Sans MS"

    var layout: BookLayout = .spread
    var paper = BookColor(0xFFF9ED)
    var ink = BookColor(0x26322F)
    var blue = BookColor(0x2060AA)
    var teal = BookColor(0x54AE99)
    var green = BookColor(0x7EBB84)
    var lime = BookColor(0xC3ED78)
    var fontFamily = Self.comicSansFamily
    var fontSize: Double = 12
    var longJournalPage = true
    var highlightsEnabled: Bool?
    var sectionMarkers: [String: BookMarkerStyle]?
    var notebookLines: Bool?

    func marker(for heading: BookHeading) -> BookMarkerStyle {
        sectionMarkers?[heading.id] ?? heading.defaultMarker
    }

    mutating func setMarker(_ marker: BookMarkerStyle, for heading: BookHeading) {
        var markers = sectionMarkers ?? [:]
        markers[heading.id] = marker
        sectionMarkers = markers
    }

    @MainActor
    func nativeFont(_ role: BookTextRole = .body) -> NSFont {
        let size = role.size(relativeTo: fontSize)
        let bold = role != .body
        let weight: NSFont.Weight = bold ? .bold : .regular
        if fontFamily == Self.comicSansFamily,
           let font = NSFont(name: bold ? "ComicSansMS-Bold" : "ComicSansMS", size: size) {
            return font
        }
        let manager = NSFontManager.shared
        let traits: NSFontTraitMask = bold ? .boldFontMask : []
        if let font = manager.font(withFamily: fontFamily, traits: traits, weight: bold ? 9 : 5, size: size) {
            return font
        }
        if let font = NSFont(name: fontFamily, size: size) {
            return bold ? manager.convert(font, toHaveTrait: .boldFontMask) : font
        }
        return .systemFont(ofSize: size, weight: weight)
    }

    @MainActor
    func textFont(_ role: BookTextRole = .body) -> Font {
        let font = nativeFont(role)
        return .custom(font.fontName, fixedSize: font.pointSize)
    }
}
