import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - PDF Editing Models

enum PDFEditTool: String, CaseIterable, Identifiable {
    case select = "选择"
    case highlight = "高亮"
    case underline = "下划线"
    case strikeOut = "删除线"
    case freeText = "文本框"
    case note = "便签"
    case ink = "画笔"
    case rectangle = "矩形框"
    case eraser = "橡皮擦"

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .select: return "cursorarrow"
        case .highlight: return "highlighter"
        case .underline: return "underline"
        case .strikeOut: return "strikethrough"
        case .freeText: return "character.textbox"
        case .note: return "note.text"
        case .ink: return "pencil.tip"
        case .rectangle: return "rectangle"
        case .eraser: return "eraser"
        }
    }

    var usesColor: Bool {
        switch self {
        case .select, .eraser: return false
        default: return true
        }
    }

    var isTextMarkup: Bool {
        switch self {
        case .highlight, .underline, .strikeOut: return true
        default: return false
        }
    }
}

enum PDFAnnotationColor: String, CaseIterable, Identifiable {
    case yellow = "黄色"
    case red = "红色"
    case blue = "蓝色"
    case green = "绿色"
    case purple = "紫色"

    var id: String { rawValue }

    var swiftUIColor: Color {
        switch self {
        case .yellow: return Color(red: 0.98, green: 0.80, blue: 0.08)
        case .red: return Color(red: 0.94, green: 0.27, blue: 0.27)
        case .blue: return Color(red: 0.23, green: 0.51, blue: 0.96)
        case .green: return Color(red: 0.13, green: 0.77, blue: 0.37)
        case .purple: return Color(red: 0.66, green: 0.33, blue: 0.97)
        }
    }

    func nsColor(alpha: CGFloat = 1.0) -> NSColor {
        switch self {
        case .yellow: return NSColor(red: 0.98, green: 0.80, blue: 0.08, alpha: alpha)
        case .red: return NSColor(red: 0.94, green: 0.27, blue: 0.27, alpha: alpha)
        case .blue: return NSColor(red: 0.23, green: 0.51, blue: 0.96, alpha: alpha)
        case .green: return NSColor(red: 0.13, green: 0.77, blue: 0.37, alpha: alpha)
        case .purple: return NSColor(red: 0.66, green: 0.33, blue: 0.97, alpha: alpha)
        }
    }
}

enum PDFSidePanelMode: String, CaseIterable, Identifiable {
    case thumbnails = "页面"
    case outline = "目录"

    var id: String { rawValue }
}

struct PDFOutlineEntry: Identifiable {
    let id: Int
    let title: String
    let level: Int
    let pageIndex: Int
}

enum PDFEditOperation {
    case addAnnotations(pageIndex: Int, annotations: [PDFAnnotation])
    case removeAnnotation(pageIndex: Int, annotation: PDFAnnotation)
    case rotatePage(pageIndex: Int, oldRotation: Int, newRotation: Int)
    case removePage(pageIndex: Int, page: PDFPage)
    case swapPages(indexA: Int, indexB: Int)
    case insertPages(startIndex: Int, pages: [PDFPage])
}

@MainActor
final class PDFViewerModel: ObservableObject {
    @Published var currentPage: Int = 1
    @Published var pageCount: Int = 0
    @Published var isContinuous: Bool = true
    @Published var activeTool: PDFEditTool = .select
    @Published var activeColor: PDFAnnotationColor = .yellow
    @Published var isSidePanelVisible: Bool = false
    @Published var sidePanelMode: PDFSidePanelMode = .thumbnails
    @Published var outlineEntries: [PDFOutlineEntry] = []
    @Published var thumbnailRefreshToken: Int = 0
    @Published var undoCount: Int = 0
    @Published var redoCount: Int = 0

    // PDF Text Search
    @Published var searchQuery: String = ""
    @Published var searchMatchCount: Int = 0
    @Published var searchCurrentIndex: Int = 0

    weak var pdfView: EditablePDFView?
    weak var appState: AppState?
    var tabID: UUID = UUID()

    private var undoStack: [PDFEditOperation] = []
    private var redoStack: [PDFEditOperation] = []
    private var searchMatches: [PDFSelection] = []

    var canUndo: Bool { undoCount > 0 }
    var canRedo: Bool { redoCount > 0 }

    func resetForDocument(_ doc: PDFDocument?) {
        undoStack.removeAll()
        redoStack.removeAll()
        undoCount = 0
        redoCount = 0
        searchMatches.removeAll()
        searchMatchCount = 0
        searchCurrentIndex = 0
        pageCount = doc?.pageCount ?? 0
        currentPage = pageCount > 0 ? 1 : 0
        rebuildOutline(from: doc)
        thumbnailRefreshToken += 1
    }

