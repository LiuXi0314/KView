import AppKit
import Combine
import Foundation
import PDFKit
import SwiftUI

enum ViewMode: String, CaseIterable, Identifiable {
    case editorOnly = "编辑"
    case split = "分栏"
    case previewOnly = "预览"

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .editorOnly: return "square.lefthalf.filled"
        case .split: return "rectangle.split.2x1"
        case .previewOnly: return "eye"
        }
    }
}

enum SidebarTab: String, CaseIterable, Identifiable {
    case files = "目录"
    case outline = "大纲"

    var id: String { rawValue }
}

struct HeadingItem: Identifiable, Equatable {
    let id: Int
    let level: Int
    let title: String
    let lineNumber: Int
    let range: NSRange
}

enum EditorFormatAction: Equatable {
    case bold
    case italic
    case inlineCode
    case link
    case heading
}

enum FileKind: Equatable {
    case markdown
    case code(language: String)
    case image
    case pdf

    var displayLabel: String {
        switch self {
        case .markdown: return "Markdown"
        case .code(let lang): return lang.isEmpty ? "纯文本" : lang.uppercased()
        case .image: return "图片"
        case .pdf: return "PDF"
        }
    }

    var isImage: Bool {
        if case .image = self { return true }
        return false
    }

    var isPDF: Bool {
        if case .pdf = self { return true }
        return false
    }

    /// Non-text binary media (images, PDFs) rendered by dedicated native viewers
    var isBinaryMedia: Bool {
        isImage || isPDF
    }

    var isCode: Bool {
        if case .code = self { return true }
        return false
    }

    var isMarkdown: Bool {
        self == .markdown
    }

    /// JSON / XML / Plist support interactive collapsible tree view
    var isStructuredTree: Bool {
        if case .code(let lang) = self {
            return ["json", "xml", "plist"].contains(lang.lowercased())
        }
        return false
    }

    var supportsSplitPreview: Bool {
        isMarkdown || isStructuredTree
    }

    static func detect(for url: URL?) -> FileKind {
        guard let url = url else { return .markdown }
        let ext = url.pathExtension.lowercased()
        let name = url.lastPathComponent.lowercased()

        if pdfExtensions.contains(ext) {
            return .pdf
        }
        if imageExtensions.contains(ext) {
            return .image
        }
        if markdownExtensions.contains(ext) {
            return .markdown
        }
        if ext.isEmpty {
            if name == "dockerfile" || name == "makefile" { return .code(language: "bash") }
            if name == ".env" || name == ".env.local" || name == ".gitignore" || name == ".editorconfig" {
                return .code(language: "ini")
            }
            if name == ".prettierrc" || name == ".eslintrc" {
                return .code(language: "json")
            }
            return .code(language: "text")
        }
        return .code(language: ext)
    }

    static let markdownExtensions: Set<String> = [
        "md", "markdown", "mdown", "mkd", "mdx"
    ]

    static let pdfExtensions: Set<String> = [
        "pdf"
    ]

    static let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "webp", "svg", "bmp", "tiff", "tif", "heic", "ico"
    ]

    static let codeExtensions: Set<String> = [
        "txt", "log", "json", "yaml", "yml", "toml", "ini", "conf", "env", "plist",
        "swift", "py", "js", "jsx", "ts", "tsx", "mjs", "cjs",
        "html", "htm", "css", "scss", "less", "xml",
        "java", "kt", "kts", "go", "rs", "c", "cc", "cpp", "cxx", "h", "hpp", "m", "mm",
        "rb", "php", "sql", "sh", "bash", "zsh", "fish", "command", "gradle", "cmake", "vue", "svelte"
    ]

    static let allowedExtensionlessNames: Set<String> = [
        "makefile", "dockerfile", "podfile", "gemfile", "rakefile", "license", "readme", "procfile"
    ]

    static let allowedHiddenFiles: Set<String> = [
        ".gitignore", ".env", ".env.local", ".editorconfig", ".prettierrc", ".eslintrc"
    ]
}

struct FileNode: Identifiable, Hashable {
    let id: URL
    let url: URL
    let name: String
    let isDirectory: Bool
    var children: [FileNode]?

    var fileKind: FileKind {
        FileKind.detect(for: url)
    }

    var isMarkdown: Bool {
        fileKind == .markdown
    }

    var isImage: Bool {
        fileKind.isImage
    }
}

struct DocumentTab: Identifiable, Equatable {
    let id: UUID
    var fileURL: URL?
    var fileKind: FileKind
    var text: String
    var isDirty: Bool
    var scrollFraction: Double
    var imageZoom: Double
    var imageFitToWindow: Bool
    var lastKnownModDate: Date?
    var reloadVersion: Int

    init(
        id: UUID = UUID(),
        fileURL: URL? = nil,
        fileKind: FileKind = .markdown,
        text: String = "",
        isDirty: Bool = false,
        scrollFraction: Double = 0.0,
        imageZoom: Double = 1.0,
        imageFitToWindow: Bool = true,
        lastKnownModDate: Date? = nil,
        reloadVersion: Int = 0
    ) {
        self.id = id
        self.fileURL = fileURL
        self.fileKind = fileKind
        self.text = text
        self.isDirty = isDirty
        self.scrollFraction = scrollFraction
        self.imageZoom = imageZoom
        self.imageFitToWindow = imageFitToWindow
        self.lastKnownModDate = lastKnownModDate
        self.reloadVersion = reloadVersion
    }

    var displayName: String {
        fileURL?.lastPathComponent ?? "未命名"
    }
}

