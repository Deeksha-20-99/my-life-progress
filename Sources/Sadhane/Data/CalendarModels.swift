import Foundation
import SwiftUI

enum CalendarScale: String, Codable, CaseIterable, Identifiable {
    case day = "Day", week = "Week", month = "Month", year = "Year"
    var id: Self { self }

    var component: Calendar.Component {
        switch self {
        case .day: .day
        case .week: .weekOfYear
        case .month: .month
        case .year: .year
        }
    }

    func interval(around date: Date) -> DateInterval {
        Calendar.current.dateInterval(of: component, for: date) ??
            DateInterval(start: date.day, end: date.day.adding(.day, 1))
    }
}

enum RepeatRule: String, Codable, CaseIterable, Identifiable {
    case never = "Never", daily = "Daily", weekly = "Weekly", monthly = "Monthly", yearly = "Yearly"
    var id: Self { self }

    func occurs(start: Date, on date: Date, calendar: Calendar = .current) -> Bool {
        guard calendar.startOfDay(for: start) <= calendar.startOfDay(for: date) else { return false }
        let from = calendar.dateComponents([.month, .day, .weekday], from: start)
        let to = calendar.dateComponents([.month, .day, .weekday], from: date)
        switch self {
        case .never: return calendar.isDate(start, inSameDayAs: date)
        case .daily: return true
        case .weekly: return from.weekday == to.weekday
        case .monthly: return from.day == to.day
        case .yearly: return from.month == to.month && from.day == to.day
        }
    }

    func next(after date: Date) -> Date? {
        switch self {
        case .never: nil
        case .daily: date.adding(.day, 1)
        case .weekly: date.adding(.day, 7)
        case .monthly: date.adding(.month, 1)
        case .yearly: date.adding(.year, 1)
        }
    }
}

enum ActivityCategory: String, Codable, CaseIterable, Identifiable {
    case personal = "Personal", work = "Work", study = "Study", health = "Health"
    case meal = "Meal", rest = "Rest", deadline = "Deadline"
    var id: Self { self }

    var tint: Color {
        switch self {
        case .personal: .pine
        case .work: .blue
        case .study: .purple
        case .health: .teal
        case .meal: .orange
        case .rest: .indigo
        case .deadline: .red
        }
    }
}

struct CalendarBlock: PlannerRecord {
    static let kind = "calendar-block"
    var id = UUID()
    var title = ""
    var start = Date.now
    var minutes = 60
    var category: ActivityCategory = .personal
    var customCategory = ""
    var recurrence: RepeatRule = .never
    var repeatThrough: Date?
    var notes = ""
    var completed = false
    var seriesID: UUID?
    var originalDay: Date?
    var cancelled = false

    var isValidRecord: Bool { (1...1440).contains(minutes) }

    var categoryName: String { customCategory.trimmed.isEmpty ? category.rawValue : customCategory }
}

struct CalendarOccurrence: Identifiable {
    var block: CalendarBlock
    var start: Date
    var id: String { "\(block.id.uuidString):\(start.timeIntervalSinceReferenceDate)" }
    var end: Date { start.addingTimeInterval(Double(block.minutes) * 60) }

    func editable(day: Date? = nil) -> CalendarBlock {
        var copy = block
        if block.recurrence != .never {
            copy.id = UUID()
            copy.seriesID = block.id
            copy.originalDay = start.day
            copy.recurrence = .never
            copy.repeatThrough = nil
        }
        copy.start = day.map { start.movingTime(to: $0) } ?? start
        return copy
    }
}

struct PlanningNote: PlannerRecord {
    static let kind = "planning-note"
    var id = UUID()
    var date: Date
    var weekly = false
    var goals = ""
    var priorities = ""
    var notes = ""
    var notesFormatting: Data?
}

extension Date {
    func movingTime(to date: Date) -> Date {
        let calendar = Calendar.current
        let time = calendar.dateComponents([.hour, .minute, .second], from: self)
        return calendar.date(
            bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: time.second ?? 0, of: date.day
        ) ?? date.day
    }

    func atHour(_ hour: Int) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day
    }
}

extension DateInterval {
    func includes(_ date: Date) -> Bool { date >= start && date < end }

    var days: [Date] {
        var result: [Date] = []
        var date = start.day
        while date < end {
            result.append(date)
            let next = date.adding(.day, 1)
            guard next > date else { break }
            date = next
        }
        return result
    }
}

@MainActor
extension LocalStore {
    func occurrences(in interval: DateInterval) -> [CalendarOccurrence] {
        calendarOccurrences(all(CalendarBlock.self), in: interval)
    }

    func planningNote(for date: Date, weekly: Bool) -> PlanningNote {
        let start = weekly ? CalendarScale.week.interval(around: date).start : date.day
        return all(PlanningNote.self).first { $0.weekly == weekly && $0.date.sameDay(as: start) }
            ?? PlanningNote(date: start, weekly: weekly)
    }

    func cancel(_ occurrence: CalendarOccurrence) {
        if occurrence.block.recurrence == .never && occurrence.block.seriesID == nil {
            remove(occurrence.block)
        } else {
            var copy = occurrence.editable()
            copy.cancelled = true
            put(copy)
        }
    }
}

func calendarOccurrences(_ blocks: [CalendarBlock], in interval: DateInterval) -> [CalendarOccurrence] {
    struct ExceptionKey: Hashable {
        var seriesID: UUID
        var day: Date
    }
    let exceptions = Set(blocks.compactMap { block -> ExceptionKey? in
        guard let id = block.seriesID, let day = block.originalDay else { return nil }
        return ExceptionKey(seriesID: id, day: day.day)
    })
    let days = interval.days
    return blocks.filter { !$0.cancelled }.flatMap { block -> [CalendarOccurrence] in
        if block.recurrence == .never {
            return interval.includes(block.start) ? [CalendarOccurrence(block: block, start: block.start)] : []
        }
        return days.compactMap { day in
            guard block.repeatThrough.map({ day <= $0.day }) ?? true,
                  block.recurrence.occurs(start: block.start, on: day),
                  !exceptions.contains(ExceptionKey(seriesID: block.id, day: day)) else { return nil }
            let start = block.start.movingTime(to: day)
            return interval.includes(start) ? CalendarOccurrence(block: block, start: start) : nil
        }
    }.sorted { ($0.start, $0.block.title, $0.id) < ($1.start, $1.block.title, $1.id) }
}