    func rebuildOutline(from doc: PDFDocument?) {
        guard let doc = doc, let root = doc.outlineRoot else {
            outlineEntries = []
            return
        }
        var items: [PDFOutlineEntry] = []
        var nextID = 0

        func walk(_ node: PDFOutline, level: Int) {
            for i in 0..<node.numberOfChildren {
                guard let child = node.child(at: i) else { continue }
                let title = (child.label ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !title.isEmpty, let page = child.destination?.page {
                    let idx = doc.index(for: page)
                    if idx >= 0 && idx < doc.pageCount {
                        items.append(PDFOutlineEntry(id: nextID, title: title, level: level, pageIndex: idx))
                        nextID += 1
                    }
                }
                walk(child, level: min(level + 1, 4))
            }
        }

        walk(root, level: 0)
        outlineEntries = items
    }

    func goToPage(index: Int) {
        guard let pdfView = pdfView, let doc = pdfView.document,
              index >= 0, index < doc.pageCount,
              let page = doc.page(at: index) else { return }
        pdfView.go(to: page)
        currentPage = index + 1
    }

    // MARK: - Edit Recording & Undo / Redo

    func recordOperation(_ op: PDFEditOperation) {
        undoStack.append(op)
        if undoStack.count > 100 { undoStack.removeFirst() }
        redoStack.removeAll()
        undoCount = undoStack.count
        redoCount = 0
        appState?.markPDFDirty(tabID: tabID)
        refreshDocumentStats()
    }

    func undo() {
        guard let op = undoStack.popLast(), let doc = pdfView?.document else { return }
        applyInverse(op, to: doc)
        redoStack.append(op)
        undoCount = undoStack.count
        redoCount = redoStack.count
        appState?.markPDFDirty(tabID: tabID)
        refreshDocumentStats()
        appState?.showToast("已撤销")
    }

    func redo() {
        guard let op = redoStack.popLast(), let doc = pdfView?.document else { return }
        applyForward(op, to: doc)
        undoStack.append(op)
        undoCount = undoStack.count
        redoCount = redoStack.count
        appState?.markPDFDirty(tabID: tabID)
        refreshDocumentStats()
        appState?.showToast("已重做")
    }

    private func applyInverse(_ op: PDFEditOperation, to doc: PDFDocument) {
        switch op {
        case .addAnnotations(let pageIndex, let annotations):
            guard let page = doc.page(at: pageIndex) else { return }
            for ann in annotations { page.removeAnnotation(ann) }
        case .removeAnnotation(let pageIndex, let annotation):
            guard let page = doc.page(at: pageIndex) else { return }
            page.addAnnotation(annotation)
        case .rotatePage(let pageIndex, let oldRotation, _):
            guard let page = doc.page(at: pageIndex) else { return }
            page.rotation = oldRotation
        case .removePage(let pageIndex, let page):
            let insertAt = min(max(pageIndex, 0), doc.pageCount)
            doc.insert(page, at: insertAt)
            if let restored = doc.page(at: insertAt) { pdfView?.go(to: restored) }
        case .swapPages(let indexA, let indexB):
            guard indexA < doc.pageCount, indexB < doc.pageCount else { return }
            doc.exchangePage(at: indexA, withPageAt: indexB)
            if let p = doc.page(at: indexA) { pdfView?.go(to: p) }
        case .insertPages(let startIndex, let pages):
            for _ in 0..<pages.count {
                if startIndex < doc.pageCount {
                    doc.removePage(at: startIndex)
                }
            }
        }
        pdfView?.layoutDocumentView()
        pdfView?.needsDisplay = true
    }

    private func applyForward(_ op: PDFEditOperation, to doc: PDFDocument) {
        switch op {
        case .addAnnotations(let pageIndex, let annotations):
            guard let page = doc.page(at: pageIndex) else { return }
            for ann in annotations { page.addAnnotation(ann) }
        case .removeAnnotation(let pageIndex, let annotation):
            guard let page = doc.page(at: pageIndex) else { return }
            page.removeAnnotation(annotation)
        case .rotatePage(let pageIndex, _, let newRotation):
            guard let page = doc.page(at: pageIndex) else { return }
            page.rotation = newRotation
        case .removePage(let pageIndex, _):
            guard pageIndex < doc.pageCount, doc.pageCount > 1 else { return }
            doc.removePage(at: pageIndex)
        case .swapPages(let indexA, let indexB):
            guard indexA < doc.pageCount, indexB < doc.pageCount else { return }
            doc.exchangePage(at: indexA, withPageAt: indexB)
            if let p = doc.page(at: indexB) { pdfView?.go(to: p) }
        case .insertPages(let startIndex, let pages):
            var insertAt = min(max(startIndex, 0), doc.pageCount)
            for page in pages {
                doc.insert(page, at: insertAt)
                insertAt += 1
            }
        }
        pdfView?.layoutDocumentView()
        pdfView?.needsDisplay = true
    }

    func refreshDocumentStats() {
        guard let pdfView = pdfView, let doc = pdfView.document else { return }
        pageCount = doc.pageCount
        if let cur = pdfView.currentPage {
            currentPage = doc.index(for: cur) + 1
        } else {
            currentPage = pageCount > 0 ? 1 : 0
        }
        thumbnailRefreshToken += 1
    }

    // MARK: - Tool Selection & Immediate Markup

    func selectTool(_ tool: PDFEditTool) {
        if tool.isTextMarkup, let pdfView = pdfView,
           let sel = pdfView.currentSelection,
           let text = sel.string, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            applyTextMarkup(tool, to: sel)
            pdfView.clearSelection()
            return
        }
        activeTool = tool
    }

    func applyTextMarkup(_ tool: PDFEditTool, to selection: PDFSelection) {
        guard let doc = pdfView?.document else { return }
        let subtype: PDFAnnotationSubtype
        let color: NSColor
        switch tool {
        case .highlight:
            subtype = .highlight
            color = activeColor.nsColor(alpha: 0.45)
        case .underline:
            subtype = .underline
            color = activeColor.nsColor(alpha: 0.95)
        case .strikeOut:
            subtype = .strikeOut
            color = activeColor.nsColor(alpha: 0.95)
        default:
            return
        }

        var groupedByPage: [Int: [PDFAnnotation]] = [:]
        for lineSel in selection.selectionsByLine() {
            for page in lineSel.pages {
                let pageIndex = doc.index(for: page)
                let bounds = lineSel.bounds(for: page)
                guard bounds.width > 0.5 && bounds.height > 0.5 else { continue }
                let ann = PDFAnnotation(bounds: bounds, forType: subtype, withProperties: nil)
                ann.color = color
                page.addAnnotation(ann)
                groupedByPage[pageIndex, default: []].append(ann)
            }
        }

        for (pageIndex, anns) in groupedByPage {
            recordOperation(.addAnnotations(pageIndex: pageIndex, annotations: anns))
        }
        if !groupedByPage.isEmpty {
            pdfView?.needsDisplay = true
            appState?.showToast("已添加\(tool.rawValue)")
        }
    }

    // MARK: - Page Management Operations

    func rotatePage(at pageIndex: Int? = nil, clockwise: Bool) {
        guard let doc = pdfView?.document else { return }
        let idx = pageIndex ?? max(0, currentPage - 1)
        guard idx >= 0, idx < doc.pageCount, let page = doc.page(at: idx) else { return }
        let oldRot = page.rotation
        let newRot = (oldRot + (clockwise ? 90 : 270)) % 360
        page.rotation = newRot
        pdfView?.layoutDocumentView()
        pdfView?.needsDisplay = true
        recordOperation(.rotatePage(pageIndex: idx, oldRotation: oldRot, newRotation: newRot))
        appState?.showToast("第 \(idx + 1) 页已\(clockwise ? "向右" : "向左")旋转 90°")
    }

    func movePage(at pageIndex: Int? = nil, offset: Int) {
        guard let doc = pdfView?.document else { return }
        let idx = pageIndex ?? max(0, currentPage - 1)
        let target = idx + offset
        guard idx >= 0, idx < doc.pageCount, target >= 0, target < doc.pageCount else { return }
        doc.exchangePage(at: idx, withPageAt: target)
        pdfView?.layoutDocumentView()
        if let moved = doc.page(at: target) {
            pdfView?.go(to: moved)
        }
        recordOperation(.swapPages(indexA: idx, indexB: target))
        appState?.showToast("已将第 \(idx + 1) 页移至第 \(target + 1) 页")
    }

