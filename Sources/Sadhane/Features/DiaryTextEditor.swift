import AppKit
import SwiftUI

struct DiaryTextEditor: View {
    @Environment(DiaryFormattingSession.self) private var session
    var title: String
    @Binding var text: String
    @Binding var formatting: Data?
    var appearance: BookAppearance
    var minimumHeight: CGFloat = 46
    var expanded = false
    var document: Binding<RecipeText>?

    var body: some View {
        GrowingDiaryTextView(text: document.map { $0.text } ?? $text,
                            formatting: document.map { $0.formatting } ?? $formatting, appearance: appearance,
                            accessibilityTitle: title, minimumHeight: minimumHeight, session: session,
                            expanded: expanded, document: document)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct DiaryFormattingToolbar: View {
    var session: DiaryFormattingSession
    var expanded = false
    @State private var link = ""
    @State private var equation = ""
    @State private var showingFormat = false
    @State private var family = BookAppearance.comicSansFamily
    @State private var ink = Color.primary
    @State private var highlight = BookColor(0xFFF0A8).color
    @State private var size = 12.0

    var body: some View {
        Button("Text formatting", systemImage: "textformat") {
            refreshControls()
            showingFormat.toggle()
        }
        .disabled(session.activeTitle == nil)
        .help(session.activeTitle.map { "Format \($0)" } ?? "Select a writing area to format")
        .popover(isPresented: $showingFormat, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 12) {
                Text(session.activeTitle ?? "Select a writing area").font(.headline)
                Picker("Font family", selection: Binding(
                    get: { family }, set: { family = $0; session.renameFont($0) }
                )) {
                    ForEach(Array(Set(NSFontManager.shared.availableFontFamilies + [family])).sorted(), id: \.self) {
                        Text($0).tag($0)
                    }
                }
                HStack {
                    TextField("Font size", value: $size, format: .number)
                        .frame(width: 100)
                        .onSubmit { session.resizeFont(size) }
                    Button("Apply size") { session.resizeFont(size) }.disabled(!(6...96).contains(size))
                    if expanded {
                        Button("Smaller", systemImage: "minus") { size = max(6, size - 1); session.resizeFont(size) }
                        Button("Larger", systemImage: "plus") { size = min(96, size + 1); session.resizeFont(size) }
                    }
                }
                HStack {
                    Button("Bold", systemImage: "bold") { session.toggle(.boldFontMask) }
                    Button("Italic", systemImage: "italic") { session.toggle(.italicFontMask) }
                    Button("Underline", systemImage: "underline") { session.toggleUnderline() }
                    if expanded {
                        Button("Strikethrough", systemImage: "strikethrough") { session.toggleStrikethrough() }
                    }
                }
                .labelStyle(.iconOnly)
                ColorPicker("Text color", selection: Binding(
                    get: { ink }, set: { ink = $0; session.applyColor($0, to: .foregroundColor) }
                ), supportsOpacity: false)
                ColorPicker("Text highlight color", selection: $highlight, supportsOpacity: false)
                HStack {
                    Button("Highlight text") { session.applyColor(highlight, to: .backgroundColor) }
                    Button("Clear highlight") { session.applyColor(nil, to: .backgroundColor) }
                }
                if expanded { documentTools }
            }
            .disabled(session.activeTitle == nil)
            .padding(16)
            .frame(width: 320)
        }
        .onChange(of: session.activeID) { _, id in
            if id == nil { showingFormat = false }
            else if showingFormat { refreshControls() }
        }
    }

    private var documentTools: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Button("Align left", systemImage: "text.alignleft") { session.align(.left) }
                Button("Center", systemImage: "text.aligncenter") { session.align(.center) }
                Button("Align right", systemImage: "text.alignright") { session.align(.right) }
                Button("Undo", systemImage: "arrow.uturn.backward") { session.undo() }
                Button("Redo", systemImage: "arrow.uturn.forward") { session.redo() }
            }.labelStyle(.iconOnly)
            HStack {
                Button("Bullets") { session.list(.disc) }
                Button("Numbered") { session.list(.decimal) }
                Button("Table") { session.insertTable() }
                Button("Attach", systemImage: "paperclip") { session.attachFile() }
            }
            HStack {
                TextField("Link URL", text: $link)
                Button("Link selection") { session.link(link) }
            }
            HStack {
                TextField("Equation", text: $equation)
                Button("Insert") { session.insert(equation); equation = "" }
            }
        }
    }

    private func refreshControls() {
        let attributes = session.currentAttributes
        if let font = attributes[.font] as? NSFont {
            family = font.familyName ?? font.fontName
            size = font.pointSize
        }
        ink = (attributes[.foregroundColor] as? NSColor).map { Color(nsColor: $0) } ?? .primary
        highlight = (attributes[.backgroundColor] as? NSColor).map { Color(nsColor: $0) } ?? BookColor(0xFFF0A8).color
    }
}

