import AppKit
import SwiftUI

/// Standalone sibling gutter view (avoids macOS NSRulerView/NSBannerView rendering conflicts inside SwiftUI HSplitView)
final class LineNumberGutterView: NSView {
    weak var scrollView: NSScrollView?
    weak var textView: NSTextView?
    var onToggleLineNumbers: (() -> Void)?
    var theme: AppTheme = .dark {
        didSet { needsDisplay = true }
    }
    var gutterWidth: CGFloat = 46 {
        didSet {
            if abs(oldValue - gutterWidth) > 0.5 {
                superview?.needsLayout = true
            }
        }
    }

    override var isFlipped: Bool { true }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        let item = NSMenuItem(title: "隐藏行号", action: #selector(handleToggleLineNumbers), keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        return menu
    }

    @objc private func handleToggleLineNumbers() {
        onToggleLineNumbers?()
    }

    override func draw(_ dirtyRect: NSRect) {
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
        dirtyRect.fill()

        borderColor.setFill()
        NSRect(x: bounds.width - 1, y: dirtyRect.minY, width: 1, height: dirtyRect.height).fill()

        guard let textView = textView,
              let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer else { return }

        let font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .regular)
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

        let textOrigin = textView.textContainerOrigin

        if text.length == 0 {
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: activeColor]
            let label = "1" as NSString
            let size = label.size(withAttributes: attrs)
            let pt = convert(NSPoint(x: 0, y: textOrigin.y + 2), from: textView)
            label.draw(at: NSPoint(x: bounds.width - size.width - 10, y: pt.y), withAttributes: attrs)
            return
        }

        layoutManager.ensureLayout(for: textContainer)
        let visibleRectInText = textView.visibleRect
        let visibleGlyphRange = layoutManager.glyphRange(forBoundingRect: visibleRectInText, in: textContainer)
        let visibleCharRange = layoutManager.characterRange(forGlyphRange: visibleGlyphRange, actualGlyphRange: nil)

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

        var index = scanIdx
        let maxIndex = min(NSMaxRange(visibleCharRange) + 1, text.length)
        while index < maxIndex {
            let lineRange = text.lineRange(for: NSRange(location: index, length: 0))
            let glyphIndex = layoutManager.glyphIndexForCharacter(at: lineRange.location)
            let lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil)
            let rectInTextView = NSRect(x: 0, y: lineRect.origin.y + textOrigin.y, width: 1, height: lineRect.height)
            let converted = convert(rectInTextView, from: textView)

            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: (lineNumber == activeLineNumber) ? activeColor : normalColor
            ]
            let label = "\(lineNumber)" as NSString
            let size = label.size(withAttributes: attrs)
            let drawY = converted.origin.y + (converted.height - size.height) / 2
            label.draw(at: NSPoint(x: bounds.width - size.width - 10, y: drawY), withAttributes: attrs)

            lineNumber += 1
            let nextIdx = NSMaxRange(lineRange)
            if nextIdx <= index { break }
            index = nextIdx
        }

        if text.length > 0 {
            let lastChar = text.character(at: text.length - 1)
            if lastChar == 10 || lastChar == 13 {
                let extraRect = layoutManager.extraLineFragmentRect
                if extraRect.height > 0 {
                    let rectInTextView = NSRect(x: 0, y: extraRect.origin.y + textOrigin.y, width: 1, height: extraRect.height)
                    let converted = convert(rectInTextView, from: textView)
                    let attrs: [NSAttributedString.Key: Any] = [
                        .font: font,
                        .foregroundColor: (lineNumber == activeLineNumber) ? activeColor : normalColor
                    ]
                    let label = "\(lineNumber)" as NSString
                    let size = label.size(withAttributes: attrs)
                    let drawY = converted.origin.y + (converted.height - size.height) / 2
                    label.draw(at: NSPoint(x: bounds.width - size.width - 10, y: drawY), withAttributes: attrs)
                }
            }
        }
    }
}