    func deletePage(at pageIndex: Int? = nil) {
        guard let doc = pdfView?.document else { return }
        guard doc.pageCount > 1 else {
            appState?.showToast("至少保留 1 页，无法删除最后一页")
            return
        }
        let idx = pageIndex ?? max(0, currentPage - 1)
        guard idx >= 0, idx < doc.pageCount, let page = doc.page(at: idx) else { return }
        doc.removePage(at: idx)
        pdfView?.layoutDocumentView()
        let nextIdx = min(idx, doc.pageCount - 1)
        if let nextPage = doc.page(at: nextIdx) {
            pdfView?.go(to: nextPage)
        }
        recordOperation(.removePage(pageIndex: idx, page: page))
        appState?.showToast("已删除第 \(idx + 1) 页（可撤销）")
    }

    func mergeAnotherPDF() {
        guard let doc = pdfView?.document else { return }
        let panel = NSOpenPanel()
        panel.title = "选择要合并的 PDF 文件"
        panel.allowedContentTypes = [.pdf]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }

        var insertedPages: [PDFPage] = []
        let startIdx = doc.pageCount
        var insertAt = startIdx
        for mergeURL in panel.urls {
            guard let srcDoc = PDFDocument(url: mergeURL) else { continue }
            for i in 0..<srcDoc.pageCount {
                if let srcPage = srcDoc.page(at: i), let copied = srcPage.copy() as? PDFPage {
                    doc.insert(copied, at: insertAt)
                    insertedPages.append(copied)
                    insertAt += 1
                }
            }
        }
        guard !insertedPages.isEmpty else {
            appState?.showToast("未读取到可合并的 PDF 页面")
            return
        }
        pdfView?.layoutDocumentView()
        if let firstNew = doc.page(at: startIdx) {
            pdfView?.go(to: firstNew)
        }
        recordOperation(.insertPages(startIndex: startIdx, pages: insertedPages))
        appState?.showToast("已合并 \(insertedPages.count) 页（⌘S 保存）")
    }

    func extractPage(at pageIndex: Int? = nil, defaultBaseName: String) {
        guard let doc = pdfView?.document else { return }
        let idx = pageIndex ?? max(0, currentPage - 1)
        guard idx >= 0, idx < doc.pageCount, let page = doc.page(at: idx),
              let copied = page.copy() as? PDFPage else { return }

        let panel = NSSavePanel()
        panel.title = "提取第 \(idx + 1) 页为新 PDF"
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = "\(defaultBaseName)_第\(idx + 1)页.pdf"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let destURL = panel.url else { return }

        let newDoc = PDFDocument()
        newDoc.insert(copied, at: 0)
        if newDoc.write(to: destURL) {
            appState?.showToast("已提取第 \(idx + 1) 页：\(destURL.lastPathComponent)")
        } else {
            appState?.showToast("提取 PDF 失败")
        }
    }

    // MARK: - PDF Text Search

    func performSearch(_ query: String) {
        searchQuery = query
        guard let pdfView = pdfView, let doc = pdfView.document else { return }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            searchMatches = []
            searchMatchCount = 0
            searchCurrentIndex = 0
            pdfView.highlightedSelections = nil
            pdfView.setCurrentSelection(nil, animate: false)
            return
        }
        let matches = doc.findString(trimmed, withOptions: [.caseInsensitive])
        searchMatches = matches
        searchMatchCount = matches.count
        pdfView.highlightedSelections = matches
        if !matches.isEmpty {
            searchCurrentIndex = 0
            focusSearchMatch(0)
        } else {
            searchCurrentIndex = 0
            pdfView.setCurrentSelection(nil, animate: false)
        }
    }

    func stepSearch(delta: Int) {
        guard !searchMatches.isEmpty else { return }
        let next = (searchCurrentIndex + delta + searchMatches.count) % searchMatches.count
        searchCurrentIndex = next
        focusSearchMatch(next)
    }

    func clearSearch() {
        searchQuery = ""
        searchMatches = []
        searchMatchCount = 0
        searchCurrentIndex = 0
        pdfView?.highlightedSelections = nil
        pdfView?.setCurrentSelection(nil, animate: false)
        appState?.isPDFSearchVisible = false
    }

    private func focusSearchMatch(_ idx: Int) {
        guard let pdfView = pdfView, idx >= 0, idx < searchMatches.count else { return }
        let sel = searchMatches[idx]
        pdfView.setCurrentSelection(sel, animate: true)
        pdfView.go(to: sel)
    }
}

// MARK: - Main PDF View

struct PDFPreviewView: View {
    let tabID: UUID
    let url: URL
    @ObservedObject var state: AppState
    var slot: SplitPaneSlot = .primary
    @StateObject private var model = PDFViewerModel()

    private var p: ThemePalette { state.theme.palette }
    private var pane: PaneDocument { state.pane(for: slot) }
    private var isSlotFocused: Bool { state.activeTab.effectiveFocusedSlot == slot }