@MainActor @Observable
final class DiaryFormattingSession {
    private(set) var activeTitle: String?
    private(set) var activeID: ObjectIdentifier?
    @ObservationIgnored private weak var view: NSTextView?

    func select(_ editor: NSTextView, titled title: String) {
        view = editor
        activeID = ObjectIdentifier(editor)
        activeTitle = title
    }

    func clear(editor id: ObjectIdentifier? = nil) {
        guard id == nil || activeID == id else { return }
        view = nil
        activeID = nil
        activeTitle = nil
    }

    var currentAttributes: [NSAttributedString.Key: Any] {
        guard let view else { return [:] }
        let selection = view.selectedRange()
        if selection.length > 0, let storage = view.textStorage, selection.location < storage.length {
            return storage.attributes(at: selection.location, effectiveRange: nil)
        }
        return view.typingAttributes
    }

    func renameFont(_ family: String) {
        changeFonts { font in NSFontManager.shared.convert(font, toFamily: family) }
    }

    func resizeFont(_ size: Double) {
        guard (6...96).contains(size) else { return }
        changeFonts { font in NSFontManager.shared.convert(font, toSize: size) }
    }

    func toggle(_ trait: NSFontTraitMask) {
        let manager = NSFontManager.shared
        let selectedFont = currentAttributes[.font] as? NSFont
        let remove = selectedFont.map { manager.traits(of: $0).contains(trait) } ?? false
        changeFonts { font in
            remove ? manager.convert(font, toNotHaveTrait: trait) : manager.convert(font, toHaveTrait: trait)
        }
    }

    func toggleUnderline() {
        let current = currentAttributes[.underlineStyle] as? Int ?? 0
        apply(current == 0 ? NSUnderlineStyle.single.rawValue : nil, to: .underlineStyle)
    }

    func toggleStrikethrough() {
        let current = currentAttributes[.strikethroughStyle] as? Int ?? 0
        apply(current == 0 ? NSUnderlineStyle.single.rawValue : nil, to: .strikethroughStyle)
    }

    func undo() { view?.undoManager?.undo() }
    func redo() { view?.undoManager?.redo() }

    func align(_ alignment: NSTextAlignment) {
        changeParagraph { $0.alignment = alignment }
    }