final class EditorScrollView: NSScrollView {
    override func mouseDown(with event: NSEvent) {
        if let textView = documentView as? NSTextView {
            window?.makeFirstResponder(textView)
            let endLoc = (textView.string as NSString).length
            textView.setSelectedRange(NSRange(location: endLoc, length: 0))
        }
        super.mouseDown(with: event)
    }
}

final class EditorContainerView: NSView {
    let gutterView: LineNumberGutterView
    let scrollView: EditorScrollView
    var showLineNumbers: Bool = false {
        didSet {
            if oldValue != showLineNumbers {
                gutterView.isHidden = !showLineNumbers
                needsLayout = true
            }
        }
    }

    init(gutterView: LineNumberGutterView, scrollView: EditorScrollView) {
        self.gutterView = gutterView
        self.scrollView = scrollView
        super.init(frame: .zero)
        addSubview(gutterView)
        addSubview(scrollView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        let gw = showLineNumbers ? gutterView.gutterWidth : 0
        let h = bounds.height
        let w = bounds.width
        gutterView.isHidden = !showLineNumbers
        gutterView.frame = NSRect(x: 0, y: 0, width: gw, height: h)
        scrollView.frame = NSRect(x: gw, y: 0, width: max(0, w - gw), height: h)
        if showLineNumbers {
            gutterView.needsDisplay = true
        }
    }
}

final class DroppableTextView: NSTextView {
    var onFileDrop: (([URL]) -> Void)?
    var onFormat: (() -> Void)?
    var onFormatSortedJSON: (() -> Void)?
    var onToggleLineNumbers: (() -> Void)?
    var isJSONDocument: Bool = false
    var showLineNumbers: Bool = false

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
        let lineNumItem = NSMenuItem(title: showLineNumbers ? "隐藏行号" : "显示行号", action: #selector(handleContextToggleLineNumbers), keyEquivalent: "")
        lineNumItem.target = self
        baseMenu.insertItem(lineNumItem, at: insertIdx)
        insertIdx += 1
        baseMenu.insertItem(NSMenuItem.separator(), at: insertIdx)
        return baseMenu
    }

    @objc private func handleContextFormat() {
        onFormat?()
    }

    @objc private func handleContextFormatSortedJSON() {
        onFormatSortedJSON?()
    }

