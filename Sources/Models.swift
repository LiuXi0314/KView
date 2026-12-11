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

enum PresentationSplitMode: String, CaseIterable, Identifiable {
    case auto = "智能分页"
    case hr = "按 --- 分页"
    case heading = "按标题分页"
    case continuous = "连续滚屏"

    var id: String { rawValue }

    var jsValue: String {
        switch self {
        case .auto: return "auto"
        case .hr: return "hr"
        case .heading: return "heading"
        case .continuous: return "continuous"
        }
    }

    var shortHint: String {
        switch self {
        case .auto: return "优先按 --- 分隔符，无则按 H1/H2"
        case .hr: return "仅按 --- / *** / ___ 分页"
        case .heading: return "按一级/二级标题分页"
        case .continuous: return "大字号全屏连续滚屏串讲"
        }
    }
}

enum PresentationMenuAction: Equatable {
    case toggleOverview
    case toggleLaser
    case toggleBlackout
    case toggleHUDLock
}

struct PresentationMenuCommand: Equatable {
    let id: UUID = UUID()
    let action: PresentationMenuAction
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
        isMarkdown || isCode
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

enum SplitPaneSlot: String, CaseIterable, Identifiable {
    case primary
    case secondary

    var id: String { rawValue }

    var opposite: SplitPaneSlot {
        self == .primary ? .secondary : .primary
    }
}

enum SplitOrientation: String, CaseIterable, Identifiable {
    case horizontal = "左右并排"
    case vertical = "上下堆叠"

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .horizontal: return "rectangle.split.2x1"
        case .vertical: return "rectangle.split.1x2"
        }
    }

    var toggled: SplitOrientation {
        self == .horizontal ? .vertical : .horizontal
    }
}

struct PaneDocument: Identifiable, Equatable {
    let id: UUID
    var fileURL: URL?
    var fileKind: FileKind
    var text: String {
        didSet {
            if oldValue != text {
                textVersion &+= 1
            }
        }
    }
    var textVersion: Int = 0
    var isDirty: Bool
    var viewMode: ViewMode
    var scrollFraction: Double
    var imageZoom: Double
    var imageFitToWindow: Bool
    var lastKnownModDate: Date?
    var reloadVersion: Int
    var externalReloadVersion: Int

    init(
        id: UUID = UUID(),
        fileURL: URL? = nil,
        fileKind: FileKind = .markdown,
        text: String = "",
        isDirty: Bool = false,
        viewMode: ViewMode = .previewOnly,
        scrollFraction: Double = 0.0,
        imageZoom: Double = 1.0,
        imageFitToWindow: Bool = true,
        lastKnownModDate: Date? = nil,
        reloadVersion: Int = 0,
        externalReloadVersion: Int = 0
    ) {
        self.id = id
        self.fileURL = fileURL
        self.fileKind = fileKind
        self.text = text
        self.isDirty = isDirty
        self.viewMode = viewMode
        self.scrollFraction = scrollFraction
        self.imageZoom = imageZoom
        self.imageFitToWindow = imageFitToWindow
        self.lastKnownModDate = lastKnownModDate
        self.reloadVersion = reloadVersion
        self.externalReloadVersion = externalReloadVersion
    }

    var displayName: String {
        fileURL?.lastPathComponent ?? "未命名"
    }
}

struct DocumentTab: Identifiable, Equatable {
    let id: UUID
    var primary: PaneDocument
    var secondary: PaneDocument?
    var isSplitPickerPresented: Bool
    var pickerTargetSlot: SplitPaneSlot
    var focusedSlot: SplitPaneSlot
    var splitOrientation: SplitOrientation
    var splitRatio: Double
    var isLinkedScrollEnabled: Bool

    init(
        id: UUID = UUID(),
        primary: PaneDocument,
        secondary: PaneDocument? = nil,
        isSplitPickerPresented: Bool = false,
        pickerTargetSlot: SplitPaneSlot = .secondary,
        focusedSlot: SplitPaneSlot = .primary,
        splitOrientation: SplitOrientation = .horizontal,
        splitRatio: Double = 0.5,
        isLinkedScrollEnabled: Bool = false
    ) {
        self.id = id
        self.primary = primary
        self.secondary = secondary
        self.isSplitPickerPresented = isSplitPickerPresented
        self.pickerTargetSlot = pickerTargetSlot
        self.focusedSlot = focusedSlot
        self.splitOrientation = splitOrientation
        self.splitRatio = splitRatio
        self.isLinkedScrollEnabled = isLinkedScrollEnabled
    }

    init(
        id: UUID = UUID(),
        fileURL: URL? = nil,
        fileKind: FileKind = .markdown,
        text: String = "",
        isDirty: Bool = false,
        viewMode: ViewMode = .previewOnly,
        scrollFraction: Double = 0.0,
        imageZoom: Double = 1.0,
        imageFitToWindow: Bool = true,
        lastKnownModDate: Date? = nil,
        reloadVersion: Int = 0,
        externalReloadVersion: Int = 0
    ) {
        let pane = PaneDocument(
            fileURL: fileURL,
            fileKind: fileKind,
            text: text,
            isDirty: isDirty,
            viewMode: viewMode,
            scrollFraction: scrollFraction,
            imageZoom: imageZoom,
            imageFitToWindow: imageFitToWindow,
            lastKnownModDate: lastKnownModDate,
            reloadVersion: reloadVersion,
            externalReloadVersion: externalReloadVersion
        )
        self.init(id: id, primary: pane)
    }

    var isSplit: Bool {
        secondary != nil || isSplitPickerPresented
    }

    var isPairedSplit: Bool {
        secondary != nil
    }

    var effectiveFocusedSlot: SplitPaneSlot {
        if focusedSlot == .secondary && secondary != nil {
            return .secondary
        }
        return .primary
    }

    func pane(for slot: SplitPaneSlot) -> PaneDocument? {
        slot == .primary ? primary : secondary
    }

    var focusedPane: PaneDocument {
        get {
            effectiveFocusedSlot == .secondary ? (secondary ?? primary) : primary
        }
        set {
            if effectiveFocusedSlot == .secondary && secondary != nil {
                secondary = newValue
            } else {
                primary = newValue
            }
        }
    }

    var fileURL: URL? {
        get { focusedPane.fileURL }
        set { focusedPane.fileURL = newValue }
    }
    var fileKind: FileKind {
        get { focusedPane.fileKind }
        set { focusedPane.fileKind = newValue }
    }
    var text: String {
        get { focusedPane.text }
        set { focusedPane.text = newValue }
    }
    var textVersion: Int { focusedPane.textVersion }
    var isDirty: Bool {
        get { focusedPane.isDirty }
        set { focusedPane.isDirty = newValue }
    }
    var scrollFraction: Double {
        get { focusedPane.scrollFraction }
        set { focusedPane.scrollFraction = newValue }
    }
    var imageZoom: Double {
        get { focusedPane.imageZoom }
        set { focusedPane.imageZoom = newValue }
    }
    var imageFitToWindow: Bool {
        get { focusedPane.imageFitToWindow }
        set { focusedPane.imageFitToWindow = newValue }
    }
    var lastKnownModDate: Date? {
        get { focusedPane.lastKnownModDate }
        set { focusedPane.lastKnownModDate = newValue }
    }
    var reloadVersion: Int {
        get { focusedPane.reloadVersion }
        set { focusedPane.reloadVersion = newValue }
    }
    var externalReloadVersion: Int {
        get { focusedPane.externalReloadVersion }
        set { focusedPane.externalReloadVersion = newValue }
    }

    var anyPaneDirty: Bool {
        (primary.isDirty && !primary.fileKind.isImage)
            || ((secondary?.isDirty ?? false) && !(secondary?.fileKind.isImage ?? true))
    }