    func list(_ marker: NSTextList.MarkerFormat) {
        guard let view, let storage = view.textStorage else { return }
        let numbered = marker == .decimal
        let selection = view.selectedRange()
        let list = NSTextList(markerFormat: marker, options: 0)
        if selection.length == 0 && storage.length == 0 {
            changeParagraph { $0.textLists = [list] }
            insert(numbered ? "1. " : "• ")
            return
        }
        let source = storage.string as NSString
        let range = source.paragraphRange(for: selection)
        let result = NSMutableAttributedString()
        var offset = range.location
        var number = 1
        while offset < NSMaxRange(range) {
            let paragraph = source.paragraphRange(for: NSRange(location: offset, length: 0))
            let text = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: paragraph))
            var attributes = text.attributes(at: 0, effectiveRange: nil)
            let style = (attributes[.paragraphStyle] as? NSParagraphStyle)?.mutableCopy()
                as? NSMutableParagraphStyle ?? NSMutableParagraphStyle()
            style.textLists = [list]
            attributes[.paragraphStyle] = style
            text.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: text.length))
            result.append(NSAttributedString(string: numbered ? "\(number). " : "• ", attributes: attributes))
            result.append(text)
            offset = NSMaxRange(paragraph)
            number += 1
        }
        if result.length == 0 {
            changeParagraph { $0.textLists = [list] }
            insert(numbered ? "1. " : "• ")
        } else {
            view.setSelectedRange(range)
            replaceSelection(result)
        }
    }

    func insertTable() {
        guard let view else { return }
        let table = NSTextTable()
        table.numberOfColumns = 2
        let text = NSMutableAttributedString(string: "\n")
        for row in 0..<2 {
            for column in 0..<2 {
                let block = NSTextTableBlock(table: table, startingRow: row, rowSpan: 1,
                                             startingColumn: column, columnSpan: 1)
                block.setWidth(1, type: .absoluteValueType, for: .border)
                for edge in [NSRectEdge.minX, .minY, .maxX, .maxY] { block.setBorderColor(.separatorColor, for: edge) }
                let paragraph = NSMutableParagraphStyle()
                paragraph.textBlocks = [block]
                var attributes = view.typingAttributes
                attributes[.paragraphStyle] = paragraph
                text.append(NSAttributedString(string: " \n", attributes: attributes))
            }
        }
        text.append(NSAttributedString(string: "\n"))
        replaceSelection(text)
    }

    func link(_ string: String) {
        guard let url = URL(string: string.trimmed), let scheme = url.scheme,
              ["https", "http", "mailto"].contains(scheme.lowercased()) else { return }
        if let view, view.selectedRange().length == 0 {
            var attributes = view.typingAttributes
            attributes[.link] = url
            replaceSelection(NSAttributedString(string: url.absoluteString, attributes: attributes))
        } else { apply(url, to: .link) }
    }

    func insert(_ string: String) {
        guard let view, !string.isEmpty else { return }
        replaceSelection(NSAttributedString(string: string, attributes: view.typingAttributes))
    }

    func attachFile() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url,
              let contents = try? Data(contentsOf: url) else { return }
        let wrapper = FileWrapper(regularFileWithContents: contents)
        wrapper.preferredFilename = url.lastPathComponent
        replaceSelection(NSAttributedString(attachment: NSTextAttachment(fileWrapper: wrapper)))
    }

    private func replaceSelection(_ value: NSAttributedString) {
        guard let view else { return }
        let start = view.selectedRange().location
        modifySelection(in: view) { $0.replaceCharacters(in: $1, with: value) }
        view.setSelectedRange(NSRange(location: start + value.length, length: 0))
    }

    private func changeParagraph(_ change: (NSMutableParagraphStyle) -> Void) {
        guard let view else { return }
        let paragraph = (currentAttributes[.paragraphStyle] as? NSParagraphStyle)?.mutableCopy()
            as? NSMutableParagraphStyle ?? NSMutableParagraphStyle()
        change(paragraph)
        if view.selectedRange().length == 0 { view.typingAttributes[.paragraphStyle] = paragraph }
        else { apply(paragraph, to: .paragraphStyle) }
    }

    func applyColor(_ color: Color?, to key: NSAttributedString.Key) {
        apply(color.map { NSColor($0) }, to: key)
    }

    private func apply(_ value: Any?, to key: NSAttributedString.Key) {
        guard let view else { return }
        let selection = view.selectedRange()
        if selection.length == 0 {
            view.typingAttributes[key] = value
        } else {
            modifySelection(in: view) { storage, range in
                if let value { storage.addAttribute(key, value: value, range: range) }
                else { storage.removeAttribute(key, range: range) }
            }
        }
    }

    private func changeFonts(_ transform: (NSFont) -> NSFont) {
        guard let view else { return }
        let fallback = view.typingAttributes[.font] as? NSFont ?? .systemFont(ofSize: 12)
        if view.selectedRange().length == 0 {
            view.typingAttributes[.font] = transform(fallback)
        } else {
            modifySelection(in: view) { storage, selection in
                var runs: [(NSFont, NSRange)] = []
                storage.enumerateAttribute(.font, in: selection) { value, range, _ in
                    runs.append((transform(value as? NSFont ?? fallback), range))
                }
                for (font, range) in runs { storage.addAttribute(.font, value: font, range: range) }
            }
        }
    }

    private func modifySelection(in view: NSTextView, _ change: (NSTextStorage, NSRange) -> Void) {
        let selection = view.selectedRange()
        guard let storage = view.textStorage, selection.location != NSNotFound,
              NSMaxRange(selection) <= storage.length,
              view.shouldChangeText(in: selection, replacementString: nil) else { return }
        storage.beginEditing()
        change(storage, selection)
        storage.endEditing()
        view.didChangeText()
    }
}

