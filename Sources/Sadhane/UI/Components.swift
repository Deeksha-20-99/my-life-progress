import AppKit
import SwiftUI

extension Color {
    static let pine = Color(light: 0x23664F, dark: 0x7BC9AA)
    static let paper = Color(light: 0xF6F7F3, dark: 0x171C1A)
    static let panel = Color(light: 0xFFFFFF, dark: 0x222926)
    static let rule = Color(light: 0xDEE6DE, dark: 0x39463F)

    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(
                srgbRed: Double(hex >> 16 & 255) / 255,
                green: Double(hex >> 8 & 255) / 255,
                blue: Double(hex & 255) / 255,
                alpha: 1
            )
        })
    }
}

struct ModulePage<Content: View>: View {
    var title: String
    var subtitle: String
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.system(size: 40, weight: .regular, design: .serif))
                        .accessibilityAddTraits(.isHeader)
                    Text(subtitle).foregroundStyle(.secondary)
                }
                content
            }
            .frame(maxWidth: 1280, alignment: .leading)
            .padding(30)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .background(Color.paper)
    }
}

struct Surface<Content: View>: View {
    var title: String
    var icon: String
    var tint: Color = .pine
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: icon).font(.headline).foregroundStyle(tint)
                .accessibilityAddTraits(.isHeader)
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Color.panel, in: RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Color.rule, lineWidth: 1) }
    }
}

struct EmptyLine: View {
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 6)
    }
}

struct EditSheet<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    var title: String
    var valid = true
    var save: () -> Bool
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            ScrollView {
                Form { content }.formStyle(.grouped)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { if save() { dismiss() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(!valid)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 580, height: 500)
    }
}

struct DeleteButton: View {
    var title: String
    var action: () -> Void
    @State private var confirming = false

    var body: some View {
        Button("Delete", systemImage: "trash") { confirming = true }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("Delete \(title)")
            .confirmationDialog("Delete \(title)?", isPresented: $confirming) {
                Button("Delete", role: .destructive, action: action)
            }
    }
}

struct NotesField: View {
    var title: String
    @Binding var text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
            TextEditor(text: $text)
                .font(.body)
                .frame(minHeight: 76)
                .accessibilityLabel(title)
        }
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    func matches(_ query: String) -> Bool { query.trimmed.isEmpty || localizedStandardContains(query.trimmed) }
}

extension Date {
    var day: Date { Calendar.current.startOfDay(for: self) }

    func adding(_ component: Calendar.Component, _ count: Int) -> Date {
        Calendar.current.date(byAdding: component, value: count, to: self) ?? self
    }

    func sameDay(as other: Date) -> Bool { Calendar.current.isDate(self, inSameDayAs: other) }
}

func number(_ value: Double, digits: Int = 1) -> String {
    value.formatted(.number.precision(.fractionLength(0...digits)))
}

struct OptionalDateField: View {
    var title: String
    @Binding var date: Date?
    var includesTime = false

    var body: some View {
        Toggle(title, isOn: Binding(
            get: { date != nil }, set: { date = $0 ? .now : nil }
        ))
        if date != nil {
            DatePicker(title, selection: Binding(get: { date ?? .now }, set: { date = $0 }),
                       displayedComponents: includesTime ? [.date, .hourAndMinute] : .date)
        }
    }
}