@MainActor
final class AppState: ObservableObject {
    @Published var tabs: [DocumentTab]
    @Published var activeTabID: UUID
    @Published var rootFolderURL: URL? {
        didSet {
            if rootFolderURL != oldValue {
                restartDirectoryWatcher()
            }
        }
    }
    @Published var sidebarNodes: [FileNode] = []
    @Published var isSidebarVisible: Bool = true
    @Published var sidebarTab: SidebarTab = .files
    @Published var sidebarFilterQuery: String = ""
    @Published var isQuickOpenVisible: Bool = false
    @Published var viewMode: ViewMode = .split
    @Published var formatRequestID: UUID = UUID()
    @Published var pendingFormatAction: EditorFormatAction?
    @Published var statusMessage: String?
    @Published var isDropTargeted: Bool = false
    @Published var collapsedFolders: Set<URL> = []
    @Published var isWidthPopoverPresented: Bool = false
    @Published var isZoomPopoverPresented: Bool = false
    @Published var outlineJumpTargetRange: NSRange? = nil
    @Published var outlineJumpHeadingIndex: Int = 0
    @Published var outlineJumpRequestID: UUID = UUID()
    @Published var exportPDFRequestID: UUID? = nil
    @Published var exportHTMLRequestID: UUID? = nil
    @Published var isFindBarVisible: Bool = false
    @Published var isReplaceVisible: Bool = false
    @Published var findQuery: String = "" {
        didSet { recomputeFindMatches(resetIndex: true) }
    }
    @Published var replaceQuery: String = ""
    @Published var findCaseSensitive: Bool = false {
        didSet { recomputeFindMatches(resetIndex: true) }
    }
    @Published var findUseRegex: Bool = false {
        didSet { recomputeFindMatches(resetIndex: true) }
    }
    @Published var findMatchRanges: [NSRange] = []
    @Published var findCurrentIndex: Int = 0
    @Published var findJumpRequestID: UUID = UUID()
    @Published var findFocusRequestID: UUID = UUID()
    @Published var sortJSONKeysOnFormat: Bool = false {
        didSet { UserDefaults.standard.set(sortJSONKeysOnFormat, forKey: "kview.sortJSONKeysOnFormat") }
    }
    @Published var theme: AppTheme = .dark {
        didSet {
            UserDefaults.standard.set(theme.rawValue, forKey: "kview.theme")
            applyAppAppearance()
        }
    }
    @Published var isFullPreviewWidth: Bool = true {
        didSet { UserDefaults.standard.set(isFullPreviewWidth, forKey: "kview.isFullPreviewWidth") }
    }
    @Published var previewMaxWidth: Double = 1120 {
        didSet { UserDefaults.standard.set(previewMaxWidth, forKey: "kview.previewMaxWidth") }
    }
    @Published var previewZoom: Double = 1.0 {
        didSet { UserDefaults.standard.set(previewZoom, forKey: "kview.previewZoom") }
    }
    @Published var showLineNumbers: Bool = false {
        didSet { UserDefaults.standard.set(showLineNumbers, forKey: "kview.showLineNumbers") }
    }

    @Published var isPDFSearchVisible: Bool = false
    @Published var pdfSearchFocusID: UUID = UUID()
    @Published var pdfSearchNextID: UUID = UUID()
    @Published var pdfSearchPrevID: UUID = UUID()

    private var pdfDocuments: [UUID: PDFDocument] = [:]
    private var statusClearTask: Task<Void, Never>?
    private var sidebarScanTask: Task<Void, Never>?
    private var directoryWatcher: DirectoryWatcher?
    private var appActiveObserver: NSObjectProtocol?