    private var fileSizeText: String {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? Int64 else {
            return ""
        }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    private var baseFileName: String {
        (url.lastPathComponent as NSString).deletingPathExtension
    }

    var body: some View {
        VStack(spacing: 0) {
            pdfToolbar

            Rectangle()
                .fill(p.hairline)
                .frame(height: 1)

            HStack(spacing: 0) {
                if model.isSidePanelVisible {
                    pdfSidePanel
                        .frame(width: 172)

                    Rectangle()
                        .fill(p.hairline)
                        .frame(width: 1)
                }

                ZStack(alignment: .topTrailing) {
                    PDFKitRepresentable(
                        tabID: tabID,
                        url: url,
                        state: state,
                        model: model,
                        theme: state.theme,
                        zoom: pane.imageZoom,
                        fitToWindow: pane.imageFitToWindow,
                        isContinuous: model.isContinuous,
                        reloadVersion: pane.reloadVersion,
                        activeTool: model.activeTool,
                        activeColor: model.activeColor
                    )

                    if state.isPDFSearchVisible && isSlotFocused {
                        PDFSearchBarView(model: model, state: state, palette: p)
                            .padding(.top, 10)
                            .padding(.trailing, 14)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
            }
        }
        .simultaneousGesture(TapGesture().onEnded {
            state.focusSplitPane(slot)
        })
        .onAppear {
            model.appState = state
            model.tabID = tabID
        }
        .onChange(of: tabID) { newID in
            model.tabID = newID
        }
        .onChange(of: state.pdfSearchNextID) { _ in
            if isSlotFocused && state.currentFileKind.isPDF {
                model.stepSearch(delta: 1)
            }
        }
        .onChange(of: state.pdfSearchPrevID) { _ in
            if isSlotFocused && state.currentFileKind.isPDF {
                model.stepSearch(delta: -1)
            }
        }
    }

    // MARK: - Top Toolbar

    private var pdfToolbar: some View {
        HStack(spacing: 8) {
            // Side panel toggle + Page navigation
            ToolbarIconButton(
                systemName: "sidebar.squares.leading",
                helpText: "显示/隐藏页面缩略图与目录",
                isActive: model.isSidePanelVisible,
                palette: p
            ) {
                withAnimation(.easeInOut(duration: 0.14)) {
                    model.isSidePanelVisible.toggle()
                }
            }

            HStack(spacing: 2) {
                ToolbarIconButton(
                    systemName: "chevron.left",
                    helpText: "上一页",
                    palette: p
                ) {
                    if model.currentPage > 1 {
                        model.goToPage(index: model.currentPage - 2)
                    }
                }
                .disabled(model.currentPage <= 1)

                Text(model.pageCount > 0 ? "\(model.currentPage) / \(model.pageCount)" : "…")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(p.textPrimary)
                    .frame(minWidth: 46, alignment: .center)

                ToolbarIconButton(
                    systemName: "chevron.right",
                    helpText: "下一页",
                    palette: p
                ) {
                    if model.currentPage < model.pageCount {
                        model.goToPage(index: model.currentPage)
                    }
                }
                .disabled(model.currentPage >= model.pageCount)
            }

            if !fileSizeText.isEmpty {
                Text(fileSizeText)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(p.textMuted)
            }

            Rectangle()
                .fill(p.hairline)
                .frame(width: 1, height: 16)

            // Annotation Tool Strip
            HStack(spacing: 2) {
                ForEach(PDFEditTool.allCases) { tool in
                    Button {
                        model.selectTool(tool)
                    } label: {
                        Image(systemName: tool.symbolName)
                            .font(.system(size: 11.5, weight: model.activeTool == tool ? .semibold : .regular))
                            .foregroundStyle(model.activeTool == tool ? p.accent : p.textSecondary)
                            .frame(width: 26, height: 24)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(model.activeTool == tool ? p.accentSoftBg : Color.clear)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(toolHelpText(tool))
                    .accessibilityLabel(Text(tool.rawValue))
                }
            }
            .padding(2)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(p.surfaceHover)
            )

            // Color swatches (shown when an annotation tool is active)
            if model.activeTool.usesColor {
                HStack(spacing: 5) {
                    ForEach(PDFAnnotationColor.allCases) { swatch in
                        Button {
                            model.activeColor = swatch
                        } label: {
                            Circle()
                                .fill(swatch.swiftUIColor)
                                .frame(width: 12, height: 12)
                                .overlay(
                                    Circle()
                                        .stroke(p.textPrimary, lineWidth: model.activeColor == swatch ? 1.8 : 0)
                                        .padding(-2)
                                )
                        }
                        .buttonStyle(.plain)
                        .help("批注颜色：\(swatch.rawValue)")
                        .accessibilityLabel(Text(swatch.rawValue))
                    }
                }
                .padding(.horizontal, 4)
            }

            // Undo / Redo
            HStack(spacing: 2) {
                ToolbarIconButton(
                    systemName: "arrow.uturn.backward",
                    helpText: "撤销 PDF 编辑",
                    palette: p
                ) {
                    model.undo()
                }
                .disabled(!model.canUndo)
                .opacity(model.canUndo ? 1.0 : 0.4)

                ToolbarIconButton(
                    systemName: "arrow.uturn.forward",
                    helpText: "重做 PDF 编辑",
                    palette: p
                ) {
                    model.redo()
                }
                .disabled(!model.canRedo)
                .opacity(model.canRedo ? 1.0 : 0.4)
            }

            Spacer(minLength: 4)

            // Page management menu
            Menu {
                Button("当前页向右旋转 90°") { model.rotatePage(clockwise: true) }
                Button("当前页向左旋转 90°") { model.rotatePage(clockwise: false) }
                Divider()
                Button("上移当前页") { model.movePage(offset: -1) }
                    .disabled(model.currentPage <= 1)
                Button("下移当前页") { model.movePage(offset: 1) }
                    .disabled(model.currentPage >= model.pageCount)
                Divider()
                Button("合并其他 PDF…") { model.mergeAnotherPDF() }
                Button("提取当前页为新 PDF…") { model.extractPage(defaultBaseName: baseFileName) }
                Divider()
                Button("删除当前页") { model.deletePage() }
                    .disabled(model.pageCount <= 1)
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 11))
                    Text("页面")
                        .font(.system(size: 11, weight: .medium))
                }
                .padding(.horizontal, 7)
                .frame(height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(p.surfaceHover)
                )
                .foregroundStyle(p.textSecondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("页面管理（旋转、重排、合并、提取、删除）")
            .accessibilityLabel(Text("页面管理"))

            ToolbarIconButton(
                systemName: "magnifyingglass",
                helpText: "在 PDF 中查找文本 (⌘F)",
                isActive: state.isPDFSearchVisible,
                palette: p
            ) {
                if state.isPDFSearchVisible {
                    model.clearSearch()
                } else {
                    state.openFindBar(showReplace: false)
                }
            }

            Button {
                model.isContinuous.toggle()
            } label: {
                Image(systemName: model.isContinuous ? "rectangle.grid.1x2" : "doc")
                    .font(.system(size: 11.5))
                    .foregroundStyle(p.textSecondary)
                    .frame(width: 26, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(p.surfaceHover)
                    )
            }
            .buttonStyle(.plain)
            .help(model.isContinuous ? "当前：连续滚动（点击切换单页）" : "当前：单页模式（点击切换连续）")
            .accessibilityLabel(Text("切换连续滚动或单页模式"))

            Button {
                state.focusSplitPane(slot)
                state.updatePane(slot) { $0.imageFitToWindow = true; $0.imageZoom = 1.0 }
            } label: {
                Text("适应")
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 7)
                    .frame(height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(pane.imageFitToWindow ? p.accentSoftBg : p.surfaceHover)
                    )
                    .foregroundStyle(pane.imageFitToWindow ? p.accent : p.textSecondary)
            }
            .buttonStyle(.plain)
            .help("适应窗口宽度 (⌥⌘0)")

            HStack(spacing: 2) {
                ToolbarIconButton(
                    systemName: "minus.magnifyingglass",
                    helpText: "缩小 (⌘-)",
                    palette: p
                ) {
                    state.focusSplitPane(slot)
                    state.updatePane(slot) {
                        $0.imageFitToWindow = false
                        $0.imageZoom = max(0.3, round(($0.imageZoom - 0.15) * 20) / 20)
                    }
                }

                Text("\(Int(round(pane.imageZoom * 100)))%")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(p.textMuted)
                    .frame(width: 36, alignment: .center)

                ToolbarIconButton(
                    systemName: "plus.magnifyingglass",
                    helpText: "放大 (⌘+)",
                    palette: p
                ) {
                    state.focusSplitPane(slot)
                    state.updatePane(slot) {
                        $0.imageFitToWindow = false
                        $0.imageZoom = min(4.0, round(($0.imageZoom + 0.15) * 20) / 20)
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(p.headerBg)
    }

    private func toolHelpText(_ tool: PDFEditTool) -> String {
        switch tool {
        case .select: return "选择与浏览文本（右键可标注或删除批注）"
        case .highlight: return "高亮：拖动选中文本即可高亮"
        case .underline: return "下划线：拖动选中文本即可添加下划线"
        case .strikeOut: return "删除线：拖动选中文本即可添加删除线"
        case .freeText: return "文本框：点击页面任意位置插入文字"
        case .note: return "便签批注：点击页面任意位置添加便签"
        case .ink: return "画笔涂鸦：在页面上按住拖动绘制"
        case .rectangle: return "矩形框：在页面上按住拖动框选"
        case .eraser: return "橡皮擦：点击任意批注即可删除"
        }
    }

    // MARK: - Left Thumbnail & Outline Panel

    private var pdfSidePanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(PDFSidePanelMode.allCases) { mode in
                    Button {
                        model.sidePanelMode = mode
                    } label: {
                        Text(mode.rawValue)
                            .font(.system(size: 11, weight: model.sidePanelMode == mode ? .semibold : .regular))
                            .foregroundStyle(model.sidePanelMode == mode ? p.textPrimary : p.textMuted)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(model.sidePanelMode == mode ? p.activeTabBg : Color.clear)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(p.surfaceHover))
            .padding(.horizontal, 10)
            .padding(.vertical, 8)

            Rectangle()
                .fill(p.hairline)
                .frame(height: 1)

            if model.sidePanelMode == .thumbnails {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(0..<model.pageCount, id: \.self) { idx in
                            thumbnailCard(pageIndex: idx)
                        }
                    }
                    .padding(.vertical, 10)
                    .padding(.horizontal, 12)
                }
                .id(model.thumbnailRefreshToken)
            } else {
                if model.outlineEntries.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "list.bullet.indent")
                            .font(.system(size: 20, weight: .light))
                            .foregroundStyle(p.textMuted)
                        Text("此 PDF 无目录书签")
                            .font(.system(size: 11.5))
                            .foregroundStyle(p.textMuted)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(model.outlineEntries) { entry in
                                Button {
                                    model.goToPage(index: entry.pageIndex)
                                } label: {
                                    HStack(spacing: 6) {
                                        Text(entry.title)
                                            .font(.system(size: 11.5, weight: entry.level == 0 ? .medium : .regular))
                                            .foregroundStyle(model.currentPage == entry.pageIndex + 1 ? p.accent : p.textPrimary)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                        Spacer(minLength: 4)
                                        Text("\(entry.pageIndex + 1)")
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(p.textMuted)
                                    }
                                    .padding(.leading, CGFloat(8 + entry.level * 10))
                                    .padding(.trailing, 8)
                                    .padding(.vertical, 5)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(model.currentPage == entry.pageIndex + 1 ? p.accentSoftBg : Color.clear)
                                    )
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(6)
                    }
                }
            }
        }
        .background(p.sidebarBg)
    }

