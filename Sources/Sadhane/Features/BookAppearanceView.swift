import AppKit
import SwiftUI

struct BookPaper<Content: View>: View {
    var appearance: BookAppearance
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(.horizontal, 23)
            .padding(.vertical, 22)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .font(appearance.textFont())
            .lineSpacing(3)
            .foregroundStyle(appearance.ink.color)
            .environment(\.colorScheme, .light)
            .background(appearance.paper.color, in: RoundedRectangle(cornerRadius: 6))
            .background(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 8)
                    .fill(appearance.paper.color.opacity(0.8))
                    .padding(.horizontal, 3)
                    .offset(y: 4)
                    .shadow(color: .black.opacity(0.16), radius: 4, y: 3)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 16)
            .background {
                BookCover(appearance: appearance)
                    .shadow(color: .black.opacity(0.15), radius: 10, y: 5)
                    .accessibilityHidden(true)
            }
    }
}

struct BookSectionHeading: View {
    var heading: BookHeading
    var appearance: BookAppearance

    var body: some View {
        let marker = appearance.marker(for: heading)
        Text(heading.title)
            .font(appearance.textFont(.section))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .background(alignment: .bottom) {
                if appearance.highlightsEnabled ?? true, marker.enabled {
                    MarkerStroke()
                        .fill(marker.visibleColor)
                        .padding(.top, 4)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, -4)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct MarkerStroke: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        return Path { path in
            path.move(to: CGPoint(x: w * 0.014, y: h * 0.22))
            path.addQuadCurve(to: CGPoint(x: w * 0.99, y: h * 0.14),
                              control: CGPoint(x: w * 0.48, y: -h * 0.02))
            path.addQuadCurve(to: CGPoint(x: w * 0.97, y: h * 0.88),
                              control: CGPoint(x: w * 1.01, y: h * 0.56))
            path.addQuadCurve(to: CGPoint(x: w * 0.007, y: h * 0.96),
                              control: CGPoint(x: w * 0.49, y: h * 1.03))
            path.addQuadCurve(to: CGPoint(x: w * 0.014, y: h * 0.22),
                              control: CGPoint(x: -w * 0.011, y: h * 0.53))
            path.closeSubpath()
        }
    }
}

struct BookDisclosure<Content: View>: View {
    var heading: BookHeading
    var appearance: BookAppearance
    @Binding var isExpanded: Bool
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Button {
                isExpanded.toggle()
            } label: {
                HStack(spacing: 10) {
                    BookSectionHeading(heading: heading, appearance: appearance)
                    Spacer(minLength: 0)
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")

            if isExpanded { content }
        }
    }
}

struct BookSpreadLayout: Layout {
    private let gutter: CGFloat = 52
    private let minimumPageWidth: CGFloat = 280

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = max(proposal.width ?? 0, minimumPageWidth * 2 + gutter)
        let page = ProposedViewSize(width: (width - gutter) / 2, height: nil)
        let height = subviews.map { $0.sizeThatFits(page).height }.max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let width = (bounds.width - gutter) / 2
        for (column, page) in subviews.enumerated() {
            page.place(at: CGPoint(x: bounds.minX + CGFloat(column) * (width + gutter), y: bounds.minY),
                       anchor: .topLeading, proposal: ProposedViewSize(width: width, height: nil))
        }
    }
}

private struct BookCover: View {
    var appearance: BookAppearance

