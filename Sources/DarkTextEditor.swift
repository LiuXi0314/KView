import AppKit
import SwiftUI

final class LineNumberRulerView: NSRulerView {
    weak var textView: NSTextView?
    var theme: AppTheme = .dark {
        didSet { needsDisplay = true }
    }

    init(scrollView: NSScrollView, textView: NSTextView, theme: AppTheme) {
        self.textView = textView
        self.theme = theme
        super.init(scrollView: scrollView, orientation: .verticalRuler)
        self.clientView = textView
        self.ruleThickness = 44
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let textView = textView,
              let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer else { return }

        let isDark = theme.isDark
        let bgColor = isDark
            ? NSColor(red: 0.145, green: 0.161, blue: 0.188, alpha: 1.0)
            : NSColor(red: 0.968, green: 0.973, blue: 0.982, alpha: 1.0)
        let borderColor = isDark
            ? NSColor(white: 1.0, alpha: 0.06)
            : NSColor(white: 0.0, alpha: 0.07)
        let normalColor = isDark
            ? NSColor(red: 0.44, green: 0.48, blue: 0.56, alpha: 1.0)
            : NSColor(red: 0.56, green: 0.60, blue: 0.67, alpha: 1.0)
        let activeColor = isDark
            ? NSColor(red: 0.78, green: 0.83, blue: 0.93, alpha: 1.0)
            : NSColor(red: 0.18, green: 0.22, blue: 0.30, alpha: 1.0)

        bgColor.setFill()
        rect.fill()

        borderColor.setFill()
        NSRect(x: bounds.width - 1, y: rect.minY, width: 1, height: rect.height).fill()

        let font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .regular)
        let visibleRect = scrollView?.contentView.bounds ?? textView.visibleRect
        let insetY = textView.textContainerInset.height
        let text = textView.string as NSString

        let selectedLoc = textView.selectedRange().location
        let activeLineNumber: Int = {
            guard selectedLoc <= text.length else { return 1 }
            var line = 1
            var idx = 0
            while idx < selectedLoc {
                let r = text.lineRange(for: NSRange(location: idx, length: 0))
                if NSMaxRange(r) <= selectedLoc && NSMaxRange(r) > idx {
                    line += 1
                    idx = NSMaxRange(r)
                } else {
                    break
                }
            }
            return line
        }()

        // Empty document: still draw line "1" cleanly
        if text.length == 0 {
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: activeColor]
            let label = "1" as NSString
            let size = label.size(withAttributes: attrs)
            let y = insetY - visibleRect.origin.y + 2
            label.draw(at: NSPoint(x: ruleThickness - size.width - 10, y: y), withAttributes: attrs)
            return
        }

        let visibleGlyphRange = layoutManager.glyphRange(forBoundingRect: visibleRect, in: textContainer)
        let visibleCharRange = layoutManager.characterRange(forGlyphRange: visibleGlyphRange, actualGlyphRange: nil)

        // Count line number at start of visible range
        var lineNumber = 1
        var scanIdx = 0
        while scanIdx < visibleCharRange.location && scanIdx < text.length {
            let lineRange = text.lineRange(for: NSRange(location: scanIdx, length: 0))
            if NSMaxRange(lineRange) <= visibleCharRange.location {
                lineNumber += 1
                scanIdx = NSMaxRange(lineRange)
            } else {
                break
            }
        }

        // Dynamic ruler width for large files (1000+ lines)
        let totalDigits = max(3, String(lineNumber + 50).count)
        let desiredThickness = CGFloat(totalDigits) * 8.5 + 18
        if abs(desiredThickness - ruleThickness) > 4 {
            DispatchQueue.main.async { [weak self] in
                self?.ruleThickness = desiredThickness
            }
        }

        var index = scanIdx
        let maxIndex = min(NSMaxRange(visibleCharRange) + 1, text.length)
        while index < maxIndex {
            let lineRange = text.lineRange(for: NSRange(location: index, length: 0))
            let glyphIndex = layoutManager.glyphIndexForCharacter(at: lineRange.location)
            var lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil)
            lineRect.origin.y += insetY - visibleRect.origin.y

            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: (lineNumber == activeLineNumber) ? activeColor : normalColor
            ]
            let label = "\(lineNumber)" as NSString
            let size = label.size(withAttributes: attrs)
            let drawY = lineRect.origin.y + (lineRect.height - size.height) / 2
            label.draw(at: NSPoint(x: ruleThickness - size.width - 10, y: drawY), withAttributes: attrs)

            lineNumber += 1
            let nextIdx = NSMaxRange(lineRange)
            if nextIdx <= index { break }
            index = nextIdx
        }

        // Draw trailing empty line number if document ends with a newline
        if text.length > 0 {
            let lastChar = text.character(at: text.length - 1)
            if lastChar == 10 || lastChar == 13 {
                var extraRect = layoutManager.extraLineFragmentRect
                if extraRect.height > 0 {
                    extraRect.origin.y += insetY - visibleRect.origin.y
                    let attrs: [NSAttributedString.Key: Any] = [
                        .font: font,
                        .foregroundColor: (lineNumber == activeLineNumber) ? activeColor : normalColor
                    ]
                    let label = "\(lineNumber)" as NSString
                    let size = label.size(withAttributes: attrs)
                    let drawY = extraRect.origin.y + (extraRect.height - size.height) / 2
                    label.draw(at: NSPoint(x: ruleThickness - size.width - 10, y: drawY), withAttributes: attrs)
                }
            }
        }
    }
}