    var displayName: String {
        if let sec = secondary {
            return "\(primary.displayName) ┃ \(sec.displayName)"
        }
        if isSplitPickerPresented {
            return "\(primary.displayName) ┃ 选择对照…"
        }
        return primary.displayName
    }
}

struct ExternalDiffHint: Equatable {
    let tabID: UUID
    let paneID: UUID
    let line: Int
    let isAboveViewport: Bool
    let changedCount: Int
}

struct CopyRichTextRequest: Equatable {
    let id: UUID = UUID()
    let forceLightPublishTheme: Bool
}

struct CopyAICitationRequest: Equatable {
    let id: UUID = UUID()
    let includeSnippet: Bool
}

@MainActor
final class AppState: ObservableObject {
    @Published var tabs: [DocumentTab]
    @Published var activeTabID: UUID
    @Published var rootFolderURL: URL? {
        didSet {
            if rootFolderURL != oldValue {
                restartDirectoryWatcher()
                sidebarStore.setRoot(rootFolderURL)
            }
        }
    }
    let sidebarStore = SidebarStore()
    @Published var isSidebarVisible: Bool = true
    @Published var sidebarSearchFocusID: UUID = UUID()
    @Published var isOutlinePinned: Bool = false
    @Published var activeOutlineHeadingID: Int? = nil
    @Published var isQuickOpenVisible: Bool = false
    @Published var isSplitDropZoneTargeted: Bool = false
    @Published var formatRequestID: UUID = UUID()
    @Published var pendingFormatAction: EditorFormatAction?
    @Published var statusMessage: String?
    @Published var isDropTargeted: Bool = false
    @Published var isTypographyPopoverPresented: Bool = false
    @Published var outlineJumpTargetRange: NSRange? = nil
    @Published var outlineJumpHeadingIndex: Int = 0
    @Published var outlineJumpRequestID: UUID = UUID()
    @Published var previewJumpLine: Int? = nil
    @Published var previewJumpAnchor: String? = nil
    @Published var previewJumpHighlightTerm: String? = nil
    @Published var previewJumpRequestID: UUID = UUID()
    @Published var externalDiffHint: ExternalDiffHint? = nil
    @Published var exportPDFRequestID: UUID? = nil
    @Published var exportHTMLRequestID: UUID? = nil
    @Published var copyRichTextRequest: CopyRichTextRequest? = nil
    @Published var copyAICitationRequest: CopyAICitationRequest? = nil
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
    @Published var findRegexError: String? = nil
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
    @Published var isFullPreviewWidth: Bool = false {
        didSet { UserDefaults.standard.set(isFullPreviewWidth, forKey: "kview.isFullPreviewWidth") }
    }
    @Published var previewMaxWidth: Double = 960 {
        didSet { UserDefaults.standard.set(previewMaxWidth, forKey: "kview.previewMaxWidth") }
    }
    @Published var previewZoom: Double = 1.0 {
        didSet { UserDefaults.standard.set(previewZoom, forKey: "kview.previewZoom") }
    }
    static let defaultSidebarWidth: Double = 240
    static let minSidebarWidth: Double = 180
    static let maxSidebarWidth: Double = 480

    @Published var sidebarWidth: Double = AppState.defaultSidebarWidth {
        didSet { UserDefaults.standard.set(sidebarWidth, forKey: "kview.sidebarWidth") }
    }
    @Published var showLineNumbers: Bool = false {
        didSet { UserDefaults.standard.set(showLineNumbers, forKey: "kview.showLineNumbers") }
    }

    @Published var isPDFSearchVisible: Bool = false
    @Published var pdfSearchFocusID: UUID = UUID()
    @Published var pdfSearchNextID: UUID = UUID()
    @Published var pdfSearchPrevID: UUID = UUID()

    @Published var isPresenting: Bool = false
    @Published var isThemePopoverPresented: Bool = false
    @Published var followSystemAppearance: Bool = false {
        didSet { UserDefaults.standard.set(followSystemAppearance, forKey: "kview.followSystemAppearance") }
    }
    @Published var preferredDarkTheme: AppTheme = .dark {
        didSet { UserDefaults.standard.set(preferredDarkTheme.rawValue, forKey: "kview.preferredDarkTheme") }
    }
    @Published var preferredLightTheme: AppTheme = .light {
        didSet { UserDefaults.standard.set(preferredLightTheme.rawValue, forKey: "kview.preferredLightTheme") }
    }
    @Published var isMainWindowKey: Bool = true
    @Published var isMainWindowFullscreen: Bool = false
    @Published var presentationCommand: PresentationMenuCommand? = nil
    @Published var presentationSplitMode: PresentationSplitMode = .auto {
        didSet { UserDefaults.standard.set(presentationSplitMode.rawValue, forKey: "kview.presentationSplitMode") }
    }
    @Published var presentationFontScale: Double = 1.0 {
        didSet { UserDefaults.standard.set(presentationFontScale, forKey: "kview.presentationFontScale") }
    }

    private var pdfDocuments: [UUID: PDFDocument] = [:]
    private var statusClearTask: Task<Void, Never>?
    private var directoryWatcher: DirectoryWatcher?
    private var appActiveObserver: NSObjectProtocol?
    private var systemThemeObserver: NSObjectProtocol?
    private var windowObservers: [NSObjectProtocol] = []

    private struct MetricsCacheKey: Equatable {
        let tabID: UUID
        let textVersion: Int
        let fileKind: FileKind
    }
    private var cachedOutlineKey: MetricsCacheKey?
    private var cachedOutline: [HeadingItem] = []
    private var cachedCountsKey: MetricsCacheKey?
    private var cachedCounts: (words: Int, lines: Int, chars: Int) = (0, 0, 0)
    private var outlineSpySuppressUntil: Date = .distantPast

    init() {
        let initial = DocumentTab(fileURL: nil, fileKind: .markdown, text: AppState.welcomeMarkdown)
        self.tabs = [initial]
        self.activeTabID = initial.id

        let defaults = UserDefaults.standard
        if let savedDark = defaults.string(forKey: "kview.preferredDarkTheme"),
           let parsedDark = AppTheme(rawValue: savedDark), parsedDark.isDark {
            self.preferredDarkTheme = parsedDark
        }
        if let savedLight = defaults.string(forKey: "kview.preferredLightTheme"),
           let parsedLight = AppTheme(rawValue: savedLight), !parsedLight.isDark {
            self.preferredLightTheme = parsedLight
        }
        if defaults.object(forKey: "kview.followSystemAppearance") != nil {
            self.followSystemAppearance = defaults.bool(forKey: "kview.followSystemAppearance")
        }
        if let savedTheme = defaults.string(forKey: "kview.theme"), let parsed = AppTheme(rawValue: savedTheme) {
            self.theme = parsed
            if parsed.isDark {
                self.preferredDarkTheme = parsed
            } else {
                self.preferredLightTheme = parsed
            }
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
        let savedSidebarWidth = defaults.double(forKey: "kview.sidebarWidth")
        if savedSidebarWidth >= AppState.minSidebarWidth && savedSidebarWidth <= AppState.maxSidebarWidth {
            self.sidebarWidth = savedSidebarWidth
        }
        if let savedSplitMode = defaults.string(forKey: "kview.presentationSplitMode"),
           let parsedSplitMode = PresentationSplitMode(rawValue: savedSplitMode) {
            self.presentationSplitMode = parsedSplitMode
        }
        let savedPresScale = defaults.double(forKey: "kview.presentationFontScale")
        if savedPresScale >= 0.75 && savedPresScale <= 1.6 {
            self.presentationFontScale = savedPresScale
        }

        appActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.reloadUnmodifiedOpenTabs()
                self?.applySystemAppearanceIfEnabled()
            }
        }

        systemThemeObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.applySystemAppearanceIfEnabled()
            }
        }

        let nc = NotificationCenter.default
        windowObservers = [
            nc.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in self?.isMainWindowKey = true }
            },
            nc.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in self?.isMainWindowKey = NSApp.keyWindow != nil }
            },
            nc.addObserver(forName: NSWindow.didEnterFullScreenNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in self?.isMainWindowFullscreen = true }
            },
            nc.addObserver(forName: NSWindow.didExitFullScreenNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in self?.isMainWindowFullscreen = false }
            }
        ]

        applySystemAppearanceIfEnabled()
    }

    deinit {
        directoryWatcher?.stop()
        if let observer = appActiveObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let sysObs = systemThemeObserver {
            DistributedNotificationCenter.default().removeObserver(sysObs)
        }
        for obs in windowObservers {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    func toggleTheme() {
        setTheme(theme.next)
    }

    func setTheme(_ newTheme: AppTheme) {
        if newTheme.isDark {
            preferredDarkTheme = newTheme
        } else {
            preferredLightTheme = newTheme
        }
        if followSystemAppearance && (newTheme.isDark != Self.isSystemDarkMode()) {
            followSystemAppearance = false
        }
        guard theme != newTheme else { return }
        theme = newTheme
        showToast("已切换为\(newTheme.label)主题")
    }

    func setFollowSystemAppearance(_ enabled: Bool) {
        followSystemAppearance = enabled
        if enabled {
            applySystemAppearanceIfEnabled()
            showToast("已开启跟随系统深浅外观")
        } else {
            applyAppAppearance()
            showToast("已固定为手动主题")
        }
    }

    private static func isSystemDarkMode() -> Bool {
        UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
    }

    func applySystemAppearanceIfEnabled() {
        guard followSystemAppearance else { return }
        let target = Self.isSystemDarkMode() ? preferredDarkTheme : preferredLightTheme
        if theme != target {
            theme = target
        } else {
            applyAppAppearance()
        }
    }

    // MARK: - Presentation Mode

    func enterPresentationMode() {
        isQuickOpenVisible = false
        isFindBarVisible = false
        isTypographyPopoverPresented = false
        isThemePopoverPresented = false
        isPresenting = true
    }

    func exitPresentationMode() {
        isPresenting = false
    }

    func togglePresentationMode() {
        if isPresenting {
            exitPresentationMode()
        } else {
            enterPresentationMode()
        }
    }

    func sendPresentationCommand(_ action: PresentationMenuAction) {
        guard isPresenting else { return }
        presentationCommand = PresentationMenuCommand(action: action)
    }

    func toggleNativeFullscreen() {
        (NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible }))?.toggleFullScreen(nil)
    }

    func stepPresentationFontScale(by delta: Double) {
        let next = min(max(presentationFontScale + delta, 0.75), 1.6)
        presentationFontScale = (next * 20).rounded() / 20
    }

    func resetPresentationFontScale() {
        presentationFontScale = 1.0
    }

    func toggleLineNumbers() {
        showLineNumbers.toggle()
        showToast(showLineNumbers ? "已显示行号" : "已隐藏行号")
    }

    func resetSidebarWidth() {
        sidebarWidth = AppState.defaultSidebarWidth
        showToast("侧边栏宽度已重置为默认 (\(Int(AppState.defaultSidebarWidth))px)")
    }

    func applyAppAppearance() {
        let appTheme = theme
        let followSys = followSystemAppearance
        DispatchQueue.main.async {
            NSApp.appearance = followSys ? nil : appTheme.nsAppearance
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

    var viewMode: ViewMode {
        get { activeTab.focusedPane.viewMode }
        set { tabs[activeTabIndex].focusedPane.viewMode = newValue }
    }

    func pane(for slot: SplitPaneSlot) -> PaneDocument {
        if slot == .secondary, let sec = activeTab.secondary {
            return sec
        }
        return activeTab.primary
    }

    func updatePane(_ slot: SplitPaneSlot, _ mutate: (inout PaneDocument) -> Void) {
        let idx = activeTabIndex
        if slot == .secondary {
            guard var sec = tabs[idx].secondary else { return }
            mutate(&sec)
            tabs[idx].secondary = sec
        } else {
            mutate(&tabs[idx].primary)
        }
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
        activeOutlineHeadingID = nil
        if externalDiffHint?.tabID != id {
            externalDiffHint = nil
        }
        if isFindBarVisible {
            recomputeFindMatches(resetIndex: true)
        }
    }

    func setUserViewMode(_ mode: ViewMode) {
        viewMode = mode
    }

    // MARK: - Coupled Split-Tab Management (Arc / Chrome Style)

    func focusSplitPane(_ slot: SplitPaneSlot) {
        let idx = activeTabIndex
        guard slot == .primary || tabs[idx].secondary != nil else { return }
        guard tabs[idx].focusedSlot != slot else { return }
        tabs[idx].focusedSlot = slot
        activeOutlineHeadingID = nil
        if externalDiffHint?.paneID != tabs[idx].focusedPane.id {
            externalDiffHint = nil
        }
        if isFindBarVisible {
            recomputeFindMatches(resetIndex: true)
        }
    }

    func toggleSplitForActiveTab() {
        let idx = activeTabIndex
        if tabs[idx].isPairedSplit {
            unsplitTab(tabs[idx].id)
            return
        }
        if tabs[idx].isSplitPickerPresented {
            tabs[idx].isSplitPickerPresented = false
            tabs[idx].pickerTargetSlot = .secondary
            return
        }
        tabs[idx].pickerTargetSlot = .secondary
        tabs[idx].isSplitPickerPresented = true
    }

    func presentPaneDocumentPicker(for slot: SplitPaneSlot) {
        let idx = activeTabIndex
        tabs[idx].pickerTargetSlot = slot
        tabs[idx].isSplitPickerPresented = true
    }

    func cancelSplitPicker() {
        let idx = activeTabIndex
        tabs[idx].isSplitPickerPresented = false
        tabs[idx].pickerTargetSlot = .secondary
    }

    func swapSplitPanes() {
        let idx = activeTabIndex
        guard let sec = tabs[idx].secondary else { return }
        let pri = tabs[idx].primary
        tabs[idx].primary = sec
        tabs[idx].secondary = pri
        tabs[idx].focusedSlot = tabs[idx].focusedSlot.opposite
        showToast("已互换分屏位置")
    }

    func toggleSplitOrientation() {
        let idx = activeTabIndex
        guard tabs[idx].isSplit else { return }
        let next = tabs[idx].splitOrientation.toggled
        tabs[idx].splitOrientation = next
        showToast("分屏布局：\(next.rawValue)")
    }

    func resetSplitRatio() {
        let idx = activeTabIndex
        guard tabs[idx].isSplit else { return }
        tabs[idx].splitRatio = 0.5
        showToast("分屏比例已重置为 50:50")
    }

    func setSplitRatio(_ ratio: Double) {
        let idx = activeTabIndex
        guard tabs[idx].isSplit else { return }
        tabs[idx].splitRatio = min(max(ratio, 0.22), 0.78)
    }

    func toggleLinkedScroll() {
        let idx = activeTabIndex
        guard tabs[idx].isPairedSplit else { return }
        tabs[idx].isLinkedScrollEnabled.toggle()
        let enabled = tabs[idx].isLinkedScrollEnabled
        if enabled {
            let anchorFraction = tabs[idx].focusedPane.scrollFraction
            if tabs[idx].effectiveFocusedSlot == .primary {
                tabs[idx].secondary?.scrollFraction = anchorFraction
            } else {
                tabs[idx].primary.scrollFraction = anchorFraction
            }
        }
        showToast(enabled ? "已开启双屏同步滚动锁" : "已关闭双屏同步滚动锁")
    }

    func updatePaneScroll(slot: SplitPaneSlot, fraction: Double) {
        let clamped = min(max(fraction, 0.0), 1.0)
        let idx = activeTabIndex
        if slot == .secondary {
            tabs[idx].secondary?.scrollFraction = clamped
            if tabs[idx].isLinkedScrollEnabled {
                tabs[idx].primary.scrollFraction = clamped
            }
        } else {
            tabs[idx].primary.scrollFraction = clamped
            if tabs[idx].isLinkedScrollEnabled {
                tabs[idx].secondary?.scrollFraction = clamped
            }
        }
    }

    func mirrorCurrentPaneIntoSplit(in tabID: UUID? = nil) {
        let targetID = tabID ?? activeTabID
        guard let idx = tabs.firstIndex(where: { $0.id == targetID }) else { return }
        let source = tabs[idx].primary
        if let existingSec = tabs[idx].secondary, !confirmDiscardPaneIfNeeded(existingSec, inTabID: targetID) {
            return
        }
        let cloned = PaneDocument(
            fileURL: source.fileURL,
            fileKind: source.fileKind,
            text: source.text,
            isDirty: source.isDirty,
            viewMode: .previewOnly,
            scrollFraction: source.scrollFraction,
            imageZoom: source.imageZoom,
            imageFitToWindow: source.imageFitToWindow,
            lastKnownModDate: source.lastKnownModDate,
            reloadVersion: source.reloadVersion,
            externalReloadVersion: source.externalReloadVersion
        )
        tabs[idx].secondary = cloned
        tabs[idx].isSplitPickerPresented = false
        tabs[idx].focusedSlot = .secondary
        selectTab(targetID)
        showToast("已开启同文档双屏对照：\(source.displayName)")
    }

    func mergeTabIntoSplit(_ sourceTabID: UUID, into hostTabID: UUID? = nil, targetSlot: SplitPaneSlot = .secondary) {
        let hostID = hostTabID ?? activeTabID
        guard sourceTabID != hostID,
              let srcIdx = tabs.firstIndex(where: { $0.id == sourceTabID }),
              let hostIdxCheck = tabs.firstIndex(where: { $0.id == hostID }) else { return }
        guard !tabs[srcIdx].isPairedSplit else {
            showToast("目标已是复合分屏标签，请先拆分后再合并")
            return
        }
        if targetSlot == .secondary, let existingSec = tabs[hostIdxCheck].secondary {
            if !confirmDiscardPaneIfNeeded(existingSec, inTabID: hostID) { return }
            pdfDocuments.removeValue(forKey: existingSec.id)
        } else if targetSlot == .primary {
            let existingPri = tabs[hostIdxCheck].primary
            if !confirmDiscardPaneIfNeeded(existingPri, inTabID: hostID) { return }
            pdfDocuments.removeValue(forKey: existingPri.id)
        }

        let incoming = tabs[srcIdx].primary
        tabs.remove(at: srcIdx)
        guard let newHostIdx = tabs.firstIndex(where: { $0.id == hostID }) else { return }
        if targetSlot == .primary {
            tabs[newHostIdx].primary = incoming
        } else {
            tabs[newHostIdx].secondary = incoming
        }
        tabs[newHostIdx].isSplitPickerPresented = false
        tabs[newHostIdx].focusedSlot = targetSlot
        selectTab(hostID)
        showToast("已合并分屏：\(tabs[newHostIdx].displayName)")
    }

    func openInSplit(
        url rawURL: URL,
        targetSlot: SplitPaneSlot? = nil,
        targetLine: Int? = nil,
        headingAnchor: String? = nil,
        highlightTerm: String? = nil
    ) {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: rawURL.path, isDirectory: &isDir) else { return }
        if isDir.boolValue {
            openFolder(url: rawURL)
            return
        }
        let url = rawURL.standardizedFileURL

        // If a standalone single tab already holds this file (and isn't the current tab), merge or copy cleanly
        guard let newPane = loadPaneDocument(for: url) else { return }

        let idx = activeTabIndex
        let resolvedSlot: SplitPaneSlot
        if let explicit = targetSlot {
            resolvedSlot = explicit
        } else if tabs[idx].isSplitPickerPresented {
            resolvedSlot = tabs[idx].pickerTargetSlot
        } else if !tabs[idx].isPairedSplit {
            resolvedSlot = .secondary
        } else {
            resolvedSlot = tabs[idx].effectiveFocusedSlot
        }

        if resolvedSlot == .primary {
            let old = tabs[idx].primary
            if old.fileURL?.standardizedFileURL != url {
                if !confirmDiscardPaneIfNeeded(old, inTabID: tabs[idx].id) { return }
                pdfDocuments.removeValue(forKey: old.id)
            }
            tabs[idx].primary = newPane
        } else {
            if let oldSec = tabs[idx].secondary, oldSec.fileURL?.standardizedFileURL != url {
                if !confirmDiscardPaneIfNeeded(oldSec, inTabID: tabs[idx].id) { return }
                pdfDocuments.removeValue(forKey: oldSec.id)
            }
            tabs[idx].secondary = newPane
        }

        tabs[idx].isSplitPickerPresented = false
        tabs[idx].focusedSlot = resolvedSlot
        activeOutlineHeadingID = nil
        if isFindBarVisible {
            recomputeFindMatches(resetIndex: true)
        }
        ensureRootFolderCovers(url)
        schedulePostOpenJump(targetLine: targetLine, headingAnchor: headingAnchor, highlightTerm: highlightTerm)
        showToast("分屏对照：\(tabs[idx].displayName)")
    }

    func unsplitTab(_ id: UUID? = nil) {
        let targetID = id ?? activeTabID
        guard let idx = tabs.firstIndex(where: { $0.id == targetID }) else { return }
        if tabs[idx].secondary == nil {
            tabs[idx].isSplitPickerPresented = false
            return
        }
        guard let sec = tabs[idx].secondary else { return }
        let wasSecondaryFocused = (tabs[idx].effectiveFocusedSlot == .secondary)
        tabs[idx].secondary = nil
        tabs[idx].isSplitPickerPresented = false
        tabs[idx].focusedSlot = .primary
        tabs[idx].isLinkedScrollEnabled = false

        let detachedTab = DocumentTab(primary: sec)
        tabs.insert(detachedTab, at: idx + 1)
        if targetID == activeTabID && wasSecondaryFocused {
            selectTab(detachedTab.id)
        }
        showToast("已拆分为两个独立标签页")
    }

    func closeSplitPane(slot: SplitPaneSlot, in id: UUID? = nil) {
        let targetID = id ?? activeTabID
        guard let idx = tabs.firstIndex(where: { $0.id == targetID }) else { return }
        if tabs[idx].secondary == nil {
            tabs[idx].isSplitPickerPresented = false
            return
        }
        let targetPane = (slot == .primary) ? tabs[idx].primary : tabs[idx].secondary!
        if !confirmDiscardPaneIfNeeded(targetPane, inTabID: targetID) { return }
        pdfDocuments.removeValue(forKey: targetPane.id)

        if slot == .primary, let sec = tabs[idx].secondary {
            tabs[idx].primary = sec
        }
        tabs[idx].secondary = nil
        tabs[idx].isSplitPickerPresented = false
        tabs[idx].focusedSlot = .primary
        tabs[idx].isLinkedScrollEnabled = false
        activeOutlineHeadingID = nil
        if isFindBarVisible {
            recomputeFindMatches(resetIndex: true)
        }
        showToast("已关闭分屏窗格")
    }

    func selectNextTab() {
        guard tabs.count > 1 else { return }
        let next = (activeTabIndex + 1) % tabs.count
        selectTab(tabs[next].id)
    }

    func selectPreviousTab() {
        guard tabs.count > 1 else { return }
        let prev = (activeTabIndex - 1 + tabs.count) % tabs.count
        selectTab(tabs[prev].id)
    }

    func closeTab(_ id: UUID) {
        guard let idx = tabs.firstIndex(where: { $0.id == id }) else { return }
        let target = tabs[idx]
        if !confirmDiscardIfNeeded(for: target) { return }

        pdfDocuments.removeValue(forKey: target.primary.id)
        if let secID = target.secondary?.id {
            pdfDocuments.removeValue(forKey: secID)
        }

        if tabs.count == 1 {
            let empty = DocumentTab(fileURL: nil, fileKind: .markdown, text: "", viewMode: .split)
            tabs = [empty]
            selectTab(empty.id)
            return
        }

        let wasActive = (target.id == activeTabID)
        tabs.remove(at: idx)
        if wasActive {
            let newIndex = min(idx, tabs.count - 1)
            selectTab(tabs[newIndex].id)
        }
    }

    func closeActiveTab() {
        if activeTab.isSplit {
            let slotToClose = activeTab.isPairedSplit ? activeTab.effectiveFocusedSlot : .secondary
            closeSplitPane(slot: slotToClose, in: activeTabID)
            return
        }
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
        for tab in targets where idsToRemove.contains(tab.id) {
            pdfDocuments.removeValue(forKey: tab.primary.id)
            if let secID = tab.secondary?.id {
                pdfDocuments.removeValue(forKey: secID)
            }
        }
        tabs.removeAll { idsToRemove.contains($0.id) }
        if tabs.isEmpty {
            let empty = DocumentTab(fileURL: nil, fileKind: .markdown, text: "", viewMode: .split)
            tabs = [empty]
            selectTab(empty.id)
            showToast("已关闭全部标签页")
            return
        }
        if !tabs.contains(where: { $0.id == activeTabID }) {
            if let preferred = fallbackActiveID, tabs.contains(where: { $0.id == preferred }) {
                selectTab(preferred)
            } else {
                selectTab(tabs.last!.id)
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
        let pane = activeTab.focusedPane
        guard pane.fileKind.isMarkdown, !pane.text.isEmpty else { return [] }
        let key = MetricsCacheKey(tabID: pane.id, textVersion: pane.textVersion, fileKind: pane.fileKind)
        if cachedOutlineKey == key {
            return cachedOutline
        }
        var items: [HeadingItem] = []
        let nsText = pane.text as NSString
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
        cachedOutlineKey = key
        cachedOutline = items
        return items
    }

    func jumpToHeading(_ item: HeadingItem) {
        outlineSpySuppressUntil = Date().addingTimeInterval(0.45)
        activeOutlineHeadingID = item.id
        outlineJumpTargetRange = item.range
        outlineJumpHeadingIndex = item.id
        outlineJumpRequestID = UUID()
    }

    func updateActiveHeadingFromPreview(index: Int) {
        guard Date() >= outlineSpySuppressUntil else { return }
        let headings = outlineHeadings
        guard index >= 0 && index < headings.count else { return }
        let targetID = headings[index].id
        if activeOutlineHeadingID != targetID {
            activeOutlineHeadingID = targetID
        }
    }

    func updateActiveHeadingFromEditor(charOffset: Int) {
        guard Date() >= outlineSpySuppressUntil else { return }
        let headings = outlineHeadings
        guard !headings.isEmpty else { return }
        var matchedID = headings[0].id
        for h in headings {
            if h.range.location <= charOffset + 24 {
                matchedID = h.id
            } else {
                break
            }
        }
        if activeOutlineHeadingID != matchedID {
            activeOutlineHeadingID = matchedID
        }
    }

    func toggleOutlineTab() {
        guard currentFileKind.isMarkdown else {
            showToast("大纲仅支持 Markdown 文档")
            return
        }
        isOutlinePinned.toggle()
    }

    func openQuickOpen() {
        isQuickOpenVisible = true
    }

    func closeQuickOpen() {
        isQuickOpenVisible = false
    }

    var allSidebarFiles: [FileNode] {
        sidebarStore.allKnownFiles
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
                remapPaneURLAfterMove(&tabs[i].primary, from: url, to: destURL)
                if var sec = tabs[i].secondary {
                    remapPaneURLAfterMove(&sec, from: url, to: destURL)
                    tabs[i].secondary = sec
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
            let matchesTrashed = { (u: URL?) -> Bool in
                guard let p = u?.standardizedFileURL.path else { return false }
                return p == stdPath || p.hasPrefix(folderPrefix)
            }
            var wholeTabsToClose: [UUID] = []
            for i in tabs.indices {
                let priHit = matchesTrashed(tabs[i].primary.fileURL)
                let secHit = matchesTrashed(tabs[i].secondary?.fileURL)
                if priHit && (tabs[i].secondary == nil || secHit) {
                    tabs[i].primary.isDirty = false
                    tabs[i].secondary?.isDirty = false
                    wholeTabsToClose.append(tabs[i].id)
                } else if secHit {
                    if let secID = tabs[i].secondary?.id { pdfDocuments.removeValue(forKey: secID) }
                    tabs[i].secondary = nil
                    tabs[i].focusedSlot = .primary
                } else if priHit, let sec = tabs[i].secondary {
                    pdfDocuments.removeValue(forKey: tabs[i].primary.id)
                    tabs[i].primary = sec
                    tabs[i].secondary = nil
                    tabs[i].focusedSlot = .primary
                }
            }
            for id in wholeTabsToClose {
                closeTab(id)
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
        if viewMode == .editorOnly { viewMode = .previewOnly }
        exportPDFRequestID = UUID()
    }

    func exportPreviewAsHTML() {
        guard currentFileKind.supportsSplitPreview else {
            showToast("当前文件不支持导出 HTML")
            return
        }
        if viewMode == .editorOnly { viewMode = .previewOnly }
        exportHTMLRequestID = UUID()
    }

    func copyPreviewAsRichText(forceLightPublishTheme: Bool = true) {
        guard currentFileKind.isMarkdown else {
            showToast("仅 Markdown 文档支持复制为富文本")
            return
        }
        if viewMode == .editorOnly {
            viewMode = .previewOnly
        }
        copyRichTextRequest = CopyRichTextRequest(forceLightPublishTheme: forceLightPublishTheme)
    }

    func copyAICitation(includeSnippet: Bool = false) {
        guard !currentFileKind.isBinaryMedia else {
            showToast("当前文件类型不支持复制行号引用")
            return
        }
        if viewMode == .editorOnly {
            copyEditorSelectionAICitation(includeSnippet: includeSnippet)
            return
        }
        copyAICitationRequest = CopyAICitationRequest(includeSnippet: includeSnippet)
    }

    func formatAICitationPayload(startLine: Int, endLine: Int, snippet: String, includeSnippet: Bool) -> String {
        let pathLabel: String
        if let url = currentFileURL {
            pathLabel = relativePath(for: url)
        } else {
            pathLabel = displayFileName
        }
        let sLine = max(1, startLine)
        let eLine = max(sLine, endLine)
        let ref = (sLine == eLine) ? "@\(pathLabel)#L\(sLine)" : "@\(pathLabel)#L\(sLine)-L\(eLine)"
        let trimmed = snippet.trimmingCharacters(in: .whitespacesAndNewlines)
        if includeSnippet && !trimmed.isEmpty {
            let quoted = trimmed
                .components(separatedBy: .newlines)
                .map { "> \($0)" }
                .joined(separator: "\n")
            return "\(ref)\n\(quoted)"
        }
        return ref
    }

    private func copyEditorSelectionAICitation(includeSnippet: Bool) {
        let totalLines = max(1, lineCount)
        let payload = formatAICitationPayload(startLine: 1, endLine: totalLines, snippet: "", includeSnippet: includeSnippet)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(payload, forType: .string)
        showToast("已复制 AI 引用：\(payload.components(separatedBy: .newlines).first ?? payload)")
    }

    func activateFullTextSearch() {
        if !isSidebarVisible {
            isSidebarVisible = true
        }
        sidebarStore.searchScope = .fullText
        sidebarSearchFocusID = UUID()
    }

    func jumpToLine(_ line: Int, highlightTerm: String? = nil) {
        let clamped = max(1, line)
        let range = characterRange(forLine: clamped, in: text)
        outlineJumpTargetRange = range
        outlineJumpRequestID = UUID()
        previewJumpLine = clamped
        previewJumpAnchor = nil
        previewJumpHighlightTerm = highlightTerm
        previewJumpRequestID = UUID()
    }

    func jumpToAnchor(_ anchor: String) {
        previewJumpLine = nil
        previewJumpAnchor = anchor
        previewJumpHighlightTerm = nil
        previewJumpRequestID = UUID()
    }

    func jumpToExternalDiff() {
        guard let hint = externalDiffHint, hint.tabID == activeTabID else { return }
        let targetLine = hint.line
        externalDiffHint = nil
        jumpToLine(targetLine)
    }

    private func characterRange(forLine targetLine: Int, in source: String) -> NSRange {
        let nsText = source as NSString
        guard nsText.length > 0 else { return NSRange(location: 0, length: 0) }
        var idx = 0
        var curLine = 1
        while idx < nsText.length {
            let lineRange = nsText.lineRange(for: NSRange(location: idx, length: 0))
            if curLine == targetLine {
                var cleanLen = lineRange.length
                while cleanLen > 0 {
                    let ch = nsText.character(at: lineRange.location + cleanLen - 1)
                    if ch == 10 || ch == 13 { cleanLen -= 1 } else { break }
                }
                return NSRange(location: lineRange.location, length: cleanLen)
            }
            curLine += 1
            let next = NSMaxRange(lineRange)
            if next <= idx { break }
            idx = next
        }
        return NSRange(location: nsText.length, length: 0)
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
        for idx in tabs.indices {
            if tabs[idx].primary.id == tabID {
                tabs[idx].primary.isDirty = true
                return
            }
            if tabs[idx].secondary?.id == tabID {
                tabs[idx].secondary?.isDirty = true
                return
            }
        }
    }

    func confirmCloseAllDirtyTabs() -> Bool {
        let dirtyTabs = tabs.filter { $0.anyPaneDirty }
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
        return !only.isSplit && only.primary.fileURL == nil && !only.primary.isDirty && (only.primary.text.isEmpty || only.primary.text == AppState.welcomeMarkdown)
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

    private var documentCounts: (words: Int, lines: Int, chars: Int) {
        let pane = activeTab.focusedPane
        let key = MetricsCacheKey(tabID: pane.id, textVersion: pane.textVersion, fileKind: pane.fileKind)
        if cachedCountsKey == key {
            return cachedCounts
        }
        let current = pane.text
        if current.isEmpty {
            let empty = (0, 0, 0)
            cachedCountsKey = key
            cachedCounts = empty
            return empty
        }
        var words = 0
        var lines = 1
        var inLatinWord = false
        for scalar in current.unicodeScalars {
            let v = scalar.value
            if v == 10 { // \n
                lines += 1
                inLatinWord = false
            } else if v >= 0x4E00 && v <= 0x9FFF {
                words += 1
                inLatinWord = false
            } else if CharacterSet.alphanumerics.contains(scalar) {
                if !inLatinWord {
                    words += 1
                    inLatinWord = true
                }
            } else {
                inLatinWord = false
            }
        }
        let result = (words, lines, current.count)
        cachedCountsKey = key
        cachedCounts = result
        return result
    }

    var wordCount: Int { documentCounts.words }
    var lineCount: Int { documentCounts.lines }
    var characterCount: Int { documentCounts.chars }

    func updateText(_ newValue: String, in slot: SplitPaneSlot? = nil) {
        let idx = activeTabIndex
        let targetSlot = slot ?? tabs[idx].effectiveFocusedSlot
        let currentPane = (targetSlot == .secondary) ? (tabs[idx].secondary ?? tabs[idx].primary) : tabs[idx].primary
        guard newValue != currentPane.text else { return }
        if targetSlot == .secondary && tabs[idx].secondary != nil {
            tabs[idx].secondary?.text = newValue
            tabs[idx].secondary?.isDirty = true
        } else {
            tabs[idx].primary.text = newValue
            tabs[idx].primary.isDirty = true
        }
        syncMirroredPanesText(for: currentPane.fileURL, excludingPaneID: currentPane.id, text: newValue, isDirty: true)
        if isFindBarVisible && targetSlot == tabs[idx].effectiveFocusedSlot {
            recomputeFindMatches(resetIndex: false)
        }
    }

    private func syncMirroredPanesText(for url: URL?, excludingPaneID: UUID, text: String, isDirty: Bool, modDate: Date? = nil) {
        guard let stdURL = url?.standardizedFileURL else { return }
        for i in tabs.indices {
            if tabs[i].primary.id != excludingPaneID && tabs[i].primary.fileURL?.standardizedFileURL == stdURL {
                if tabs[i].primary.text != text { tabs[i].primary.text = text }
                tabs[i].primary.isDirty = isDirty
                if let modDate = modDate { tabs[i].primary.lastKnownModDate = modDate }
            }
            if let sec = tabs[i].secondary, sec.id != excludingPaneID && sec.fileURL?.standardizedFileURL == stdURL {
                if tabs[i].secondary?.text != text { tabs[i].secondary?.text = text }
                tabs[i].secondary?.isDirty = isDirty
                if let modDate = modDate { tabs[i].secondary?.lastKnownModDate = modDate }
            }
        }
    }

    private func hasOtherOpenCopy(of url: URL?, excludingPaneID: UUID) -> Bool {
        guard let stdURL = url?.standardizedFileURL else { return false }
        for tab in tabs {
            if tab.primary.id != excludingPaneID && tab.primary.fileURL?.standardizedFileURL == stdURL {
                return true
            }
            if let sec = tab.secondary, sec.id != excludingPaneID && sec.fileURL?.standardizedFileURL == stdURL {
                return true
            }
        }
        return false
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
            findRegexError = nil
            return
        }
        let source = text
        let nsSource = source as NSString
        let fullRange = NSRange(location: 0, length: nsSource.length)
        var matches: [NSRange] = []

        if findUseRegex {
            let opts: NSRegularExpression.Options = findCaseSensitive ? [] : [.caseInsensitive]
            do {
                let regex = try NSRegularExpression(pattern: findQuery, options: opts)
                findRegexError = nil
                regex.enumerateMatches(in: source, options: [], range: fullRange) { m, _, stop in
                    if let r = m?.range, r.length > 0 {
                        matches.append(r)
                        if matches.count >= 5000 { stop.pointee = true }
                    }
                }
            } catch {
                findRegexError = "正则无效"
            }
        } else {
            findRegexError = nil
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
        syncMirroredPanesText(for: tabs[idx].focusedPane.fileURL, excludingPaneID: tabs[idx].focusedPane.id, text: updated, isDirty: true)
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
        syncMirroredPanesText(for: tabs[idx].focusedPane.fileURL, excludingPaneID: tabs[idx].focusedPane.id, text: updated, isDirty: true)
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
            syncMirroredPanesText(for: tabs[idx].focusedPane.fileURL, excludingPaneID: tabs[idx].focusedPane.id, text: result.formatted, isDirty: true)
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

    private func confirmDiscardPaneIfNeeded(_ pane: PaneDocument, inTabID tabID: UUID, slot: SplitPaneSlot? = nil) -> Bool {
        guard pane.isDirty && !pane.fileKind.isImage else { return true }
        // If another open pane/tab mirrors the exact same fileURL, closing this viewport does not lose edits
        if pane.fileURL != nil && hasOtherOpenCopy(of: pane.fileURL, excludingPaneID: pane.id) {
            return true
        }
        let alert = NSAlert()
        alert.messageText = "「\(pane.displayName)」有未保存的更改"
        alert.informativeText = "关闭前是否先保存更改？"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "保存")
        alert.addButton(withTitle: "不保存")
        alert.addButton(withTitle: "取消")
        let response = alert.runModal()
        switch response {
        case .alertFirstButtonReturn:
            activeTabID = tabID
            if let slot = slot, let idx = tabs.firstIndex(where: { $0.id == tabID }) {
                tabs[idx].focusedSlot = slot
            }
            return saveDocument()
        case .alertSecondButtonReturn:
            return true
        default:
            return false
        }
    }

    private func confirmDiscardIfNeeded(for tab: DocumentTab) -> Bool {
        if !confirmDiscardPaneIfNeeded(tab.primary, inTabID: tab.id, slot: .primary) {
            return false
        }
        if let sec = tab.secondary {
            let sameMirroredFile = (tab.primary.fileURL != nil && tab.primary.fileURL?.standardizedFileURL == sec.fileURL?.standardizedFileURL)
            if !sameMirroredFile && sec.isDirty && !sec.fileKind.isImage {
                let alert = NSAlert()
                alert.messageText = "「\(sec.displayName)」有未保存的更改"
                alert.informativeText = "关闭前是否先保存更改？"
                alert.alertStyle = .warning
                alert.addButton(withTitle: "保存")
                alert.addButton(withTitle: "不保存")
                alert.addButton(withTitle: "取消")
                let response = alert.runModal()
                switch response {
                case .alertFirstButtonReturn:
                    activeTabID = tab.id
                    if let idx = tabs.firstIndex(where: { $0.id == tab.id }) {
                        tabs[idx].focusedSlot = .secondary
                    }
                    return saveDocument()
                case .alertSecondButtonReturn:
                    return true
                default:
                    return false
                }
            }
        }
        return true
    }

    // MARK: - File Operations

    func newDocument() {
        let newTab = DocumentTab(fileURL: nil, fileKind: .markdown, text: "", viewMode: .split)
        tabs.append(newTab)
        selectTab(newTab.id)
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
                    viewMode: .split,
                    lastKnownModDate: Self.modificationDate(for: url)
                )
                if shouldReuseCurrentPlaceholderTab() {
                    tabs[0] = newTab
                } else {
                    tabs.append(newTab)
                }
                selectTab(newTab.id)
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
        if url.scheme?.lowercased() == "kview" {
            handleCustomSchemeURL(url)
            return
        }
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) {
            if isDir.boolValue {
                openFolder(url: url)
            } else {
                openFile(url: url)
            }
            return
        }
        // Support CLI file.md:42 syntax if passed as a file URL string
        let rawPath = url.path
        if let colonRange = rawPath.range(of: #":(\d+)(?::\d+)?$"#, options: .regularExpression) {
            let cleanPath = String(rawPath[..<colonRange.lowerBound])
            let lineDigits = rawPath[colonRange].dropFirst().split(separator: ":").first.flatMap { Int($0) }
            if FileManager.default.fileExists(atPath: cleanPath, isDirectory: &isDir), !isDir.boolValue {
                openFile(url: URL(fileURLWithPath: cleanPath), targetLine: lineDigits)
            }
        }
    }

    func handleCustomSchemeURL(_ url: URL) {
        guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        let items = comps.queryItems ?? []
        guard let rawPath = items.first(where: { $0.name == "path" })?.value, !rawPath.isEmpty else { return }
        let line = items.first(where: { $0.name == "line" })?.value.flatMap { Int($0) }
        let anchor = items.first(where: { $0.name == "anchor" })?.value
        let targetURL = URL(fileURLWithPath: (rawPath as NSString).expandingTildeInPath)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: targetURL.path, isDirectory: &isDir) else {
            showToast("未找到路径：\(rawPath)")
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        if isDir.boolValue {
            openFolder(url: targetURL)
        } else {
            openFile(url: targetURL, targetLine: line, headingAnchor: anchor)
        }
    }

    func openRelativeLink(_ rawHref: String, inSplit: Bool = false) {
        let trimmed = rawHref.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if trimmed.hasPrefix("#") {
            let anchor = String(trimmed.dropFirst()).removingPercentEncoding ?? String(trimmed.dropFirst())
            if inSplit, let curURL = currentFileURL {
                openInSplit(url: curURL, headingAnchor: anchor)
            } else {
                jumpToAnchor(anchor)
            }
            return
        }
        guard let baseDir = currentFileURL?.deletingLastPathComponent() ?? rootFolderURL else { return }

        let parts = trimmed.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        var relPath = String(parts[0]).removingPercentEncoding ?? String(parts[0])
        let anchorPart: String? = parts.count > 1 ? (String(parts[1]).removingPercentEncoding ?? String(parts[1])) : nil

        var targetLine: Int? = nil
        if let anchor = anchorPart, let lineMatch = anchor.range(of: #"^L(\d+)"#, options: .regularExpression) {
            targetLine = Int(anchor[lineMatch].dropFirst())
        } else if let colonRange = relPath.range(of: #":(\d+)$"#, options: .regularExpression) {
            targetLine = Int(relPath[colonRange].dropFirst())
            relPath = String(relPath[..<colonRange.lowerBound])
        }

        let resolved = URL(fileURLWithPath: relPath, relativeTo: baseDir).standardizedFileURL
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: resolved.path, isDirectory: &isDir) {
            if isDir.boolValue {
                openFolder(url: resolved)
            } else if inSplit {
                openInSplit(
                    url: resolved,
                    targetLine: targetLine,
                    headingAnchor: targetLine == nil ? anchorPart : nil
                )
            } else {
                openFile(
                    url: resolved,
                    targetLine: targetLine,
                    headingAnchor: targetLine == nil ? anchorPart : nil
                )
            }
        } else {
            showToast("未找到关联文件：\(relPath)")
        }
    }

    private func loadPaneDocument(for url: URL) -> PaneDocument? {
        let std = url.standardizedFileURL
        // Reuse latest in-memory text/dirty state if any existing pane already holds this file
        for tab in tabs {
            if tab.primary.fileURL?.standardizedFileURL == std && !tab.primary.fileKind.isBinaryMedia {
                return PaneDocument(
                    fileURL: std,
                    fileKind: tab.primary.fileKind,
                    text: tab.primary.text,
                    isDirty: tab.primary.isDirty,
                    viewMode: .previewOnly,
                    lastKnownModDate: tab.primary.lastKnownModDate
                )
            }
            if let sec = tab.secondary, sec.fileURL?.standardizedFileURL == std && !sec.fileKind.isBinaryMedia {
                return PaneDocument(
                    fileURL: std,
                    fileKind: sec.fileKind,
                    text: sec.text,
                    isDirty: sec.isDirty,
                    viewMode: .previewOnly,
                    lastKnownModDate: sec.lastKnownModDate
                )
            }
        }

        let kind = FileKind.detect(for: std)
        let modDate = Self.modificationDate(for: std)
        if kind.isBinaryMedia {
            return PaneDocument(
                fileURL: std,
                fileKind: kind,
                text: "",
                isDirty: false,
                viewMode: .previewOnly,
                imageZoom: 1.0,
                imageFitToWindow: true,
                lastKnownModDate: modDate
            )
        }
        do {
            let content = try Self.readTextFile(at: std)
            return PaneDocument(
                fileURL: std,
                fileKind: kind,
                text: content,
                isDirty: false,
                viewMode: .previewOnly,
                lastKnownModDate: modDate
            )
        } catch {
            showToast("无法读取文件：\(error.localizedDescription)")
            return nil
        }
    }

    private func ensureRootFolderCovers(_ url: URL) {
        let parent = url.deletingLastPathComponent().standardizedFileURL
        let isInsideRoot: Bool = {
            guard let rootPath = rootFolderURL?.standardizedFileURL.path else { return false }
            let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
            return url.path.hasPrefix(prefix)
        }()
        if !isInsideRoot {
            rootFolderURL = parent
        }
    }

    private func remapPaneURLAfterMove(_ pane: inout PaneDocument, from oldURL: URL, to destURL: URL) {
        if pane.fileURL == oldURL {
            pane.fileURL = destURL
            pane.fileKind = FileKind.detect(for: destURL)
        } else if let paneURL = pane.fileURL, paneURL.path.hasPrefix(oldURL.path + "/") {
            let suffix = String(paneURL.path.dropFirst(oldURL.path.count))
            pane.fileURL = URL(fileURLWithPath: destURL.path + suffix)
        }
    }

    func openFile(
        url rawURL: URL,
        targetLine: Int? = nil,
        headingAnchor: String? = nil,
        highlightTerm: String? = nil
    ) {
        let url = rawURL.standardizedFileURL

        // If the active tab currently has an open Split Document Picker waiting for a choice,
        // selecting a file from the sidebar directly fills that target pane!
        if activeTab.isSplitPickerPresented {
            openInSplit(
                url: url,
                targetSlot: activeTab.pickerTargetSlot,
                targetLine: targetLine,
                headingAnchor: headingAnchor,
                highlightTerm: highlightTerm
            )
            return
        }

        // Prefer selecting an existing standalone single tab first
        if let singleMatch = tabs.first(where: { !$0.isPairedSplit && $0.primary.fileURL?.standardizedFileURL == url }) {
            selectTab(singleMatch.id)
            schedulePostOpenJump(targetLine: targetLine, headingAnchor: headingAnchor, highlightTerm: highlightTerm)
            return
        }

        // If the file is already visible in one of the panes of a coupled split tab, jump to that coupled tab & focus its pane
        for tab in tabs where tab.isPairedSplit {
            if tab.primary.fileURL?.standardizedFileURL == url {
                selectTab(tab.id)
                focusSplitPane(.primary)
                schedulePostOpenJump(targetLine: targetLine, headingAnchor: headingAnchor, highlightTerm: highlightTerm)
                return
            }
            if tab.secondary?.fileURL?.standardizedFileURL == url {
                selectTab(tab.id)
                focusSplitPane(.secondary)
                schedulePostOpenJump(targetLine: targetLine, headingAnchor: headingAnchor, highlightTerm: highlightTerm)
                return
            }
        }

        guard let pane = loadPaneDocument(for: url) else { return }
        let newTab = DocumentTab(primary: pane)

        if shouldReuseCurrentPlaceholderTab() {
            tabs[0] = newTab
        } else {
            tabs.append(newTab)
        }
        selectTab(newTab.id)
        schedulePostOpenJump(targetLine: targetLine, headingAnchor: headingAnchor, highlightTerm: highlightTerm)
        ensureRootFolderCovers(url)

        let kind = pane.fileKind
        if kind.isPDF {
            showToast("预览 PDF \(url.lastPathComponent)")
        } else if kind.isImage {
            showToast("预览图片 \(url.lastPathComponent)")
        } else if targetLine == nil && headingAnchor == nil {
            showToast("已打开 \(url.lastPathComponent)")
        }
    }

    private func schedulePostOpenJump(targetLine: Int?, headingAnchor: String?, highlightTerm: String?) {
        if let line = targetLine {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in
                self?.jumpToLine(line, highlightTerm: highlightTerm)
            }
        } else if let anchor = headingAnchor, !anchor.isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in
                self?.jumpToAnchor(anchor)
            }
        }
    }

    func openFolder(url: URL) {
        let normalized = url.standardizedFileURL
        isSidebarVisible = true
        if rootFolderURL == normalized {
            sidebarStore.refresh()
        } else {
            rootFolderURL = normalized
        }
        showToast("已打开目录 \(normalized.lastPathComponent)")
    }

    @discardableResult
    func saveDocument() -> Bool {
        let idx = activeTabIndex
        let focusedID = tabs[idx].focusedPane.id
        if tabs[idx].fileKind.isPDF {
            guard let url = tabs[idx].fileURL else { return saveDocumentAs() }
            guard let doc = pdfDocuments[focusedID] else { return true }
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
                let contentToSave = tabs[idx].text
                try contentToSave.write(to: url, atomically: true, encoding: .utf8)
                let newMod = Self.modificationDate(for: url)
                tabs[idx].isDirty = false
                tabs[idx].fileKind = FileKind.detect(for: url)
                tabs[idx].lastKnownModDate = newMod
                syncMirroredPanesText(for: url, excludingPaneID: focusedID, text: contentToSave, isDirty: false, modDate: newMod)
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
        let focusedID = tabs[idx].focusedPane.id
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
                guard let doc = pdfDocuments[focusedID] else { return false }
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

    private func reloadSinglePaneIfUnmodified(_ pane: inout PaneDocument) -> Bool {
        guard let url = pane.fileURL, !pane.isDirty else { return false }
        guard let diskModDate = Self.modificationDate(for: url) else { return false }
        if pane.lastKnownModDate == diskModDate { return false }

        pane.lastKnownModDate = diskModDate
        if pane.fileKind.isBinaryMedia {
            if pane.fileKind.isPDF {
                pdfDocuments.removeValue(forKey: pane.id)
            }
            pane.reloadVersion += 1
            return true
        } else if let updated = try? Self.readTextFile(at: url), updated != pane.text {
            pane.externalReloadVersion &+= 1
            pane.text = updated
            return true
        }
        return false
    }

    private func reloadUnmodifiedOpenTabs() {
        for idx in tabs.indices {
            let priChanged = reloadSinglePaneIfUnmodified(&tabs[idx].primary)
            var secChanged = false
            if var sec = tabs[idx].secondary {
                secChanged = reloadSinglePaneIfUnmodified(&sec)
                tabs[idx].secondary = sec
            }
            if tabs[idx].id == activeTabID && isFindBarVisible && (priChanged || secChanged) {
                recomputeFindMatches(resetIndex: false)
            }
        }
    }

    func refreshSidebar() {
        sidebarStore.refresh()
    }

    static let welcomeMarkdown = """
    # KView

    > [!NOTE] AI 时代的原生极速预览工作台
    > 默认以 **纯预览模式（`⌘3`）** 与 **960px 舒适版心** 呈现文档；支持跨文档全文搜索（`⇧⌘F`）、AI 后台改写实时微光同步、右键复制 AI 行号引用（`⇧⌘C`）及一键复制公众号/飞书富文本。

    ## 常用快捷键

    | 操作 | 快捷键 | 说明 |
    | :--- | :--- | :--- |
    | 快速打开 / 全文检索 | `⌘ P` / `⇧⌘ F` | 秒搜 50,000 文件名或跨文档检索正文并跳行 |
    | 视图切换 | `⌘ 1` / `⌘ 2` / `⌘ 3` | 源码编辑 / 双栏同步 / 纯预览（含代码首尾配对视图） |
    | 复制 AI 行号引用 | `⇧⌘ C` | 选中预览内容一键复制 `@路径#L起-L止` 发给 AI |
    | 演示模式 | `⌥⌘ P` | 沉浸式幻灯片/全屏演示，支持智能分页、总览、激光笔与计时器 |
    | 护眼主题切换 | `⇧⌘ L` | 8 套深/浅护眼主题（柔灰/北欧极光/松林/曜石/柔白/暖纸/青瓷/暮樱） |
    | 调节预览行宽 | `⌘ [` / `⌘ ]` / `⌘ 0` | 收窄 / 加宽 / 切换满宽（默认 960px） |

    ## 离线数学公式与全量图表引擎

    内置零网络依赖的 TeX → 原生 MathML 公式渲染（例如注意力权重 $\\text{Attention}(Q,K,V)=\\text{softmax}\\left(\\frac{QK^T}{\\sqrt{d_k}}\\right)V$）与 27 种 Mermaid / PlantUML 图表：

    ```mermaid
    classDiagram
        class Document {
            +String title
            +URL filePath
            +open() Bool
            +reloadFromAI() Void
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