private final class NotebookTextView: NSTextView {
    var onActivate: (() -> Void)?
    var ruled = true
    var ruleColor = NSColor.gray
    var ruleSpacing: CGFloat = 19

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        onActivate?()
        return true
    }

    override func draw(_ dirtyRect: NSRect) {
        if ruled { drawWritingLines(in: dirtyRect) }
        super.draw(dirtyRect)
    }

    private func drawWritingLines(in dirtyRect: NSRect) {
        guard let manager = layoutManager, let container = textContainer else { return }
        let origin = textContainerOrigin
        let line = NSBezierPath()
        line.lineWidth = 0.5
        func addLine(at y: CGFloat) {
            guard dirtyRect.minY - 1 <= y, y <= dirtyRect.maxY + 1 else { return }
            line.move(to: NSPoint(x: origin.x, y: y))
            line.line(to: NSPoint(x: bounds.maxX - textContainerInset.width, y: y))
        }

        let visible = dirtyRect.offsetBy(dx: -origin.x, dy: -origin.y).insetBy(dx: 0, dy: -2)
        let glyphs = manager.glyphRange(forBoundingRect: visible, in: container)
        manager.enumerateLineFragments(forGlyphRange: glyphs) { _, used, _, _, _ in
            addLine(at: origin.y + used.maxY + 1)
        }
        let lastLine = origin.y + manager.usedRect(for: container).maxY + 1
        let blankStart = max(lastLine, origin.y) + ruleSpacing
        let skipped = max(0, floor((dirtyRect.minY - blankStart) / ruleSpacing))
        let firstVisibleBlank = blankStart + skipped * ruleSpacing
        for y in stride(from: firstVisibleBlank, through: min(bounds.maxY, dirtyRect.maxY + 1), by: ruleSpacing) {
            addLine(at: y)
        }
        ruleColor.withAlphaComponent(0.17).setStroke()
        line.stroke()
    }
}

private struct GrowingDiaryTextView: NSViewRepresentable {
    @Binding var text: String
    @Binding var formatting: Data?
    var appearance: BookAppearance
    var accessibilityTitle: String
    var minimumHeight: CGFloat
    var session: DiaryFormattingSession
    var expanded: Bool
    var document: Binding<RecipeText>?

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeNSView(context: Context) -> NotebookTextView {
        let view = NotebookTextView(frame: .zero)
        view.drawsBackground = false
        view.isRichText = true
        view.importsGraphics = expanded
        view.allowsUndo = true
        view.isHorizontallyResizable = false
        view.isVerticallyResizable = true
        view.textContainerInset = NSSize(width: 0, height: 5)
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = false
        view.textContainer?.heightTracksTextView = false
        view.onActivate = { [weak view, weak coordinator = context.coordinator] in
            Task { @MainActor in
                guard let view, let coordinator, view.window?.firstResponder === view else { return }
                coordinator.parent.session.select(view, titled: coordinator.parent.accessibilityTitle)
            }
        }
        updateContent(view, coordinator: context.coordinator)
        view.delegate = context.coordinator
        return view
    }