final class EditorScrollView: NSScrollView {
    override func layout() {
        super.layout()
        if let textView = documentView as? NSTextView {
            let targetSize = contentSize
            if targetSize.width > 0 && targetSize.height > 0 {
                textView.minSize = targetSize
                if textView.frame.height < targetSize.height || textView.frame.width < targetSize.width {
                    var f = textView.frame
                    f.size.width = max(f.size.width, targetSize.width)
                    f.size.height = max(f.size.height, targetSize.height)
                    textView.frame = f
                }
            }
        }
        verticalRulerView?.needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        if let textView = documentView as? NSTextView {
            window?.makeFirstResponder(textView)
        }
        super.mouseDown(with: event)
    }
}

final class DroppableTextView: NSTextView {
    var onFileDrop: (([URL]) -> Void)?
    var onFormat: (() -> Void)?
    var onFormatSortedJSON: (() -> Void)?
    var isJSONDocument: Bool = false

    override func menu(for event: NSEvent) -> NSMenu? {
        let baseMenu = super.menu(for: event) ?? NSMenu()
        let formatItem = NSMenuItem(title: "格式化代码 / 文档", action: #selector(handleContextFormat), keyEquivalent: "")
        formatItem.target = self
        baseMenu.insertItem(formatItem, at: 0)

        var insertIdx = 1
        if isJSONDocument {
            let sortedItem = NSMenuItem(title: "格式化 JSON（按键名排序）", action: #selector(handleContextFormatSortedJSON), keyEquivalent: "")
            sortedItem.target = self
            baseMenu.insertItem(sortedItem, at: insertIdx)
            insertIdx += 1
        }
        baseMenu.insertItem(NSMenuItem.separator(), at: insertIdx)
        return baseMenu
    }

    @objc private func handleContextFormat() {
        onFormat?()
    }

    @objc private func handleContextFormatSortedJSON() {
        onFormatSortedJSON?()
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if hasFileURLs(in: sender) {
            return .copy
        }
        return super.draggingEntered(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = extractFileURLs(from: sender)
        if !urls.isEmpty {
            onFileDrop?(urls)
            return true
        }
        return super.performDragOperation(sender)
    }

    private func hasFileURLs(in sender: NSDraggingInfo) -> Bool {
        !extractFileURLs(from: sender).isEmpty
    }

    private func extractFileURLs(from sender: NSDraggingInfo) -> [URL] {
        guard let items = sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] else {
            return []
        }
        return items
    }

    override func insertTab(_ sender: Any?) {
        insertText("    ", replacementRange: selectedRange())
    }
}

struct DarkTextEditor: NSViewRepresentable {
    @Binding var text: String
    var tabID: UUID
    var fileKind: FileKind
    var theme: AppTheme
    var formatAction: EditorFormatAction?
    var formatRequestID: UUID
    var onScroll: (Double) -> Void
    var onFileDrop: ([URL]) -> Void
    var onFormat: () -> Void
    var onFormatSortedJSON: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let p = theme.palette
        let scrollView = EditorScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = p.nsEditorBg

        let textStorage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        textStorage.addLayoutManager(layoutManager)

        let textContainer = NSTextContainer(containerSize: NSSize(width: 600, height: CGFloat.greatestFiniteMagnitude))
        textContainer.widthTracksTextView = true
        layoutManager.addTextContainer(textContainer)

        let textView = DroppableTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 600), textContainer: textContainer)
        textView.delegate = context.coordinator
        textView.onFileDrop = onFileDrop
        textView.onFormat = onFormat
        textView.onFormatSortedJSON = onFormatSortedJSON
        textView.isJSONDocument = (fileKind == .code(language: "json"))
        textView.isEditable = true
        textView.isSelectable = true
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false