    @ViewBuilder
    private func thumbnailCard(pageIndex: Int) -> some View {
        let isCurrent = (model.currentPage == pageIndex + 1)
        let thumb: NSImage? = model.pdfView?.document?.page(at: pageIndex)?.thumbnail(of: NSSize(width: 128, height: 170), for: .mediaBox)

        VStack(spacing: 4) {
            Group {
                if let img = thumb {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: 124, maxHeight: 158)
                } else {
                    Rectangle()
                        .fill(p.surfaceHover)
                        .frame(width: 100, height: 136)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .stroke(isCurrent ? p.accent : p.hairline, lineWidth: isCurrent ? 2 : 1)
            )
            .shadow(color: Color.black.opacity(state.theme.isDark ? 0.35 : 0.12), radius: 3, y: 1)

            Text("\(pageIndex + 1)")
                .font(.system(size: 10.5, weight: isCurrent ? .semibold : .regular, design: .monospaced))
                .foregroundStyle(isCurrent ? p.accent : p.textMuted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture {
            model.goToPage(index: pageIndex)
        }
        .contextMenu {
            Button("向右旋转 90°") { model.rotatePage(at: pageIndex, clockwise: true) }
            Button("向左旋转 90°") { model.rotatePage(at: pageIndex, clockwise: false) }
            Divider()
            Button("上移一页") { model.movePage(at: pageIndex, offset: -1) }
                .disabled(pageIndex <= 0)
            Button("下移一页") { model.movePage(at: pageIndex, offset: 1) }
                .disabled(pageIndex >= model.pageCount - 1)
            Divider()
            Button("提取此页为新 PDF…") { model.extractPage(at: pageIndex, defaultBaseName: baseFileName) }
            Button("删除此页") { model.deletePage(at: pageIndex) }
                .disabled(model.pageCount <= 1)
        }
    }
}

// MARK: - Floating PDF Text Search Bar

private struct PDFSearchBarView: View {
    @ObservedObject var model: PDFViewerModel
    @ObservedObject var state: AppState
    let palette: ThemePalette

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11.5))
                .foregroundStyle(palette.textMuted)

            PDFSearchField(
                text: Binding(
                    get: { model.searchQuery },
                    set: { model.performSearch($0) }
                ),
                focusRequestID: state.pdfSearchFocusID,
                onSubmit: { reverse in
                    model.stepSearch(delta: reverse ? -1 : 1)
                },
                onEscape: {
                    model.clearSearch()
                }
            )
            .frame(width: 170, height: 22)