    func updateNSView(_ view: NotebookTextView, context: Context) {
        context.coordinator.parent = self
        updateContent(view, coordinator: context.coordinator)
    }

    static func dismantleNSView(_ view: NotebookTextView, coordinator: Coordinator) {
        let session = coordinator.parent.session
        let id = ObjectIdentifier(view)
        Task { @MainActor in session.clear(editor: id) }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView view: NotebookTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, let container = view.textContainer,
              let manager = view.layoutManager else { return nil }
        container.containerSize = NSSize(width: max(1, width - view.textContainerInset.width * 2),
                                         height: .greatestFiniteMagnitude)
        manager.ensureLayout(for: container)
        let height = ceil(max(manager.usedRect(for: container).maxY,
                              manager.extraLineFragmentUsedRect.maxY) + view.textContainerInset.height * 2)
        return CGSize(width: width, height: max(minimumHeight, height))
    }

    private func updateContent(_ view: NotebookTextView, coordinator: Coordinator) {
        view.setAccessibilityLabel(accessibilityTitle)
        let contentChanged = !coordinator.loaded || coordinator.loadedText != text || coordinator.loadedFormatting != formatting
        let fontChanged = !coordinator.loaded
            || coordinator.loadedAppearance?.fontFamily != appearance.fontFamily
            || coordinator.loadedAppearance?.fontSize != appearance.fontSize
            || coordinator.loadedAppearance?.ink != appearance.ink
        let ruleChanged = view.ruled != (appearance.notebookLines ?? true)
        if !contentChanged && !fontChanged && !ruleChanged { return }

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .left
        paragraph.lineSpacing = 3
        paragraph.paragraphSpacing = 5
        let font = appearance.nativeFont()
        let ink = NSColor(appearance.ink.color)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: ink,
            .paragraphStyle: paragraph
        ]
        if contentChanged || (fontChanged && formatting == nil) {
            let restored = formatting.flatMap {
                let data = $0
                let type: NSAttributedString.DocumentType = expanded && !data.starts(with: Data("{\\rtf".utf8)) ? .rtfd : .rtf
                return try? NSAttributedString(data: data, options: [.documentType: type], documentAttributes: nil)
            }
            let value = restored.flatMap { $0.string == text ? $0 : nil }
                ?? NSAttributedString(string: text, attributes: attributes)
            let selected = view.selectedRange()
            view.textStorage?.setAttributedString(value)
            if NSMaxRange(selected) <= value.length { view.setSelectedRange(selected) }
        }
        if fontChanged {
            view.defaultParagraphStyle = paragraph
            view.typingAttributes = attributes
            view.insertionPointColor = ink
            view.ruleColor = ink
            view.ruleSpacing = (view.layoutManager?.defaultLineHeight(for: font) ?? font.pointSize) + paragraph.lineSpacing
        }
        view.ruled = appearance.notebookLines ?? true
        view.needsDisplay = true
        coordinator.loaded = true
        coordinator.loadedText = text
        coordinator.loadedFormatting = formatting
        coordinator.loadedAppearance = appearance
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: GrowingDiaryTextView
        var loaded = false
        var loadedText = ""
        var loadedFormatting: Data?
        var loadedAppearance: BookAppearance?

        init(parent: GrowingDiaryTextView) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NotebookTextView, let storage = view.textStorage else { return }
            let newText = storage.string
            let range = NSRange(location: 0, length: storage.length)
            let newFormatting: Data? = storage.length == 0 ? nil
                : (parent.expanded ? storage.rtfd(from: range, documentAttributes: [:])
                   : storage.rtf(from: range, documentAttributes: [:]))
            loadedText = newText
            loadedFormatting = newFormatting
            if let document = parent.document {
                document.wrappedValue = RecipeText(text: newText, formatting: newFormatting)
            } else {
                parent.formatting = newFormatting
                parent.text = newText
            }
            view.invalidateIntrinsicContentSize()
            view.needsDisplay = true
        }
    }
}