        textView.drawsBackground = true
        textView.backgroundColor = p.nsEditorBg
        textView.insertionPointColor = p.nsEditorCursor
        textView.selectedTextAttributes = [.backgroundColor: p.nsEditorSelection]

        textView.textContainerInset = NSSize(width: 18, height: 20)
        textView.minSize = NSSize(width: 300, height: 300)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width, .height]

        textView.typingAttributes = SyntaxHighlighter.defaultTypingAttributes(theme: theme)
        textView.string = text
        if let ts = textView.textStorage {
            SyntaxHighlighter.apply(to: ts, fileKind: fileKind, theme: theme)
        }

        scrollView.documentView = textView
        let ruler = LineNumberRulerView(scrollView: scrollView, textView: textView, theme: theme)
        scrollView.verticalRulerView = ruler
        scrollView.hasVerticalRuler = true
        scrollView.rulersVisible = true

        scrollView.contentView.postsBoundsChangedNotifications = true
        context.coordinator.textView = textView
        context.coordinator.scrollView = scrollView
        context.coordinator.rulerView = ruler
        context.coordinator.lastTabID = tabID
        context.coordinator.lastFileKind = fileKind
        context.coordinator.lastTheme = theme

        NotificationCenter.default.addObserver(
            context.coordinator,
            selector: #selector(Coordinator.boundsDidChange(_:)),
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )
        NotificationCenter.default.addObserver(
            context.coordinator,
            selector: #selector(Coordinator.selectionDidChange(_:)),
            name: NSTextView.didChangeSelectionNotification,
            object: textView
        )

        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else { return }
        textView.onFormat = onFormat
        textView.onFormatSortedJSON = onFormatSortedJSON
        textView.isJSONDocument = (fileKind == .code(language: "json"))

        let tabChanged = context.coordinator.lastTabID != tabID
        let kindChanged = context.coordinator.lastFileKind != fileKind
        let themeChanged = context.coordinator.lastTheme != theme
        let textChanged = textView.string != text

        if tabChanged {
            context.coordinator.cancelPendingHighlight()
        }

        if themeChanged {
            let p = theme.palette
            scrollView.backgroundColor = p.nsEditorBg
            textView.backgroundColor = p.nsEditorBg
            textView.insertionPointColor = p.nsEditorCursor
            textView.selectedTextAttributes = [.backgroundColor: p.nsEditorSelection]
            textView.typingAttributes = SyntaxHighlighter.defaultTypingAttributes(theme: theme)
            context.coordinator.rulerView?.theme = theme
        }

        if tabChanged {
            context.coordinator.isProgrammaticUpdate = true
            textView.string = text
            textView.undoManager?.removeAllActions()
            textView.typingAttributes = SyntaxHighlighter.defaultTypingAttributes(theme: theme)
            if let ts = textView.textStorage {
                SyntaxHighlighter.apply(to: ts, fileKind: fileKind, theme: theme)
            }
            textView.setSelectedRange(NSRange(location: 0, length: 0))
            scrollView.contentView.scroll(to: .zero)
            scrollView.reflectScrolledClipView(scrollView.contentView)
            context.coordinator.rulerView?.needsDisplay = true
            context.coordinator.isProgrammaticUpdate = false
            if text.isEmpty {
                DispatchQueue.main.async {
                    textView.window?.makeFirstResponder(textView)
                }
            }
        } else if textChanged {
            let selected = textView.selectedRange()
            let fullRange = NSRange(location: 0, length: (textView.string as NSString).length)
            context.coordinator.isProgrammaticUpdate = true
            if textView.shouldChangeText(in: fullRange, replacementString: text) {
                textView.replaceCharacters(in: fullRange, with: text)
                textView.didChangeText()
            } else {
                textView.string = text
            }
            textView.typingAttributes = SyntaxHighlighter.defaultTypingAttributes(theme: theme)
            if let ts = textView.textStorage {
                SyntaxHighlighter.apply(to: ts, fileKind: fileKind, theme: theme)
            }
            let safeLoc = min(selected.location, (text as NSString).length)
            textView.setSelectedRange(NSRange(location: safeLoc, length: 0))
            context.coordinator.rulerView?.needsDisplay = true
            context.coordinator.isProgrammaticUpdate = false
        } else if kindChanged || themeChanged {
            let selected = textView.selectedRange()
            if let ts = textView.textStorage {
                SyntaxHighlighter.apply(to: ts, fileKind: fileKind, theme: theme)
            }
            let maxLoc = (textView.string as NSString).length
            textView.setSelectedRange(NSRange(location: min(selected.location, maxLoc), length: min(selected.length, max(0, maxLoc - selected.location))))
            context.coordinator.rulerView?.needsDisplay = true
        }

        context.coordinator.lastTabID = tabID
        context.coordinator.lastFileKind = fileKind
        context.coordinator.lastTheme = theme

        if let action = formatAction, context.coordinator.lastFormatID != formatRequestID {
            context.coordinator.lastFormatID = formatRequestID
            context.coordinator.applyFormat(action)
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: DarkTextEditor
        weak var textView: DroppableTextView?
        weak var scrollView: NSScrollView?
        weak var rulerView: LineNumberRulerView?
        var lastFormatID: UUID?
        var lastTabID: UUID?
        var lastFileKind: FileKind?
        var lastTheme: AppTheme?
        var isProgrammaticUpdate = false
        private var highlightWorkItem: DispatchWorkItem?

        init(_ parent: DarkTextEditor) {
            self.parent = parent
        }

        deinit {
            NotificationCenter.default.removeObserver(self)
        }

        func cancelPendingHighlight() {
            highlightWorkItem?.cancel()
            highlightWorkItem = nil
        }

        func textDidChange(_ notification: Notification) {
            guard !isProgrammaticUpdate, let textView = textView else { return }
            parent.text = textView.string
            rulerView?.needsDisplay = true
            scheduleHighlight()
        }

        @objc func selectionDidChange(_ notification: Notification) {
            rulerView?.needsDisplay = true
        }

        private func scheduleHighlight() {
            guard parent.fileKind.isCode else { return }
            highlightWorkItem?.cancel()
            let capturedTabID = parent.tabID
            let kind = parent.fileKind
            let theme = parent.theme
            let item = DispatchWorkItem { [weak self] in
                guard let self = self,
                      self.lastTabID == capturedTabID,
                      let textView = self.textView,
                      let ts = textView.textStorage else { return }
                let selected = textView.selectedRange()
                SyntaxHighlighter.apply(to: ts, fileKind: kind, theme: theme)
                let maxLoc = (textView.string as NSString).length
                textView.setSelectedRange(NSRange(location: min(selected.location, maxLoc), length: min(selected.length, max(0, maxLoc - selected.location))))
                textView.typingAttributes = SyntaxHighlighter.defaultTypingAttributes(theme: theme)
            }
            highlightWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: item)
        }

        @objc func boundsDidChange(_ notification: Notification) {
            rulerView?.needsDisplay = true
            guard !isProgrammaticUpdate,
                  let scrollView = scrollView,
                  let docView = scrollView.documentView else { return }
            let visibleHeight = scrollView.contentView.bounds.height
            let totalHeight = docView.bounds.height
            let maxOffset = max(totalHeight - visibleHeight, 1)
            let currentOffset = scrollView.contentView.bounds.origin.y
            let fraction = min(max(currentOffset / maxOffset, 0.0), 1.0)
            parent.onScroll(fraction)
        }

        func applyFormat(_ action: EditorFormatAction) {
            guard let textView = textView else { return }
            let range = textView.selectedRange()
            let nsText = textView.string as NSString
            let selected = nsText.substring(with: range)

            let replacement: String
            let cursorOffset: Int

            switch action {
            case .bold:
                replacement = "**\(selected.isEmpty ? "粗体" : selected)**"
                cursorOffset = selected.isEmpty ? 2 : replacement.count
            case .italic:
                replacement = "*\(selected.isEmpty ? "斜体" : selected)*"
                cursorOffset = selected.isEmpty ? 1 : replacement.count
            case .inlineCode:
                replacement = "`\(selected.isEmpty ? "code" : selected)`"
                cursorOffset = selected.isEmpty ? 1 : replacement.count
            case .link:
                replacement = "[\(selected.isEmpty ? "链接文本" : selected)](https://)"
                cursorOffset = replacement.count - 1
            case .heading:
                replacement = "## \(selected)"
                cursorOffset = replacement.count
            }

            if textView.shouldChangeText(in: range, replacementString: replacement) {
                textView.replaceCharacters(in: range, with: replacement)
                textView.didChangeText()
                textView.setSelectedRange(NSRange(location: range.location + cursorOffset, length: 0))
                parent.text = textView.string
                rulerView?.needsDisplay = true
            }
        }
    }
}