            if !model.searchQuery.isEmpty {
                Text(model.searchMatchCount > 0 ? "\(model.searchCurrentIndex + 1)/\(model.searchMatchCount)" : "0/0")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(model.searchMatchCount > 0 ? palette.textSecondary : Color.red.opacity(0.85))
                    .frame(minWidth: 34, alignment: .trailing)
            }

            ToolbarIconButton(systemName: "chevron.up", helpText: "上一个匹配 (⇧⌘G)", palette: palette) {
                model.stepSearch(delta: -1)
            }
            .disabled(model.searchMatchCount == 0)

            ToolbarIconButton(systemName: "chevron.down", helpText: "下一个匹配 (⌘G)", palette: palette) {
                model.stepSearch(delta: 1)
            }
            .disabled(model.searchMatchCount == 0)

            ToolbarIconButton(systemName: "xmark", helpText: "关闭查找 (Esc)", palette: palette) {
                model.clearSearch()
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            AccessibleMaterialSurface(
                material: .popover,
                tintColor: palette.headerBg,
                tintOpacity: 0.78
            )
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(palette.hairline, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.24), radius: 10, y: 4)
    }
}

private struct PDFSearchField: NSViewRepresentable {
    @Binding var text: String
    let focusRequestID: UUID
    let onSubmit: (Bool) -> Void
    let onEscape: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField()
        field.placeholderString = "在 PDF 中查找..."
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 12)
        field.delegate = context.coordinator
        field.stringValue = text
        DispatchQueue.main.async {
            field.window?.makeFirstResponder(field)
        }
        return field
    }

    func updateNSView(_ nsView: NSTextField, context: Context) {
        context.coordinator.parent = self
        if nsView.stringValue != text {
            nsView.stringValue = text
        }
        if context.coordinator.lastFocusID != focusRequestID {
            context.coordinator.lastFocusID = focusRequestID
            DispatchQueue.main.async {
                nsView.window?.makeFirstResponder(nsView)
                nsView.currentEditor()?.selectAll(nil)
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: PDFSearchField
        var lastFocusID: UUID?

        init(_ parent: PDFSearchField) { self.parent = parent }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                let shift = NSApp.currentEvent?.modifierFlags.contains(.shift) ?? false
                parent.onSubmit(shift)
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                parent.onEscape()
                return true
            }
            return false
        }
    }
}

// MARK: - Editable PDFView (AppKit)

final class EditablePDFView: PDFView {
    var activeTool: PDFEditTool = .select
    var activeColor: PDFAnnotationColor = .yellow
    weak var viewerModel: PDFViewerModel?

    private var isDrawing = false
    private var drawingPage: PDFPage?
    private var inkViewPoints: [NSPoint] = []
    private var inkPagePoints: [NSPoint] = []
    private var rectStartViewPoint: NSPoint = .zero
    private var rectCurrentViewPoint: NSPoint = .zero
    private var rectStartPagePoint: NSPoint = .zero