    init() {
        let initial = DocumentTab(fileURL: nil, fileKind: .markdown, text: AppState.welcomeMarkdown)
        self.tabs = [initial]
        self.activeTabID = initial.id

        let defaults = UserDefaults.standard
        if let savedTheme = defaults.string(forKey: "kview.theme"), let parsed = AppTheme(rawValue: savedTheme) {
            self.theme = parsed
        }
        if defaults.object(forKey: "kview.isFullPreviewWidth") != nil {
            self.isFullPreviewWidth = defaults.bool(forKey: "kview.isFullPreviewWidth")
        }
        if defaults.object(forKey: "kview.sortJSONKeysOnFormat") != nil {
            self.sortJSONKeysOnFormat = defaults.bool(forKey: "kview.sortJSONKeysOnFormat")
        }
        let savedWidth = defaults.double(forKey: "kview.previewMaxWidth")
        if savedWidth >= 600 && savedWidth <= 2400 {
            self.previewMaxWidth = savedWidth
        }
        let savedZoom = defaults.double(forKey: "kview.previewZoom")
        if savedZoom >= 0.5 && savedZoom <= 3.0 {
            self.previewZoom = savedZoom
        }
        if defaults.object(forKey: "kview.showLineNumbers") != nil {
            self.showLineNumbers = defaults.bool(forKey: "kview.showLineNumbers")
        }

        appActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleAutoRefresh()
            }
        }
    }

    deinit {
        directoryWatcher?.stop()
        if let observer = appActiveObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    func toggleTheme() {
        theme = theme.isDark ? .light : .dark
        showToast("已切换为\(theme.label)模式")
    }

    func toggleLineNumbers() {
        showLineNumbers.toggle()
        showToast(showLineNumbers ? "已显示行号" : "已隐藏行号")
    }

    func applyAppAppearance() {
        let appTheme = theme
        DispatchQueue.main.async {
            NSApp.appearance = appTheme.nsAppearance
            for window in NSApp.windows {
                window.appearance = appTheme.nsAppearance
                window.backgroundColor = appTheme.palette.nsWindowBg
            }
        }
    }

    // MARK: - Active Tab Accessors

    var activeTabIndex: Int {
        tabs.firstIndex(where: { $0.id == activeTabID }) ?? 0
    }

    var activeTab: DocumentTab {
        tabs[activeTabIndex]
    }

    var text: String {
        get { activeTab.text }
        set { tabs[activeTabIndex].text = newValue }
    }

    var currentFileURL: URL? {
        get { activeTab.fileURL }
        set { tabs[activeTabIndex].fileURL = newValue }
    }

    var currentFileKind: FileKind {
        get { activeTab.fileKind }
        set { tabs[activeTabIndex].fileKind = newValue }
    }

    var isDirty: Bool {
        get { activeTab.isDirty }
        set { tabs[activeTabIndex].isDirty = newValue }
    }

    var scrollFraction: Double {
        get { activeTab.scrollFraction }
        set { tabs[activeTabIndex].scrollFraction = newValue }
    }

    var imageZoom: Double {
        get { activeTab.imageZoom }
        set { tabs[activeTabIndex].imageZoom = newValue }
    }

    var imageFitToWindow: Bool {
        get { activeTab.imageFitToWindow }
        set { tabs[activeTabIndex].imageFitToWindow = newValue }
    }

    var displayFileName: String {
        activeTab.displayName
    }

    // MARK: - Tab Management

    func selectTab(_ id: UUID) {
        guard tabs.contains(where: { $0.id == id }) else { return }
        activeTabID = id
        if isFindBarVisible {
            recomputeFindMatches(resetIndex: true)
        }
    }

    func selectNextTab() {
        guard tabs.count > 1 else { return }
        let next = (activeTabIndex + 1) % tabs.count
        activeTabID = tabs[next].id
    }

    func selectPreviousTab() {
        guard tabs.count > 1 else { return }
        let prev = (activeTabIndex - 1 + tabs.count) % tabs.count
        activeTabID = tabs[prev].id
    }

    func closeTab(_ id: UUID) {
        guard let idx = tabs.firstIndex(where: { $0.id == id }) else { return }
        let target = tabs[idx]
        if !confirmDiscardIfNeeded(for: target) { return }

        pdfDocuments.removeValue(forKey: target.id)

        if tabs.count == 1 {
            let empty = DocumentTab(fileURL: nil, fileKind: .markdown, text: "")
            tabs = [empty]
            activeTabID = empty.id
            if viewMode == .previewOnly { viewMode = .split }
            return
        }

        let wasActive = (target.id == activeTabID)
        tabs.remove(at: idx)
        if wasActive {
            let newIndex = min(idx, tabs.count - 1)
            activeTabID = tabs[newIndex].id
        }
    }

    func closeActiveTab() {
        closeTab(activeTabID)
    }

    func canCloseLeft(of id: UUID) -> Bool {
        guard let idx = tabs.firstIndex(where: { $0.id == id }) else { return false }
        return idx > 0
    }

    func canCloseRight(of id: UUID) -> Bool {
        guard let idx = tabs.firstIndex(where: { $0.id == id }) else { return false }
        return idx < tabs.count - 1
    }

    func closeTabsToLeft(of id: UUID) {
        guard let idx = tabs.firstIndex(where: { $0.id == id }), idx > 0 else { return }
        let targets = Array(tabs[0..<idx])
        closeMultipleTabs(targets, fallbackActiveID: id)
    }

    func closeTabsToRight(of id: UUID) {
        guard let idx = tabs.firstIndex(where: { $0.id == id }), idx < tabs.count - 1 else { return }
        let targets = Array(tabs[(idx + 1)...])
        closeMultipleTabs(targets, fallbackActiveID: id)
    }

    func closeOtherTabs(keeping id: UUID) {
        let targets = tabs.filter { $0.id != id }
        guard !targets.isEmpty else { return }
        closeMultipleTabs(targets, fallbackActiveID: id)
    }

    func closeAllTabs() {
        closeMultipleTabs(tabs, fallbackActiveID: nil)
    }

    private func closeMultipleTabs(_ targets: [DocumentTab], fallbackActiveID: UUID?) {
        var idsToRemove = Set<UUID>()
        for tab in targets {
            if !confirmDiscardIfNeeded(for: tab) {
                return
            }
            idsToRemove.insert(tab.id)
        }
        for id in idsToRemove { pdfDocuments.removeValue(forKey: id) }
        tabs.removeAll { idsToRemove.contains($0.id) }
        if tabs.isEmpty {
            let empty = DocumentTab(fileURL: nil, fileKind: .markdown, text: "")
            tabs = [empty]
            activeTabID = empty.id
            if viewMode == .previewOnly { viewMode = .split }
            showToast("已关闭全部标签页")
            return
        }
        if !tabs.contains(where: { $0.id == activeTabID }) {
            if let preferred = fallbackActiveID, tabs.contains(where: { $0.id == preferred }) {
                activeTabID = preferred
            } else {
                activeTabID = tabs.last!.id
            }
        }
        showToast("已关闭 \(idsToRemove.count) 个标签页")
    }

    func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func copyFilePath(_ url: URL) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.path, forType: .string)
        showToast("已复制路径")
    }

    func copyRelativePath(_ url: URL) {
        var rel = url.path
        if let root = rootFolderURL?.standardizedFileURL.path {
            let std = url.standardizedFileURL.path
            let prefix = root.hasSuffix("/") ? root : root + "/"
            if std.hasPrefix(prefix) {
                rel = String(std.dropFirst(prefix.count))
            }
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(rel, forType: .string)
        showToast("已复制相对路径")
    }

    func copyFileName(_ url: URL) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.lastPathComponent, forType: .string)
        showToast("已复制文件名")
    }

    func copyFileToClipboard(_ url: URL) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([url as NSURL])
        showToast("已复制 \(url.lastPathComponent)")
    }

    // MARK: - Outline (TOC), Quick Open & Sidebar File Management

    var outlineHeadings: [HeadingItem] {
        guard currentFileKind.isMarkdown, !text.isEmpty else { return [] }
        var items: [HeadingItem] = []
        let nsText = text as NSString
        var idx = 0
        var lineNum = 1
        var inFence = false
        var headingIdx = 0

        while idx < nsText.length {
            let lineRange = nsText.lineRange(for: NSRange(location: idx, length: 0))
            let rawLine = nsText.substring(with: lineRange)
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)

            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                inFence.toggle()
            } else if !inFence, trimmed.hasPrefix("#") {
                var hashes = 0
                for ch in trimmed {
                    if ch == "#" { hashes += 1 } else { break }
                }
                if hashes >= 1 && hashes <= 6 {
                    let rest = trimmed.dropFirst(hashes)
                    if rest.first == " " || rest.first == "\t" {
                        let cleanTitle = rest.trimmingCharacters(in: .whitespaces)
                            .replacingOccurrences(of: #"\s+#+\s*$"#, with: "", options: .regularExpression)
                        if !cleanTitle.isEmpty {
                            items.append(HeadingItem(
                                id: headingIdx,
                                level: hashes,
                                title: cleanTitle,
                                lineNumber: lineNum,
                                range: lineRange
                            ))
                            headingIdx += 1
                        }
                    }
                }
            }

            lineNum += 1
            let next = NSMaxRange(lineRange)
            if next <= idx { break }
            idx = next
        }
        return items
    }

    func jumpToHeading(_ item: HeadingItem) {
        outlineJumpTargetRange = item.range
        outlineJumpHeadingIndex = item.id
        outlineJumpRequestID = UUID()
    }

    func toggleOutlineTab() {
        if !isSidebarVisible {
            isSidebarVisible = true
            sidebarTab = .outline
        } else if sidebarTab == .outline {
            sidebarTab = .files
        } else {
            sidebarTab = .outline
        }
    }

    func openQuickOpen() {
        isQuickOpenVisible = true
    }

    func closeQuickOpen() {
        isQuickOpenVisible = false
    }

    var allSidebarFiles: [FileNode] {
        var result: [FileNode] = []
        func walk(_ nodes: [FileNode]) {
            for n in nodes {
                if n.isDirectory {
                    if let c = n.children { walk(c) }
                } else {
                    result.append(n)
                }
            }
        }
        walk(sidebarNodes)
        return result
    }

    var filteredSidebarNodes: [FileNode] {
        let q = sidebarFilterQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return sidebarNodes }
        func filter(_ nodes: [FileNode]) -> [FileNode] {
            var out: [FileNode] = []
            for n in nodes {
                if n.isDirectory {
                    let matchedChildren = filter(n.children ?? [])
                    if n.name.lowercased().contains(q) || !matchedChildren.isEmpty {
                        var copy = n
                        copy.children = matchedChildren.isEmpty ? n.children : matchedChildren
                        out.append(copy)
                    }
                } else if n.name.lowercased().contains(q) {
                    out.append(n)
                }
            }
            return out
        }
        return filter(sidebarNodes)
    }

    func relativePath(for url: URL) -> String {
        guard let root = rootFolderURL?.standardizedFileURL.path else { return url.lastPathComponent }
        let std = url.standardizedFileURL.path
        let prefix = root.hasSuffix("/") ? root : root + "/"
        if std.hasPrefix(prefix) {
            return String(std.dropFirst(prefix.count))
        }
        return url.lastPathComponent
    }

    func renameFileOrFolder(_ url: URL) {
        let alert = NSAlert()
        alert.messageText = "重命名「\(url.lastPathComponent)」"
        alert.informativeText = "输入新的名称："
        alert.addButton(withTitle: "重命名")
        alert.addButton(withTitle: "取消")

        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        input.stringValue = url.lastPathComponent
        alert.accessoryView = input
        alert.window.initialFirstResponder = input

        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let newName = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newName.isEmpty, newName != url.lastPathComponent, !newName.contains("/") else { return }

        let destURL = url.deletingLastPathComponent().appendingPathComponent(newName)
        do {
            try FileManager.default.moveItem(at: url, to: destURL)
            for i in tabs.indices {
                if tabs[i].fileURL == url {
                    tabs[i].fileURL = destURL
                    tabs[i].fileKind = FileKind.detect(for: destURL)
                } else if let tabURL = tabs[i].fileURL, tabURL.path.hasPrefix(url.path + "/") {
                    let suffix = String(tabURL.path.dropFirst(url.path.count))
                    tabs[i].fileURL = URL(fileURLWithPath: destURL.path + suffix)
                }
            }
            refreshSidebar()
            showToast("已重命名为 \(newName)")
        } catch {
            showToast("重命名失败：\(error.localizedDescription)")
        }
    }

    func newFolderInDirectory(_ parentURL: URL?) {
        guard let base = parentURL ?? rootFolderURL else { return }
        let alert = NSAlert()
        alert.messageText = "新建文件夹"
        alert.informativeText = "将在「\(base.lastPathComponent)」下创建："
        alert.addButton(withTitle: "创建")
        alert.addButton(withTitle: "取消")

        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        input.stringValue = "新文件夹"
        alert.accessoryView = input
        alert.window.initialFirstResponder = input

        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains("/") else { return }

        let dest = base.appendingPathComponent(name)
        do {
            try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
            refreshSidebar()
            showToast("已创建文件夹 \(name)")
        } catch {
            showToast("创建失败：\(error.localizedDescription)")
        }
    }

    func moveToTrash(_ url: URL) {
        let alert = NSAlert()
        alert.messageText = "确定将「\(url.lastPathComponent)」移到废纸篓？"
        alert.informativeText = "可在系统废纸篓中恢复。"
        alert.alertStyle = .warning
        let deleteBtn = alert.addButton(withTitle: "移到废纸篓")
        deleteBtn.hasDestructiveAction = true
        deleteBtn.keyEquivalent = ""
        let cancelBtn = alert.addButton(withTitle: "取消")
        cancelBtn.keyEquivalent = "\r"
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        do {
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
            let stdPath = url.standardizedFileURL.path
            let folderPrefix = stdPath.hasSuffix("/") ? stdPath : stdPath + "/"
            let affectedIDs = tabs.compactMap { tab -> UUID? in
                guard let tabURL = tab.fileURL?.standardizedFileURL else { return nil }
                return (tabURL.path == stdPath || tabURL.path.hasPrefix(folderPrefix)) ? tab.id : nil
            }
            for id in affectedIDs {
                if let idx = tabs.firstIndex(where: { $0.id == id }) {
                    tabs[idx].isDirty = false
                    closeTab(id)
                }
            }
            refreshSidebar()
            showToast("已移到废纸篓：\(url.lastPathComponent)")
        } catch {
            showToast("删除失败：\(error.localizedDescription)")
        }
    }

    // MARK: - Document Export

    func exportPreviewAsPDF() {
        guard currentFileKind.supportsSplitPreview else {
            showToast("当前文件不支持导出 PDF")
            return
        }
        if viewMode == .editorOnly { viewMode = .split }
        exportPDFRequestID = UUID()
    }

    func exportPreviewAsHTML() {
        guard currentFileKind.supportsSplitPreview else {
            showToast("当前文件不支持导出 HTML")
            return
        }
        if viewMode == .editorOnly { viewMode = .split }
        exportHTMLRequestID = UUID()
    }

    func pdfDocument(for tabID: UUID, url: URL) -> PDFDocument? {
        if let cached = pdfDocuments[tabID] {
            return cached
        }
        guard let doc = PDFDocument(url: url) else { return nil }
        pdfDocuments[tabID] = doc
        return doc
    }

    func markPDFDirty(tabID: UUID) {
        if let idx = tabs.firstIndex(where: { $0.id == tabID }), !tabs[idx].isDirty {
            tabs[idx].isDirty = true
        }
    }

    func confirmCloseAllDirtyTabs() -> Bool {
        let dirtyTabs = tabs.filter { $0.isDirty && !$0.fileKind.isImage }
        for tab in dirtyTabs {
            if !confirmDiscardIfNeeded(for: tab) {
                return false
            }
        }
        return true
    }

    private func shouldReuseCurrentPlaceholderTab() -> Bool {
        guard tabs.count == 1 else { return false }
        let only = tabs[0]
        return only.fileURL == nil && !only.isDirty && (only.text.isEmpty || only.text == AppState.welcomeMarkdown)
    }

    // MARK: - Preview Width

    var effectivePreviewMaxWidth: Double {
        isFullPreviewWidth ? 0 : previewMaxWidth
    }

    var previewWidthLabel: String {
        isFullPreviewWidth ? "满宽" : "\(Int(previewMaxWidth))px"
    }

    func setPreviewWidth(_ px: Double) {
        isFullPreviewWidth = false
        previewMaxWidth = min(max(px, 600), 2000)
    }

    func setFullPreviewWidth(_ enabled: Bool) {
        isFullPreviewWidth = enabled
        showToast(enabled ? "预览已设为满宽" : "预览行宽：\(Int(previewMaxWidth))px")
    }

    func widenPreview() {
        if isFullPreviewWidth {
            showToast("当前已是满宽")
            return
        }
        let next = previewMaxWidth + 120
        if next > 1800 {
            setFullPreviewWidth(true)
        } else {
            previewMaxWidth = next
            showToast("预览行宽：\(Int(previewMaxWidth))px")
        }
    }

    func narrowPreview() {
        if isFullPreviewWidth {
            isFullPreviewWidth = false
            previewMaxWidth = 1440
        } else {
            previewMaxWidth = max(600, previewMaxWidth - 120)
        }
        showToast("预览行宽：\(Int(previewMaxWidth))px")
    }

    func toggleFullPreviewWidth() {
        setFullPreviewWidth(!isFullPreviewWidth)
    }

    // MARK: - Preview Zoom

    var previewZoomLabel: String {
        "\(Int(round(previewZoom * 100)))%"
    }

    func setPreviewZoom(_ value: Double, showFeedback: Bool = false) {
        let clamped = min(max(round(value * 20) / 20, 0.5), 3.0)
        previewZoom = clamped
        if showFeedback {
            showToast("预览缩放：\(previewZoomLabel)")
        }
    }

    func stepPreviewZoom(by delta: Double) {
        if currentFileKind.isBinaryMedia {
            imageFitToWindow = false
            imageZoom = min(max(imageZoom + delta, 0.2), 4.0)
            return
        }
        let next = min(max(previewZoom + delta, 0.5), 3.0)
        previewZoom = round(next * 100) / 100
    }

    func zoomInPreview() {
        if currentFileKind.isBinaryMedia {
            imageFitToWindow = false
            imageZoom = min(4.0, round((imageZoom + 0.2) * 10) / 10)
            let label = currentFileKind.isPDF ? "PDF 缩放" : "图片缩放"
            showToast("\(label)：\(Int(round(imageZoom * 100)))%")
            return
        }
        setPreviewZoom(previewZoom + 0.1, showFeedback: true)
    }

    func zoomOutPreview() {
        if currentFileKind.isBinaryMedia {
            imageFitToWindow = false
            imageZoom = max(0.2, round((imageZoom - 0.2) * 10) / 10)
            let label = currentFileKind.isPDF ? "PDF 缩放" : "图片缩放"
            showToast("\(label)：\(Int(round(imageZoom * 100)))%")
            return
        }
        setPreviewZoom(previewZoom - 0.1, showFeedback: true)
    }

    func resetPreviewZoom() {
        if currentFileKind.isBinaryMedia {
            imageFitToWindow = true
            imageZoom = 1.0
            showToast(currentFileKind.isPDF ? "PDF 已适应窗口" : "图片已适应窗口")
            return
        }
        setPreviewZoom(1.0, showFeedback: true)
    }

    // MARK: - Counts & Editing

    var wordCount: Int {
        let current = text
        var count = 0
        var inLatinWord = false
        for scalar in current.unicodeScalars {
            if scalar.value >= 0x4E00 && scalar.value <= 0x9FFF {
                count += 1
                inLatinWord = false
            } else if CharacterSet.alphanumerics.contains(scalar) {
                if !inLatinWord {
                    count += 1
                    inLatinWord = true
                }
            } else {
                inLatinWord = false
            }
        }
        return count
    }

    var lineCount: Int {
        if text.isEmpty { return 0 }
        return text.components(separatedBy: .newlines).count
    }

    var characterCount: Int {
        text.count
    }

    func updateText(_ newValue: String) {
        let idx = activeTabIndex
        guard newValue != tabs[idx].text else { return }
        tabs[idx].text = newValue
        tabs[idx].isDirty = true
        if isFindBarVisible {
            recomputeFindMatches(resetIndex: false)
        }
    }

    // MARK: - IDE Find & Replace

    var activeFindRange: NSRange? {
        guard isFindBarVisible, !findMatchRanges.isEmpty else { return nil }
        let safeIdx = min(max(findCurrentIndex, 0), findMatchRanges.count - 1)
        return findMatchRanges[safeIdx]
    }

    func openFindBar(showReplace: Bool = false) {
        if currentFileKind.isPDF {
            isPDFSearchVisible = true
            pdfSearchFocusID = UUID()
            return
        }
        guard !currentFileKind.isBinaryMedia else { return }
        isFindBarVisible = true
        if showReplace { isReplaceVisible = true }
        findFocusRequestID = UUID()
        recomputeFindMatches(resetIndex: false)
    }

    func closeFindBar() {
        isFindBarVisible = false
        isPDFSearchVisible = false
        findMatchRanges = []
        findCurrentIndex = 0
    }

    func recomputeFindMatches(resetIndex: Bool) {
        guard isFindBarVisible, !findQuery.isEmpty, !currentFileKind.isBinaryMedia else {
            findMatchRanges = []
            findCurrentIndex = 0
            return
        }
        let source = text
        let nsSource = source as NSString
        let fullRange = NSRange(location: 0, length: nsSource.length)
        var matches: [NSRange] = []

        if findUseRegex {
            let opts: NSRegularExpression.Options = findCaseSensitive ? [] : [.caseInsensitive]
            if let regex = try? NSRegularExpression(pattern: findQuery, options: opts) {
                regex.enumerateMatches(in: source, options: [], range: fullRange) { m, _, stop in
                    if let r = m?.range, r.length > 0 {
                        matches.append(r)
                        if matches.count >= 5000 { stop.pointee = true }
                    }
                }
            }
        } else {
            let opts: NSString.CompareOptions = findCaseSensitive ? [] : [.caseInsensitive]
            var searchRange = fullRange
            while searchRange.location < nsSource.length && matches.count < 5000 {
                let found = nsSource.range(of: findQuery, options: opts, range: searchRange)
                if found.location == NSNotFound || found.length == 0 { break }
                matches.append(found)
                let nextLoc = found.location + found.length
                searchRange = NSRange(location: nextLoc, length: nsSource.length - nextLoc)
            }
        }

        findMatchRanges = matches
        if matches.isEmpty {
            findCurrentIndex = 0
        } else if resetIndex {
            findCurrentIndex = 0
            findJumpRequestID = UUID()
        } else {
            findCurrentIndex = min(findCurrentIndex, matches.count - 1)
        }
    }

    func findNext() {
        if currentFileKind.isPDF {
            if !isPDFSearchVisible { openFindBar(showReplace: false); return }
            pdfSearchNextID = UUID()
            return
        }
        if !isFindBarVisible { openFindBar(showReplace: false); return }
        guard !findMatchRanges.isEmpty else { return }
        findCurrentIndex = (findCurrentIndex + 1) % findMatchRanges.count
        findJumpRequestID = UUID()
    }

    func findPrevious() {
        if currentFileKind.isPDF {
            if !isPDFSearchVisible { openFindBar(showReplace: false); return }
            pdfSearchPrevID = UUID()
            return
        }
        if !isFindBarVisible { openFindBar(showReplace: false); return }
        guard !findMatchRanges.isEmpty else { return }
        findCurrentIndex = (findCurrentIndex - 1 + findMatchRanges.count) % findMatchRanges.count
        findJumpRequestID = UUID()
    }

    func replaceCurrentMatch() {
        guard let range = activeFindRange else { return }
        let nsText = text as NSString
        guard range.location + range.length <= nsText.length else { return }
        let replacement: String
        if findUseRegex {
            let opts: NSRegularExpression.Options = findCaseSensitive ? [] : [.caseInsensitive]
            if let regex = try? NSRegularExpression(pattern: findQuery, options: opts) {
                let matchedStr = nsText.substring(with: range)
                replacement = regex.stringByReplacingMatches(in: matchedStr, options: [], range: NSRange(location: 0, length: (matchedStr as NSString).length), withTemplate: replaceQuery)
            } else {
                replacement = replaceQuery
            }
        } else {
            replacement = replaceQuery
        }
        let updated = nsText.replacingCharacters(in: range, with: replacement)
        let idx = activeTabIndex
        tabs[idx].text = updated
        tabs[idx].isDirty = true
        recomputeFindMatches(resetIndex: false)
        if !findMatchRanges.isEmpty {
            findJumpRequestID = UUID()
        }
        showToast("已替换 1 处")
    }

    func replaceAllMatches() {
        guard !findMatchRanges.isEmpty else { return }
        let count = findMatchRanges.count
        let updated: String
        if findUseRegex {
            let opts: NSRegularExpression.Options = findCaseSensitive ? [] : [.caseInsensitive]
            guard let regex = try? NSRegularExpression(pattern: findQuery, options: opts) else { return }
            let fullRange = NSRange(location: 0, length: (text as NSString).length)
            updated = regex.stringByReplacingMatches(in: text, options: [], range: fullRange, withTemplate: replaceQuery)
        } else {
            let mutable = NSMutableString(string: text)
            for range in findMatchRanges.reversed() {
                mutable.replaceCharacters(in: range, with: replaceQuery)
            }
            updated = mutable as String
        }
        let idx = activeTabIndex
        tabs[idx].text = updated
        tabs[idx].isDirty = true
        recomputeFindMatches(resetIndex: true)
        showToast("已批量替换 \(count) 处")
    }

    func triggerFormat(_ action: EditorFormatAction) {
        pendingFormatAction = action
        formatRequestID = UUID()
    }

    func formatCurrentCode(sortKeysOverride: Bool? = nil) {
        guard !currentFileKind.isBinaryMedia else { return }
        var lang: String
        switch currentFileKind {
        case .markdown: lang = "md"
        case .code(let l): lang = l
        case .image, .pdf: return
        }
        // If user pasted JSON or XML into an untitled tab, detect it automatically and enable tree view!
        if currentFileURL == nil && currentFileKind.isMarkdown {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if (trimmed.hasPrefix("{") && trimmed.hasSuffix("}")) || (trimmed.hasPrefix("[") && trimmed.hasSuffix("]")) {
                if let data = trimmed.data(using: .utf8),
                   (try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])) != nil {
                    lang = "json"
                    tabs[activeTabIndex].fileKind = .code(language: "json")
                }
            } else if trimmed.hasPrefix("<") && trimmed.hasSuffix(">") && !trimmed.hasPrefix("<!--") {
                lang = "xml"
                tabs[activeTabIndex].fileKind = .code(language: "xml")
            }
        }
        let shouldSort = sortKeysOverride ?? sortJSONKeysOnFormat
        let result = CodeFormatter.format(text, language: lang, sortJSONKeys: shouldSort)
        if result.formatted != text {
            let idx = activeTabIndex
            tabs[idx].text = result.formatted
            tabs[idx].isDirty = true
            showToast("已格式化 \(result.label)")
        } else {
            showToast("格式已整齐")
        }
    }

    func showToast(_ message: String) {
        statusMessage = message
        statusClearTask?.cancel()
        statusClearTask = Task {
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            if !Task.isCancelled {
                statusMessage = nil
            }
        }
    }

    private func confirmDiscardIfNeeded(for tab: DocumentTab) -> Bool {
        guard tab.isDirty && !tab.fileKind.isImage else { return true }
        let alert = NSAlert()
        alert.messageText = "「\(tab.displayName)」有未保存的更改"
        alert.informativeText = "关闭前是否先保存更改？"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "保存")
        alert.addButton(withTitle: "不保存")
        alert.addButton(withTitle: "取消")
        let response = alert.runModal()
        switch response {
        case .alertFirstButtonReturn:
            activeTabID = tab.id
            return saveDocument()
        case .alertSecondButtonReturn:
            return true
        default:
            return false
        }
    }

    // MARK: - File Operations

    func newDocument() {
        let newTab = DocumentTab(fileURL: nil, fileKind: .markdown, text: "")
        tabs.append(newTab)
        activeTabID = newTab.id
        if viewMode == .previewOnly {
            viewMode = .split
        }
        showToast("已新建空标签页")
    }

    func newEmptyFileInFolder() {
        let panel = NSSavePanel()
        panel.title = "新建空文件"
        panel.message = "输入文件名（支持 .md / .json / .xml / .swift / .py 等任意后缀）"
        panel.nameFieldStringValue = "untitled.md"
        panel.canCreateDirectories = true
        if let root = rootFolderURL {
            panel.directoryURL = root
        }
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try "".write(to: url, atomically: true, encoding: .utf8)
                let newTab = DocumentTab(
                    fileURL: url,
                    fileKind: FileKind.detect(for: url),
                    text: "",
                    isDirty: false,
                    lastKnownModDate: Self.modificationDate(for: url)
                )
                if shouldReuseCurrentPlaceholderTab() {
                    tabs[0] = newTab
                } else {
                    tabs.append(newTab)
                }
                activeTabID = newTab.id
                if newTab.fileKind.supportsSplitPreview && viewMode == .previewOnly {
                    viewMode = .split
                }
                let parent = url.deletingLastPathComponent()
                if rootFolderURL == nil {
                    rootFolderURL = parent
                }
                refreshSidebar()
                showToast("已创建空文件 \(url.lastPathComponent)")
            } catch {
                showToast("创建失败：\(error.localizedDescription)")
            }
        }
    }

    func openFilePanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.message = "选择 Markdown、代码、JSON/XML、图片文件或文件夹"
        if panel.runModal() == .OK {
            for url in panel.urls {
                handleOpen(url: url)
            }
        }
    }

    func openFolderPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "选择要在左侧目录中打开的文件夹"
        if panel.runModal() == .OK, let url = panel.url {
            openFolder(url: url)
        }
    }

    func handleOpen(url: URL) {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return }
        if isDir.boolValue {
            openFolder(url: url)
        } else {
            openFile(url: url)
        }
    }

    func openFile(url: URL) {
        if let existing = tabs.first(where: { $0.fileURL == url }) {
            activeTabID = existing.id
            return
        }

        let kind = FileKind.detect(for: url)
        let newTab: DocumentTab

        let modDate = Self.modificationDate(for: url)
        if kind.isBinaryMedia {
            newTab = DocumentTab(
                fileURL: url,
                fileKind: kind,
                text: "",
                isDirty: false,
                imageZoom: 1.0,
                imageFitToWindow: true,
                lastKnownModDate: modDate
            )
        } else {
            do {
                let content = try Self.readTextFile(at: url)
                newTab = DocumentTab(
                    fileURL: url,
                    fileKind: kind,
                    text: content,
                    isDirty: false,
                    lastKnownModDate: modDate
                )
            } catch {
                showToast("无法读取文件：\(error.localizedDescription)")
                return
            }
        }

        if shouldReuseCurrentPlaceholderTab() {
            tabs[0] = newTab
        } else {
            tabs.append(newTab)
        }
        activeTabID = newTab.id
        if newTab.fileKind.isStructuredTree && viewMode == .editorOnly {
            viewMode = .split
        }

        let parent = url.deletingLastPathComponent()
        if rootFolderURL == nil || !url.path.hasPrefix(rootFolderURL!.path) {
            rootFolderURL = parent
            refreshSidebar()
        }
        if kind.isPDF {
            showToast("预览 PDF \(url.lastPathComponent)")
        } else if kind.isImage {
            showToast("预览图片 \(url.lastPathComponent)")
        } else {
            showToast("已打开 \(url.lastPathComponent)")
        }
    }

    func openFolder(url: URL) {
        rootFolderURL = url
        isSidebarVisible = true
        refreshSidebar()
        showToast("已打开目录 \(url.lastPathComponent)")
    }

    @discardableResult
    func saveDocument() -> Bool {
        let idx = activeTabIndex
        if tabs[idx].fileKind.isPDF {
            guard let url = tabs[idx].fileURL else { return saveDocumentAs() }
            guard let doc = pdfDocuments[tabs[idx].id] else { return true }
            if doc.write(to: url) {
                tabs[idx].isDirty = false
                tabs[idx].lastKnownModDate = Self.modificationDate(for: url)
                showToast("已保存 PDF \(url.lastPathComponent)")
                return true
            } else {
                showToast("保存 PDF 失败，请检查文件权限")
                return false
            }
        }
        guard !tabs[idx].fileKind.isImage else { return true }
        if let url = tabs[idx].fileURL {
            do {
                try tabs[idx].text.write(to: url, atomically: true, encoding: .utf8)
                tabs[idx].isDirty = false
                tabs[idx].fileKind = FileKind.detect(for: url)
                tabs[idx].lastKnownModDate = Self.modificationDate(for: url)
                showToast("已保存 \(url.lastPathComponent)")
                return true
            } catch {
                showToast("保存失败：\(error.localizedDescription)")
                return false
            }
        } else {
            return saveDocumentAs()
        }
    }

    @discardableResult
    func saveDocumentAs() -> Bool {
        let idx = activeTabIndex
        guard !tabs[idx].fileKind.isImage else { return true }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = tabs[idx].fileURL?.lastPathComponent ?? (tabs[idx].fileKind.isPDF ? "Untitled.pdf" : "Untitled.md")
        if tabs[idx].fileKind.isPDF {
            panel.allowedContentTypes = [.pdf]
        }
        panel.canCreateDirectories = true
        if let root = rootFolderURL {
            panel.directoryURL = root
        }
        if panel.runModal() == .OK, let url = panel.url {
            if tabs[idx].fileKind.isPDF {
                guard let doc = pdfDocuments[tabs[idx].id] else { return false }
                if doc.write(to: url) {
                    tabs[idx].fileURL = url
                    tabs[idx].isDirty = false
                    tabs[idx].lastKnownModDate = Self.modificationDate(for: url)
                    let parent = url.deletingLastPathComponent()
                    if rootFolderURL == nil { rootFolderURL = parent }
                    refreshSidebar()
                    showToast("已另存为 \(url.lastPathComponent)")
                    return true
                } else {
                    showToast("另存 PDF 失败")
                    return false
                }
            }
            tabs[idx].fileURL = url
            tabs[idx].fileKind = FileKind.detect(for: url)
            let ok = saveDocument()
            if ok {
                let parent = url.deletingLastPathComponent()
                if rootFolderURL == nil {
                    rootFolderURL = parent
                }
                refreshSidebar()
            }
            return ok
        }
        return false
    }

    private static func readTextFile(at url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        if let utf8 = String(data: data, encoding: .utf8) { return utf8 }
        if let utf16 = String(data: data, encoding: .utf16) { return utf16 }
        let gb18030 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        if let gb = String(data: data, encoding: gb18030) { return gb }
        if let latin1 = String(data: data, encoding: .isoLatin1) { return latin1 }
        throw NSError(domain: "KView", code: 1, userInfo: [NSLocalizedDescriptionKey: "不支持的文件编码"])
    }

    private static func modificationDate(for url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate]) as? Date
    }

    private func restartDirectoryWatcher() {
        directoryWatcher?.stop()
        directoryWatcher = nil
        guard let root = rootFolderURL else { return }
        let watcher = DirectoryWatcher(url: root, debounceInterval: 0.2) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleAutoRefresh()
            }
        }
        watcher.start()
        directoryWatcher = watcher
    }

    private func handleAutoRefresh() {
        refreshSidebar()
        reloadUnmodifiedOpenTabs()
    }

    private func reloadUnmodifiedOpenTabs() {
        for idx in tabs.indices {
            guard let url = tabs[idx].fileURL, !tabs[idx].isDirty else { continue }
            guard let diskModDate = Self.modificationDate(for: url) else { continue }
            if tabs[idx].lastKnownModDate == diskModDate { continue }

            tabs[idx].lastKnownModDate = diskModDate
            if tabs[idx].fileKind.isBinaryMedia {
                if tabs[idx].fileKind.isPDF {
                    pdfDocuments.removeValue(forKey: tabs[idx].id)
                }
                tabs[idx].reloadVersion += 1
            } else if let updated = try? Self.readTextFile(at: url), updated != tabs[idx].text {
                tabs[idx].text = updated
                if tabs[idx].id == activeTabID && isFindBarVisible {
                    recomputeFindMatches(resetIndex: false)
                }
            }
        }
    }

    func refreshSidebar() {
        sidebarScanTask?.cancel()
        guard let root = rootFolderURL else {
            if !sidebarNodes.isEmpty { sidebarNodes = [] }
            return
        }
        sidebarScanTask = Task { [weak self] in
            let nodes = await Task.detached(priority: .userInitiated) {
                var budget = 2500
                return Self.buildTree(at: root, depth: 0, remainingBudget: &budget)
            }.value
            if Task.isCancelled { return }
            guard let self = self else { return }
            if self.sidebarNodes != nodes {
                self.sidebarNodes = nodes
            }
        }
    }

    nonisolated private static func buildTree(at directory: URL, depth: Int, remainingBudget: inout Int) -> [FileNode] {
        guard depth < 6, remainingBudget > 0 else { return [] }
        let fm = FileManager.default
        let ignoredNames: Set<String> = [
            ".git", ".build", ".swiftpm", "node_modules", ".DS_Store", "DerivedData", "Pods", "dist", "build", "__pycache__", ".venv"
        ]

        guard let items = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .isHiddenKey],
            options: []
        ) else {
            return []
        }

        var dirs: [FileNode] = []
        var files: [FileNode] = []

        for item in items {
            if remainingBudget <= 0 { break }
            let name = item.lastPathComponent
            let lowerName = name.lowercased()
            if ignoredNames.contains(name) || name.hasSuffix(".app") { continue }

            let resourceValues = try? item.resourceValues(forKeys: [.isDirectoryKey])
            let isDir = resourceValues?.isDirectory ?? false

            if name.hasPrefix(".") {
                if isDir || !FileKind.allowedHiddenFiles.contains(lowerName) {
                    continue
                }
            }

            if isDir {
                let sub = buildTree(at: item, depth: depth + 1, remainingBudget: &remainingBudget)
                if !sub.isEmpty {
                    dirs.append(FileNode(id: item, url: item, name: name, isDirectory: true, children: sub))
                }
            } else {
                let ext = item.pathExtension.lowercased()
                let isSupported = FileKind.markdownExtensions.contains(ext)
                    || FileKind.codeExtensions.contains(ext)
                    || FileKind.imageExtensions.contains(ext)
                    || FileKind.pdfExtensions.contains(ext)
                    || FileKind.allowedExtensionlessNames.contains(lowerName)
                    || FileKind.allowedHiddenFiles.contains(lowerName)
                if isSupported {
                    remainingBudget -= 1
                    files.append(FileNode(id: item, url: item, name: name, isDirectory: false, children: nil))
                }
            }
        }

        dirs.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        files.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return dirs + files
    }

    static let welcomeMarkdown = """
    # KView

    极简 **macOS 原生 Markdown、JSON/XML 树视图、代码与图片预览编辑器**。

    ## 常用快捷键

    | 操作 | 快捷键 | 说明 |
    | :--- | :--- | :--- |
    | 新建空标签 / 关闭标签 | `⌘ T` / `⌘ W` | 顶部多标签自由切换（`⇧⌘[` / `⇧⌘]`） |
    | 深色 / 浅色切换 | `⇧⌘ L` | 柔和 One Dark 与清透浅色无缝切换 |
    | 代码格式化 | `⇧⌥ F` | 默认保持原键顺序，支持 `⌘ Z` 撤销 |
    | JSON / XML 节点树 | `⌘ 1` / `⌘ 2` / `⌘ 3` | 支持节点展开/收起、搜索与路径复制 |
    | 调节预览行宽 | `⌘ [` / `⌘ ]` / `⌘ 0` | 收窄 / 加宽 / 一键满宽 |

    ## UML 类图预览（Mermaid & PlantUML）

    ```mermaid
    classDiagram
        class Document {
            +String title
            +URL filePath
            +open() Bool
            +save() Bool
        }
        class MarkdownDoc {
            +String rawText
            +renderHTML() String
        }
        class StructuredDoc {
            +String format
            +expandAll() Void
        }
        Document <|-- MarkdownDoc : extends
        Document <|-- StructuredDoc : extends
    ```
    """
}
