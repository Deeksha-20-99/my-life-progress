import AppKit
import SwiftUI

extension LocalStore {
    var nutritionAppearance: BookAppearance {
        preferences.nutritionAppearance ?? BookAppearance(paper: BookColor(0xFFFCF5))
    }
}

struct WellnessPage<Header: View, Content: View>: View {
    var title: String
    var appearance: BookAppearance
    @ViewBuilder var header: Header
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                ViewThatFits(in: .horizontal) {
                    HStack { pageTitle; Spacer(); header }
                    VStack(alignment: .leading, spacing: 10) { pageTitle; header }
                }
                content
            }
            .font(appearance.textFont())
            .foregroundStyle(appearance.ink.color)
            .padding(.horizontal, 26)
            .padding(.vertical, 22)
            .frame(maxWidth: 1060)
            .frame(maxWidth: .infinity)
            .environment(\.colorScheme, appearance.paper.isDark ? .dark : .light)
        }
        .background(appearance.paper.color)
    }

    private var pageTitle: some View {
        Text(title).font(appearance.textFont(.title)).accessibilityAddTraits(.isHeader)
    }
}

extension BookColor {
    fileprivate var isDark: Bool {
        Double(rgb >> 16 & 255) * 0.2126 + Double(rgb >> 8 & 255) * 0.7152
            + Double(rgb & 255) * 0.0722 < 115
    }
}

struct WellnessSection<Content: View>: View {
    var heading: BookHeading
    var appearance: BookAppearance
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            BookSectionHeading(heading: heading, appearance: appearance)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct WellnessDatePicker: View {
    @Binding var date: Date

    var body: some View {
        HStack {
            Button("Previous day", systemImage: "chevron.left") { date = date.adding(.day, -1) }
                .labelStyle(.iconOnly)
            DatePicker("Selected date", selection: $date, displayedComponents: .date).labelsHidden()
            Button("Next day", systemImage: "chevron.right") { date = date.adding(.day, 1) }
                .labelStyle(.iconOnly)
            Button("Today") { date = .now }
        }
        .font(.body)
    }
}

struct WellnessAppearanceFields: View {
    @Binding var appearance: BookAppearance
    var headings: [BookHeading]

    var body: some View {
        ColorPicker("Background", selection: color(\.paper), supportsOpacity: false)
        ColorPicker("Text color", selection: color(\.ink), supportsOpacity: false)
        Picker("Font family", selection: $appearance.fontFamily) {
            ForEach(Array(Set(NSFontManager.shared.availableFontFamilies + [appearance.fontFamily])).sorted(), id: \.self) {
                Text($0).tag($0)
            }
        }
        Stepper("Body text size \(number(appearance.fontSize)) pt", value: $appearance.fontSize, in: 9...28)
        Toggle("Show section highlights", isOn: Binding(
            get: { appearance.highlightsEnabled ?? true }, set: { appearance.highlightsEnabled = $0 }
        ))
        ForEach(headings) { heading in
            DisclosureGroup(heading.title) {
                ColorPicker("Highlight color", selection: Binding(
                    get: { appearance.marker(for: heading).color.color },
                    set: { color in update(heading) { $0.color = BookColor(color) } }
                ), supportsOpacity: false)
                Toggle("Highlight section", isOn: Binding(
                    get: { appearance.marker(for: heading).enabled },
                    set: { enabled in update(heading) { $0.enabled = enabled } }
                ))
                Slider(value: Binding(get: { appearance.marker(for: heading).opacity },
                                      set: { opacity in update(heading) { $0.opacity = opacity } }), in: 0...1) {
                    Text("Highlight opacity")
                }
            }
        }
    }

    private func color(_ path: WritableKeyPath<BookAppearance, BookColor>) -> Binding<Color> {
        Binding(get: { appearance[keyPath: path].color }, set: { appearance[keyPath: path] = BookColor($0) })
    }

    private func update(_ heading: BookHeading, _ edit: (inout BookMarkerStyle) -> Void) {
        var marker = appearance.marker(for: heading)
        edit(&marker)
        appearance.setMarker(marker, for: heading)
    }
}