    override func mouseDown(with event: NSEvent) {
        let viewPt = convert(event.locationInWindow, from: nil)

        switch activeTool {
        case .ink:
            guard let page = page(for: viewPt, nearest: true) else { return }
            isDrawing = true
            drawingPage = page
            inkViewPoints = [viewPt]
            inkPagePoints = [convert(viewPt, to: page)]
            needsDisplay = true

        case .rectangle:
            guard let page = page(for: viewPt, nearest: true) else { return }
            isDrawing = true
            drawingPage = page
            rectStartViewPoint = viewPt
            rectCurrentViewPoint = viewPt
            rectStartPagePoint = convert(viewPt, to: page)
            needsDisplay = true

        case .freeText:
            guard let page = page(for: viewPt, nearest: true) else { return }
            let pagePt = convert(viewPt, to: page)
            insertFreeTextAnnotation(at: pagePt, on: page)

        case .note:
            guard let page = page(for: viewPt, nearest: true) else { return }
            let pagePt = convert(viewPt, to: page)
            insertNoteAnnotation(at: pagePt, on: page)

        case .eraser:
            guard let page = page(for: viewPt, nearest: true) else { return }
            let pagePt = convert(viewPt, to: page)
            eraseAnnotation(near: pagePt, on: page)

        case .select, .highlight, .underline, .strikeOut:
            super.mouseDown(with: event)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        if isDrawing, let page = drawingPage {
            let viewPt = convert(event.locationInWindow, from: nil)
            if activeTool == .ink {
                inkViewPoints.append(viewPt)
                inkPagePoints.append(convert(viewPt, to: page))
                needsDisplay = true
                return
            } else if activeTool == .rectangle {
                rectCurrentViewPoint = viewPt
                needsDisplay = true
                return
            }
        }
        super.mouseDragged(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        if isDrawing, let page = drawingPage, let doc = document {
            let pageIndex = doc.index(for: page)
            let viewPt = convert(event.locationInWindow, from: nil)

            if activeTool == .ink {
                inkPagePoints.append(convert(viewPt, to: page))
                commitInkAnnotation(points: inkPagePoints, on: page, pageIndex: pageIndex)
            } else if activeTool == .rectangle {
                let endPagePt = convert(viewPt, to: page)
                commitRectangleAnnotation(from: rectStartPagePoint, to: endPagePt, on: page, pageIndex: pageIndex)
            }

            isDrawing = false
            drawingPage = nil
            inkViewPoints.removeAll()
            inkPagePoints.removeAll()
            needsDisplay = true
            return
        }

        super.mouseUp(with: event)

        if activeTool.isTextMarkup, let sel = currentSelection,
           let text = sel.string, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let tool = activeTool
            Task { @MainActor [weak self] in
                self?.viewerModel?.applyTextMarkup(tool, to: sel)
                self?.clearSelection()
            }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard isDrawing else { return }

        if activeTool == .ink, inkViewPoints.count > 1 {
            let path = NSBezierPath()
            path.lineWidth = 2.5
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.move(to: inkViewPoints[0])
            for pt in inkViewPoints.dropFirst() {
                path.line(to: pt)
            }
            activeColor.nsColor(alpha: 0.9).setStroke()
            path.stroke()
        } else if activeTool == .rectangle {
            let rect = NSRect(
                x: min(rectStartViewPoint.x, rectCurrentViewPoint.x),
                y: min(rectStartViewPoint.y, rectCurrentViewPoint.y),
                width: abs(rectCurrentViewPoint.x - rectStartViewPoint.x),
                height: abs(rectCurrentViewPoint.y - rectStartViewPoint.y)
            )
            let path = NSBezierPath(rect: rect)
            path.lineWidth = 2.0
            activeColor.nsColor(alpha: 0.95).setStroke()
            path.stroke()
            activeColor.nsColor(alpha: 0.12).setFill()
            path.fill()
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event) ?? NSMenu()
        let viewPt = convert(event.locationInWindow, from: nil)

        if let page = page(for: viewPt, nearest: true) {
            let pagePt = convert(viewPt, to: page)

            if let sel = currentSelection, let s = sel.string, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let sep = NSMenuItem.separator()
                let hl = NSMenuItem(title: "高亮选中文本", action: #selector(contextHighlightSelection), keyEquivalent: "")
                hl.target = self
                let ul = NSMenuItem(title: "添加下划线", action: #selector(contextUnderlineSelection), keyEquivalent: "")
                ul.target = self
                let st = NSMenuItem(title: "添加删除线", action: #selector(contextStrikeSelection), keyEquivalent: "")
                st.target = self
                menu.insertItem(sep, at: 0)
                menu.insertItem(st, at: 0)
                menu.insertItem(ul, at: 0)
                menu.insertItem(hl, at: 0)
            } else if let hit = hitTestEditableAnnotation(near: pagePt, on: page) {
                contextHitPage = page
                contextHitAnnotation = hit
                let del = NSMenuItem(title: "删除此批注", action: #selector(contextDeleteAnnotation), keyEquivalent: "")
                del.target = self
                menu.insertItem(NSMenuItem.separator(), at: 0)
                menu.insertItem(del, at: 0)
            }
        }
        return menu
    }

    private weak var contextHitPage: PDFPage?
    private weak var contextHitAnnotation: PDFAnnotation?

    @objc private func contextHighlightSelection() {
        guard let sel = currentSelection else { return }
        Task { @MainActor [weak self] in
            self?.viewerModel?.applyTextMarkup(.highlight, to: sel)
            self?.clearSelection()
        }
    }

    @objc private func contextUnderlineSelection() {
        guard let sel = currentSelection else { return }
        Task { @MainActor [weak self] in
            self?.viewerModel?.applyTextMarkup(.underline, to: sel)
            self?.clearSelection()
        }
    }

    @objc private func contextStrikeSelection() {
        guard let sel = currentSelection else { return }
        Task { @MainActor [weak self] in
            self?.viewerModel?.applyTextMarkup(.strikeOut, to: sel)
            self?.clearSelection()
        }
    }

    @objc private func contextDeleteAnnotation() {
        guard let page = contextHitPage, let ann = contextHitAnnotation, let doc = document else { return }
        let pageIndex = doc.index(for: page)
        page.removeAnnotation(ann)
        needsDisplay = true
        Task { @MainActor [weak self] in
            self?.viewerModel?.recordOperation(.removeAnnotation(pageIndex: pageIndex, annotation: ann))
            self?.viewerModel?.appState?.showToast("已删除批注")
        }
    }

    // MARK: - Annotation Builders

    private func commitInkAnnotation(points: [NSPoint], on page: PDFPage, pageIndex: Int) {
        guard points.count > 1 else { return }
        var minX = points[0].x, maxX = points[0].x
        var minY = points[0].y, maxY = points[0].y
        for pt in points {
            minX = min(minX, pt.x)
            maxX = max(maxX, pt.x)
            minY = min(minY, pt.y)
            maxY = max(maxY, pt.y)
        }
        let pad: CGFloat = 6
        let bounds = NSRect(x: minX - pad, y: minY - pad, width: max(maxX - minX, 2) + pad * 2, height: max(maxY - minY, 2) + pad * 2)

        let path = NSBezierPath()
        path.move(to: NSPoint(x: points[0].x - bounds.origin.x, y: points[0].y - bounds.origin.y))
        for pt in points.dropFirst() {
            path.line(to: NSPoint(x: pt.x - bounds.origin.x, y: pt.y - bounds.origin.y))
        }

        let ann = PDFAnnotation(bounds: bounds, forType: .ink, withProperties: nil)
        ann.color = activeColor.nsColor(alpha: 0.92)
        let border = PDFBorder()
        border.lineWidth = 2.5
        ann.border = border
        ann.add(path)
        page.addAnnotation(ann)

        Task { @MainActor [weak self] in
            self?.viewerModel?.recordOperation(.addAnnotations(pageIndex: pageIndex, annotations: [ann]))
        }
    }

    private func commitRectangleAnnotation(from start: NSPoint, to end: NSPoint, on page: PDFPage, pageIndex: Int) {
        let w = abs(end.x - start.x)
        let h = abs(end.y - start.y)
        guard w > 4 || h > 4 else { return }
        let bounds = NSRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: max(w, 6),
            height: max(h, 6)
        )
        let ann = PDFAnnotation(bounds: bounds, forType: .square, withProperties: nil)
        ann.color = activeColor.nsColor(alpha: 0.95)
        ann.interiorColor = activeColor.nsColor(alpha: 0.12)
        let border = PDFBorder()
        border.lineWidth = 2.0
        ann.border = border
        page.addAnnotation(ann)

        Task { @MainActor [weak self] in
            self?.viewerModel?.recordOperation(.addAnnotations(pageIndex: pageIndex, annotations: [ann]))
        }
    }

    private func insertFreeTextAnnotation(at pagePt: NSPoint, on page: PDFPage) {
        guard let doc = document else { return }
        let pageIndex = doc.index(for: page)
        let alert = NSAlert()
        alert.messageText = "插入文字批注"
        alert.informativeText = "输入要添加到 PDF 页面的文本内容："
        alert.addButton(withTitle: "添加")
        alert.addButton(withTitle: "取消")
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 26))
        input.placeholderString = "输入批注文字..."
        alert.accessoryView = input
        alert.window.initialFirstResponder = input

        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let text = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        let font = NSFont.systemFont(ofSize: 13, weight: .medium)
        let measured = (text as NSString).size(withAttributes: [.font: font])
        let width = max(84, min(measured.width + 20, 360))
        let height = max(26, measured.height + 10)
        let bounds = NSRect(x: pagePt.x, y: pagePt.y - height / 2, width: width, height: height)

        let ann = PDFAnnotation(bounds: bounds, forType: .freeText, withProperties: nil)
        ann.contents = text
        ann.font = font
        ann.fontColor = activeColor.nsColor(alpha: 1.0)
        ann.color = NSColor.clear
        let border = PDFBorder()
        border.lineWidth = 0
        ann.border = border
        page.addAnnotation(ann)
        needsDisplay = true

        Task { @MainActor [weak self] in
            self?.viewerModel?.recordOperation(.addAnnotations(pageIndex: pageIndex, annotations: [ann]))
            self?.viewerModel?.appState?.showToast("已添加文字批注")
        }
    }

    private func insertNoteAnnotation(at pagePt: NSPoint, on page: PDFPage) {
        guard let doc = document else { return }
        let pageIndex = doc.index(for: page)
        let alert = NSAlert()
        alert.messageText = "添加便签批注"
        alert.informativeText = "输入便签备注内容："
        alert.addButton(withTitle: "添加")
        alert.addButton(withTitle: "取消")
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 48))
        input.placeholderString = "输入便签内容..."
        alert.accessoryView = input
        alert.window.initialFirstResponder = input

        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let text = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        let bounds = NSRect(x: pagePt.x - 10, y: pagePt.y - 10, width: 22, height: 22)
        let ann = PDFAnnotation(bounds: bounds, forType: .text, withProperties: nil)
        ann.contents = text
        ann.color = activeColor.nsColor(alpha: 0.95)
        page.addAnnotation(ann)
        needsDisplay = true

        Task { @MainActor [weak self] in
            self?.viewerModel?.recordOperation(.addAnnotations(pageIndex: pageIndex, annotations: [ann]))
            self?.viewerModel?.appState?.showToast("已添加便签批注")
        }
    }