    @objc private func handleContextToggleLineNumbers() {
        onToggleLineNumbers?()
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
    var findMatchRanges: [NSRange]
    var findActiveRange: NSRange?
    var findJumpRequestID: UUID
    var outlineJumpRange: NSRange? = nil
    var outlineJumpRequestID: UUID = UUID()
    var showLineNumbers: Bool = false
    var onToggleLineNumbers: (() -> Void)? = nil
    var onScroll: (Double) -> Void
    var onFileDrop: ([URL]) -> Void
    var onFormat: () -> Void
    var onFormatSortedJSON: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> EditorContainerView {
        let p = theme.palette
        let scrollView = EditorScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = p.nsEditorBg

        let textView = DroppableTextView(usingTextLayoutManager: false)
        textView.frame = NSRect(x: 0, y: 0, width: 600, height: 600)
        textView.delegate = context.coordinator
        textView.onFileDrop = onFileDrop
        textView.onFormat = onFormat
        textView.onFormatSortedJSON = onFormatSortedJSON
        textView.onToggleLineNumbers = onToggleLineNumbers
        textView.showLineNumbers = showLineNumbers
        textView.isJSONDocument = (fileKind == .code(language: "json"))
        textView.isEditable = true
        textView.isSelectable = true
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        // Disable built-in NSTextView find bar so ⌘F / ⌘G / ⇧⌘G always route to KView's unified IDE Find & Replace bar
        textView.usesFindBar = false
        textView.isIncrementalSearchingEnabled = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false

        textView.drawsBackground = true
        textView.backgroundColor = p.nsEditorBg
        textView.textColor = p.nsEditorText
        textView.font = SyntaxHighlighter.editorFont
        textView.insertionPointColor = p.nsEditorCursor
        textView.selectedTextAttributes = [.backgroundColor: p.nsEditorSelection]

        textView.textContainerInset = NSSize(width: 18, height: 20)
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.containerSize = NSSize(width: 600, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true

        textView.typingAttributes = SyntaxHighlighter.defaultTypingAttributes(theme: theme)
        textView.string = text
        if let ts = textView.textStorage {
            SyntaxHighlighter.apply(to: ts, fileKind: fileKind, theme: theme)
        }

        scrollView.documentView = textView

        let gutter = LineNumberGutterView()
        gutter.scrollView = scrollView
        gutter.textView = textView
        gutter.theme = theme
        gutter.onToggleLineNumbers = onToggleLineNumbers

        let container = EditorContainerView(gutterView: gutter, scrollView: scrollView)
        container.showLineNumbers = showLineNumbers

        scrollView.contentView.postsBoundsChangedNotifications = true
        context.coordinator.textView = textView
        context.coordinator.scrollView = scrollView
        context.coordinator.gutterView = gutter
        context.coordinator.lastTabID = tabID
        context.coordinator.lastFileKind = fileKind
        context.coordinator.lastTheme = theme
        context.coordinator.updateGutterWidth()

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

        return container
    }

    func updateNSView(_ container: EditorContainerView, context: Context) {
        context.coordinator.parent = self
        let scrollView = container.scrollView
        guard let textView = context.coordinator.textView else { return }
        textView.onFormat = onFormat
        textView.onFormatSortedJSON = onFormatSortedJSON
        textView.onToggleLineNumbers = onToggleLineNumbers
        textView.showLineNumbers = showLineNumbers
        textView.isJSONDocument = (fileKind == .code(language: "json"))
        context.coordinator.gutterView?.onToggleLineNumbers = onToggleLineNumbers
        container.showLineNumbers = showLineNumbers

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
            textView.textColor = p.nsEditorText
            textView.insertionPointColor = p.nsEditorCursor
            textView.selectedTextAttributes = [.backgroundColor: p.nsEditorSelection]
            textView.typingAttributes = SyntaxHighlighter.defaultTypingAttributes(theme: theme)
            context.coordinator.gutterView?.theme = theme
        }

        let findChanged = (context.coordinator.lastFindRanges != findMatchRanges) || (context.coordinator.lastFindActiveRange != findActiveRange)
        let jumpRequested = (context.coordinator.lastFindJumpID != findJumpRequestID)
        let outlineJumpRequested = (context.coordinator.lastOutlineJumpID != outlineJumpRequestID)

        if tabChanged {
            context.coordinator.isProgrammaticUpdate = true
            textView.string = text
            textView.undoManager?.removeAllActions()
            textView.typingAttributes = SyntaxHighlighter.defaultTypingAttributes(theme: theme)
            if let ts = textView.textStorage {
                SyntaxHighlighter.apply(to: ts, fileKind: fileKind, theme: theme)
                context.coordinator.applyFindHighlights(to: ts, matches: findMatchRanges, active: findActiveRange, theme: theme)
            }
            textView.setSelectedRange(NSRange(location: 0, length: 0))
            scrollView.contentView.scroll(to: .zero)
            scrollView.reflectScrolledClipView(scrollView.contentView)
            context.coordinator.updateGutterWidth()
            context.coordinator.gutterView?.needsDisplay = true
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
                context.coordinator.applyFindHighlights(to: ts, matches: findMatchRanges, active: findActiveRange, theme: theme)
            }
            let safeLoc = min(selected.location, (text as NSString).length)
            textView.setSelectedRange(NSRange(location: safeLoc, length: 0))
            context.coordinator.updateGutterWidth()
            context.coordinator.gutterView?.needsDisplay = true
            context.coordinator.isProgrammaticUpdate = false
        } else if kindChanged || themeChanged || findChanged {
            let selected = textView.selectedRange()
            if let ts = textView.textStorage {
                SyntaxHighlighter.apply(to: ts, fileKind: fileKind, theme: theme)
                context.coordinator.applyFindHighlights(to: ts, matches: findMatchRanges, active: findActiveRange, theme: theme)
            }
            let maxLoc = (textView.string as NSString).length
            textView.setSelectedRange(NSRange(location: min(selected.location, maxLoc), length: min(selected.length, max(0, maxLoc - selected.location))))
            context.coordinator.gutterView?.needsDisplay = true
        }

        if jumpRequested, let active = findActiveRange {
            context.coordinator.scrollToAndSelect(active)
        } else if outlineJumpRequested, let target = outlineJumpRange {
            context.coordinator.scrollToAndSelect(target)
        }

        context.coordinator.lastTabID = tabID
        context.coordinator.lastFileKind = fileKind
        context.coordinator.lastTheme = theme
        context.coordinator.lastFindRanges = findMatchRanges
        context.coordinator.lastFindActiveRange = findActiveRange
        context.coordinator.lastFindJumpID = findJumpRequestID
        context.coordinator.lastOutlineJumpID = outlineJumpRequestID

        if let action = formatAction, context.coordinator.lastFormatID != formatRequestID {
            context.coordinator.lastFormatID = formatRequestID
            context.coordinator.applyFormat(action)
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: DarkTextEditor
        weak var textView: DroppableTextView?
        weak var scrollView: NSScrollView?
        weak var gutterView: LineNumberGutterView?
        var lastFormatID: UUID?
        var lastTabID: UUID?
        var lastFileKind: FileKind?
        var lastTheme: AppTheme?
        var lastFindRanges: [NSRange] = []
        var lastFindActiveRange: NSRange?
        var lastFindJumpID: UUID?
        var lastOutlineJumpID: UUID?
        var isProgrammaticUpdate = false
        private var highlightWorkItem: DispatchWorkItem?

        func applyFindHighlights(to storage: NSTextStorage, matches: [NSRange], active: NSRange?, theme: AppTheme) {
            let totalLen = storage.length
            guard totalLen > 0 else { return }
            let matchBg = theme.isDark
                ? NSColor(red: 0.90, green: 0.72, blue: 0.25, alpha: 0.24)
                : NSColor(red: 0.98, green: 0.80, blue: 0.20, alpha: 0.35)
            let activeBg = theme.isDark
                ? NSColor(red: 0.95, green: 0.56, blue: 0.20, alpha: 0.58)
                : NSColor(red: 0.96, green: 0.52, blue: 0.14, alpha: 0.52)
            storage.beginEditing()
            for r in matches where r.location >= 0 && r.location + r.length <= totalLen {
                storage.addAttribute(.backgroundColor, value: matchBg, range: r)
            }
            if let a = active, a.location >= 0 && a.location + a.length <= totalLen {
                storage.addAttribute(.backgroundColor, value: activeBg, range: a)
            }
            storage.endEditing()
        }

        func scrollToAndSelect(_ range: NSRange) {
            guard let textView = textView,
                  let lm = textView.layoutManager,
                  let tc = textView.textContainer else { return }
            let totalLen = (textView.string as NSString).length
            guard range.location >= 0 && range.location + range.length <= totalLen else { return }
            isProgrammaticUpdate = true
            lm.ensureLayout(for: tc)
            textView.setSelectedRange(range)
            textView.scrollRangeToVisible(range)
            textView.centerSelectionInVisibleArea(nil)
            textView.showFindIndicator(for: range)
            gutterView?.needsDisplay = true
            isProgrammaticUpdate = false
        }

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

        func updateGutterWidth() {
            guard let textView = textView, let gutter = gutterView else { return }
            let lines = max(1, textView.string.components(separatedBy: .newlines).count)
            let digits = max(3, String(lines).count)
            let desired = CGFloat(digits) * 8.5 + 18
            if abs(gutter.gutterWidth - desired) > 2 {
                gutter.gutterWidth = desired
            }
        }

        func textDidChange(_ notification: Notification) {
            guard !isProgrammaticUpdate, let textView = textView else { return }
            parent.text = textView.string
            updateGutterWidth()
            gutterView?.needsDisplay = true
            scheduleHighlight()
        }

        @objc func selectionDidChange(_ notification: Notification) {
            gutterView?.needsDisplay = true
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
            gutterView?.needsDisplay = true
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
                updateGutterWidth()
                gutterView?.needsDisplay = true
            }
        }
    }
}