    var body: some View {
        Canvas { context, size in
            let bounds = CGRect(origin: .zero, size: size).insetBy(dx: 2, dy: 2)
            let cover = Path(roundedRect: bounds, cornerRadius: 14)
            let colors = [appearance.blue.color, appearance.teal.color, appearance.green.color, appearance.lime.color]
            context.fill(cover, with: .linearGradient(Gradient(colors: colors), startPoint: .zero,
                                                       endPoint: CGPoint(x: size.width, y: size.height)))

            var strokes = context
            strokes.clip(to: cover)
            for (index, color) in colors.enumerated() {
                let offset = CGFloat(index) * 3
                let width = size.width
                let height = size.height
                var line = Path()
                line.move(to: CGPoint(x: 4 + offset, y: height * 0.76))
                line.addCurve(to: CGPoint(x: 4 + offset, y: 8 + offset),
                              control1: CGPoint(x: 18 - offset, y: height * 0.51),
                              control2: CGPoint(x: -3 + offset, y: height * 0.20))
                line.addCurve(to: CGPoint(x: width - 6 - offset, y: 6 + offset),
                              control1: CGPoint(x: width * 0.25, y: 23 - offset),
                              control2: CGPoint(x: width * 0.77, y: 1 + offset))
                line.addCurve(to: CGPoint(x: width - 5 - offset, y: height - 5 - offset),
                              control1: CGPoint(x: width - 14 + offset, y: height * 0.35),
                              control2: CGPoint(x: width + 2 - offset, y: height * 0.68))
                line.addCurve(to: CGPoint(x: 4 + offset, y: height - 4 - offset),
                              control1: CGPoint(x: width * 0.78, y: height - 20 + offset),
                              control2: CGPoint(x: width * 0.32, y: height + offset))
                strokes.stroke(line, with: .color(color),
                               style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

struct BookAppearanceEditor: View {
    @Environment(LocalStore.self) private var store
    @State var appearance: BookAppearance
    @State private var markerID = BookHeading.tasks(.main).id

    var body: some View {
        EditSheet(title: "Book appearance", valid: (8...48).contains(appearance.fontSize)) {
            var preferences = store.preferences
            preferences.bookAppearance = appearance
            return store.put(preferences)
        } content: {
            Picker("Layout", selection: $appearance.layout) {
                ForEach(BookLayout.allCases) { Text($0.rawValue).tag($0) }
            }
            Toggle("Show dedicated journal tab", isOn: $appearance.longJournalPage)
            Section("Cover colors") {
                color("Blue", $appearance.blue)
                color("Teal", $appearance.teal)
                color("Green", $appearance.green)
                color("Lime", $appearance.lime)
                Button("Restore artwork colors") {
                    let defaults = BookAppearance()
                    appearance.blue = defaults.blue
                    appearance.teal = defaults.teal
                    appearance.green = defaults.green
                    appearance.lime = defaults.lime
                }
            }
            Section("Paper and type") {
                color("Paper", $appearance.paper)
                HStack {
                    Button("White paper") { appearance.paper = BookColor(0xFFFFFF) }
                    Button("Cream paper") { appearance.paper = BookAppearance().paper }
                }
                Picker("Font family", selection: $appearance.fontFamily) {
                    ForEach(Array(Set(NSFontManager.shared.availableFontFamilies + [appearance.fontFamily])).sorted(), id: \.self) {
                        Text($0).tag($0)
                    }
                }
                TextField("Body size (pt)", value: $appearance.fontSize, format: .number)
                color("Font color", $appearance.ink)
                Toggle("Show notebook lines", isOn: Binding(
                    get: { appearance.notebookLines ?? true }, set: { appearance.notebookLines = $0 }
                ))
            }
            Section("Section highlights") {
                Toggle("Show section highlights", isOn: Binding(
                    get: { appearance.highlightsEnabled ?? true }, set: { appearance.highlightsEnabled = $0 }
                ))
                Picker("Section", selection: $markerID) {
                    ForEach(headings) { heading in Text(heading.title).tag(heading.id) }
                }
                if let heading = headings.first(where: { $0.id == markerID }) {
                    markerSettings(for: heading)
                }
            }
        }
    }

    private var headings: [BookHeading] {
        let live = store.all(JournalPrompt.self).map { BookHeading.prompt(id: $0.id, title: $0.question) }
        let saved = store.all(JournalEntry.self).flatMap(\.answers)
            .map { BookHeading.prompt(id: $0.id, title: $0.prompt) }
        var seen = Set<String>()
        let prompts = (live + saved).filter { seen.insert($0.id).inserted }.sorted { $0.title < $1.title }
        return [.priorities] + PlannerSection.allCases.map(BookHeading.tasks) +
            [.inbox, .activities, .notes] + JournalSection.allCases.map(BookHeading.journal) + prompts
    }

    private func markerSettings(for heading: BookHeading) -> some View {
        let marker = Binding(
            get: { appearance.marker(for: heading) }, set: { appearance.setMarker($0, for: heading) }
        )
        return Group {
            Toggle("Highlight this section", isOn: marker.enabled)
            color("Highlight color", marker.color)
            Slider(value: marker.opacity, in: 0...1) {
                Text("Opacity")
            }
            LabeledContent("Preview") {
                BookSectionHeading(heading: heading, appearance: appearance)
            }
        }
    }

    private func color(_ title: String, _ binding: Binding<BookColor>) -> some View {
        ColorPicker(title, selection: Binding(
            get: { binding.wrappedValue.color },
            set: { binding.wrappedValue = BookColor($0) }
        ), supportsOpacity: false)
    }
}