    private func hitTestEditableAnnotation(near pagePt: NSPoint, on page: PDFPage) -> PDFAnnotation? {
        if let direct = page.annotation(at: pagePt), direct.type != "Link" {
            return direct
        }
        // Fallback 6pt tolerance for thin underlines / ink strokes
        for ann in page.annotations.reversed() {
            if ann.type == "Link" { continue }
            if ann.bounds.insetBy(dx: -6, dy: -6).contains(pagePt) {
                return ann
            }
        }
        return nil
    }

    private func eraseAnnotation(near pagePt: NSPoint, on page: PDFPage) {
        guard let doc = document, let ann = hitTestEditableAnnotation(near: pagePt, on: page) else { return }
        let pageIndex = doc.index(for: page)
        page.removeAnnotation(ann)
        needsDisplay = true

        Task { @MainActor [weak self] in
            self?.viewerModel?.recordOperation(.removeAnnotation(pageIndex: pageIndex, annotation: ann))
            self?.viewerModel?.appState?.showToast("已擦除批注")
        }
    }
}

// MARK: - NSViewRepresentable Bridge

private struct PDFKitRepresentable: NSViewRepresentable {
    let tabID: UUID
    let url: URL
    let state: AppState
    let model: PDFViewerModel
    let theme: AppTheme
    let zoom: Double
    let fitToWindow: Bool
    let isContinuous: Bool
    let reloadVersion: Int
    let activeTool: PDFEditTool
    let activeColor: PDFAnnotationColor

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> EditablePDFView {
        let pdfView = EditablePDFView()
        pdfView.displaysPageBreaks = true
        pdfView.pageBreakMargins = NSEdgeInsets(top: 12, left: 16, bottom: 12, right: 16)
        pdfView.displayMode = isContinuous ? .singlePageContinuous : .singlePage
        pdfView.autoScales = fitToWindow
        pdfView.activeTool = activeTool
        pdfView.activeColor = activeColor
        pdfView.viewerModel = model
        pdfView.backgroundColor = theme.palette.nsPDFBg

        context.coordinator.pdfView = pdfView
        model.pdfView = pdfView

        NotificationCenter.default.addObserver(
            context.coordinator,
            selector: #selector(Coordinator.pageDidChange(_:)),
            name: .PDFViewPageChanged,
            object: pdfView
        )

        context.coordinator.loadDocumentIfNeeded(tabID: tabID, url: url, reloadVersion: reloadVersion, fitToWindow: fitToWindow, zoom: zoom)
        return pdfView
    }

    func updateNSView(_ pdfView: EditablePDFView, context: Context) {
        context.coordinator.parent = self
        pdfView.viewerModel = model
        pdfView.activeTool = activeTool
        pdfView.activeColor = activeColor
        model.pdfView = pdfView

        pdfView.backgroundColor = theme.palette.nsPDFBg

        let desiredMode: PDFDisplayMode = isContinuous ? .singlePageContinuous : .singlePage
        if pdfView.displayMode != desiredMode {
            pdfView.displayMode = desiredMode
        }

        context.coordinator.loadDocumentIfNeeded(tabID: tabID, url: url, reloadVersion: reloadVersion, fitToWindow: fitToWindow, zoom: zoom)

        if fitToWindow {
            if !pdfView.autoScales {
                pdfView.autoScales = true
            }
        } else {
            if pdfView.autoScales {
                pdfView.autoScales = false
            }
            if abs(Double(pdfView.scaleFactor) - zoom) > 0.01 {
                pdfView.scaleFactor = CGFloat(zoom)
            }
        }
    }

    final class Coordinator: NSObject {
        var parent: PDFKitRepresentable
        weak var pdfView: EditablePDFView?
        var lastTabID: UUID?
        var lastURL: URL?
        var lastReloadVersion: Int = -1

        init(_ parent: PDFKitRepresentable) {
            self.parent = parent
        }

        deinit {
            NotificationCenter.default.removeObserver(self)
        }

        @MainActor
        func loadDocumentIfNeeded(tabID: UUID, url: URL, reloadVersion: Int, fitToWindow: Bool, zoom: Double) {
            guard let pdfView = pdfView else { return }
            guard lastTabID != tabID || lastURL != url || lastReloadVersion != reloadVersion else { return }
            lastTabID = tabID
            lastURL = url
            lastReloadVersion = reloadVersion

            let doc = parent.state.pdfDocument(for: tabID, url: url)
            pdfView.document = doc
            if fitToWindow {
                pdfView.autoScales = true
            } else {
                pdfView.autoScales = false
                pdfView.scaleFactor = CGFloat(zoom)
            }
            DispatchQueue.main.async { [weak self] in
                self?.parent.model.resetForDocument(doc)
            }
        }

        @objc func pageDidChange(_ notification: Notification) {
            guard let pdfView = pdfView, let doc = pdfView.document else { return }
            let total = doc.pageCount
            let current: Int
            if let page = pdfView.currentPage {
                current = doc.index(for: page) + 1
            } else {
                current = total > 0 ? 1 : 0
            }
            DispatchQueue.main.async { [weak self] in
                guard let model = self?.parent.model else { return }
                if model.currentPage != current { model.currentPage = current }
                if model.pageCount != total { model.pageCount = total }
            }
        }
    }
}
