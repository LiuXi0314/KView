import Combine
import Foundation

enum SidebarSearchScope: String, CaseIterable, Identifiable {
    case fileName = "文件名"
    case fullText = "全文"

    var id: String { rawValue }
}

struct FullTextLineHit: Equatable, Sendable {
    let lineNumber: Int
    let prefix: String
    let matched: String
    let suffix: String
}

struct FullTextFileGroup: Equatable, Sendable {
    let node: FileNode
    let relativePath: String
    let hits: [FullTextLineHit]
    let totalHitsInFile: Int
}

struct FlatSidebarRow: Identifiable, Equatable {
    enum Kind: Equatable {
        case directory(FileNode)
        case file(FileNode)
        case emptyPlaceholder(parentURL: URL)
        case searchResult(FileNode, relativePath: String)
        case fullTextFileHeader(FileNode, relativePath: String, hitCount: Int)
        case fullTextHit(FileNode, FullTextLineHit)
    }

    let id: String
    let depth: Int
    let kind: Kind
    let isExpanded: Bool
    let isLoading: Bool
}

/// Dedicated sidebar tree & full-workspace search index store.
/// Isolated from `AppState` so expanding/collapsing folders or filtering never triggers
/// full-window re-renders of the editor, preview, or outline.
@MainActor
final class SidebarStore: ObservableObject {
    @Published private(set) var rootURL: URL? = nil
    @Published var searchScope: SidebarSearchScope = .fileName {
        didSet {
            if oldValue != searchScope {
                scheduleFilterRebuild()
            }
        }
    }
    @Published var filterQuery: String = "" {
        didSet {
            if oldValue != filterQuery {
                scheduleFilterRebuild()
            }
        }
    }
    @Published private(set) var visibleRows: [FlatSidebarRow] = []
    @Published private(set) var isRootEmpty: Bool = true
    @Published private(set) var isIndexing: Bool = false
    @Published private(set) var isFullTextSearching: Bool = false
    @Published private(set) var totalSearchMatches: Int = 0
    @Published private(set) var matchedFileCount: Int = 0

    private(set) var indexedFiles: [FileNode] = []

    private var expandedFolders: Set<URL> = []
    private var collapsedFullTextFiles: Set<URL> = []
    private var fullTextGroups: [FullTextFileGroup] = []
    private var loadedChildren: [URL: [FileNode]] = [:]
    private var loadingFolders: Set<URL> = []
    private var directoryTasks: [URL: Task<Void, Never>] = [:]
    private var indexTask: Task<Void, Never>?
    private var filterDebounceTask: Task<Void, Never>?
    private var fullTextSearchTask: Task<Void, Never>?
    private var rootGeneration: Int = 0

    nonisolated static let ignoredDirectoryNames: Set<String> = [
        ".git", ".build", ".swiftpm", "node_modules", ".DS_Store",
        "DerivedData", "Pods", "dist", "build", "__pycache__", ".venv"
    ]

    var allKnownFiles: [FileNode] {
        if !indexedFiles.isEmpty {
            return indexedFiles
        }
        var fallback: [FileNode] = []
        for nodes in loadedChildren.values {
            for n in nodes where !n.isDirectory {
                fallback.append(n)
            }
        }
        return fallback
    }

    nonisolated private static func normalizeURL(_ url: URL) -> URL {
        url.resolvingSymlinksInPath().standardizedFileURL
    }

    func setRoot(_ url: URL?) {
        let normalized = url.map { Self.normalizeURL($0) }
        if normalized == rootURL {
            refresh()
            return
        }

        rootGeneration += 1
        cancelAllTasks()

        rootURL = normalized
        expandedFolders.removeAll()
        collapsedFullTextFiles.removeAll()
        fullTextGroups.removeAll()
        loadedChildren.removeAll()
        loadingFolders.removeAll()
        indexedFiles.removeAll()
        totalSearchMatches = 0
        matchedFileCount = 0
        isFullTextSearching = false
        if !filterQuery.isEmpty {
            filterQuery = ""
        }

        guard let root = normalized else {
            visibleRows = []
            isRootEmpty = true
            isIndexing = false
            return
        }

        isRootEmpty = false
        loadDirectory(root, force: true)
        startBackgroundIndexing(root: root)
    }

    func refresh() {
        guard let root = rootURL else {
            visibleRows = []
            isRootEmpty = true
            return
        }
        loadDirectory(root, force: true)
        for expanded in expandedFolders {
            loadDirectory(expanded, force: true)
        }
        startBackgroundIndexing(root: root)
    }

    func toggleFolder(_ rawURL: URL) {
        let url = Self.normalizeURL(rawURL)
        if expandedFolders.contains(url) {
            expandedFolders.remove(url)
            rebuildVisibleRows()
        } else {
            expandedFolders.insert(url)
            if loadedChildren[url] == nil {
                loadDirectory(url, force: false)
            }
            rebuildVisibleRows()
        }
    }

    func isExpanded(_ rawURL: URL) -> Bool {
        expandedFolders.contains(Self.normalizeURL(rawURL))
    }

    private func cancelAllTasks() {
        for task in directoryTasks.values {
            task.cancel()
        }
        directoryTasks.removeAll()
        indexTask?.cancel()
        indexTask = nil
        filterDebounceTask?.cancel()
        filterDebounceTask = nil
        fullTextSearchTask?.cancel()
        fullTextSearchTask = nil
    }

    func toggleFullTextFileGroup(_ rawURL: URL) {
        let url = Self.normalizeURL(rawURL)
        if collapsedFullTextFiles.contains(url) {
            collapsedFullTextFiles.remove(url)
        } else {
            collapsedFullTextFiles.insert(url)
        }
        rebuildFullTextVisibleRows()
    }

    private func loadDirectory(_ rawDirectory: URL, force: Bool) {
        let directory = Self.normalizeURL(rawDirectory)
        if !force && (loadedChildren[directory] != nil || loadingFolders.contains(directory)) {
            return
        }
        directoryTasks[directory]?.cancel()
        loadingFolders.insert(directory)
        let gen = rootGeneration

        directoryTasks[directory] = Task { [weak self] in
            let children = await Task.detached(priority: .userInitiated) {
                Self.listDirectChildren(of: directory)
            }.value

            guard !Task.isCancelled, let self = self, self.rootGeneration == gen else { return }
            self.loadingFolders.remove(directory)
            self.directoryTasks[directory] = nil
            self.loadedChildren[directory] = children
            if directory == self.rootURL {
                self.isRootEmpty = children.isEmpty
            }
            self.rebuildVisibleRows()
        }
    }

    private func startBackgroundIndexing(root: URL) {
        indexTask?.cancel()
        isIndexing = true
        let gen = rootGeneration

        indexTask = Task { [weak self] in
            let files = await Task.detached(priority: .utility) {
                Self.buildSearchIndex(root: root, maxFiles: 50_000)
            }.value

            guard !Task.isCancelled, let self = self, self.rootGeneration == gen else { return }
            self.indexedFiles = files
            self.isIndexing = false
            if !self.filterQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if self.searchScope == .fullText {
                    self.startFullTextSearch(query: self.filterQuery)
                } else {
                    self.rebuildVisibleRows()
                }
            }
        }
    }

    private func scheduleFilterRebuild() {
        filterDebounceTask?.cancel()
        fullTextSearchTask?.cancel()
        let trimmed = filterQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            isFullTextSearching = false
            totalSearchMatches = 0
            matchedFileCount = 0
            fullTextGroups = []
            collapsedFullTextFiles.removeAll()
            rebuildVisibleRows()
            return
        }
        if searchScope == .fullText {
            isFullTextSearching = true
            let capturedQuery = trimmed
            filterDebounceTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 120_000_000)
                guard !Task.isCancelled, let self = self else { return }
                self.startFullTextSearch(query: capturedQuery)
            }
            return
        }
        isFullTextSearching = false
        filterDebounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 70_000_000)
            guard !Task.isCancelled, let self = self else { return }
            self.rebuildVisibleRows()
        }
    }

    private func startFullTextSearch(query rawQuery: String) {
        fullTextSearchTask?.cancel()
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let root = rootURL else {
            isFullTextSearching = false
            fullTextGroups = []
            visibleRows = []
            totalSearchMatches = 0
            matchedFileCount = 0
            return
        }

        let candidates = allKnownFiles.filter { !$0.fileKind.isBinaryMedia }
        let gen = rootGeneration
        isFullTextSearching = true

        fullTextSearchTask = Task { [weak self] in
            let groups = await Task.detached(priority: .userInitiated) {
                await Self.scanFilesForFullText(candidates: candidates, root: root, query: trimmed)
            }.value

            guard !Task.isCancelled, let self = self, self.rootGeneration == gen, self.searchScope == .fullText else { return }
            self.fullTextGroups = groups
            self.collapsedFullTextFiles.removeAll()
            self.matchedFileCount = groups.count
            self.totalSearchMatches = groups.reduce(0) { $0 + $1.totalHitsInFile }
            self.isFullTextSearching = false
            self.rebuildFullTextVisibleRows()
        }
    }

    private func rebuildFullTextVisibleRows() {
        var rows: [FlatSidebarRow] = []
        rows.reserveCapacity(fullTextGroups.count * 4)
        for group in fullTextGroups {
            let normURL = Self.normalizeURL(group.node.url)
            let isExpanded = !collapsedFullTextFiles.contains(normURL)
            rows.append(
                FlatSidebarRow(
                    id: "ft-file::\(normURL.path)",
                    depth: 0,
                    kind: .fullTextFileHeader(group.node, relativePath: group.relativePath, hitCount: group.totalHitsInFile),
                    isExpanded: isExpanded,
                    isLoading: false
                )
            )
            if isExpanded {
                for (idx, hit) in group.hits.enumerated() {
                    rows.append(
                        FlatSidebarRow(
                            id: "ft-hit::\(normURL.path)::\(hit.lineNumber)::\(idx)",
                            depth: 1,
                            kind: .fullTextHit(group.node, hit),
                            isExpanded: false,
                            isLoading: false
                        )
                    )
                }
            }
        }
        visibleRows = rows
    }

    private func rebuildVisibleRows() {
        guard let root = rootURL else {
            visibleRows = []
            totalSearchMatches = 0
            return
        }

        let query = filterQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !query.isEmpty {
            if searchScope == .fullText {
                rebuildFullTextVisibleRows()
                return
            }
            let rootPath = root.standardizedFileURL.path
            let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
            let pool = allKnownFiles
            var matches: [(FileNode, String, Int)] = []
            matches.reserveCapacity(min(pool.count, 256))

            for file in pool {
                let lowerName = file.name.lowercased()
                let stdPath = file.url.standardizedFileURL.path
                let relPath = stdPath.hasPrefix(prefix) ? String(stdPath.dropFirst(prefix.count)) : file.name
                let lowerRel = relPath.lowercased()

                if lowerName.contains(query) {
                    let score = lowerName.hasPrefix(query) ? 2 : 1
                    matches.append((file, relPath, score))
                } else if lowerRel.contains(query) {
                    matches.append((file, relPath, 0))
                }
            }

            matches.sort { lhs, rhs in
                if lhs.2 != rhs.2 { return lhs.2 > rhs.2 }
                return lhs.1.localizedStandardCompare(rhs.1) == .orderedAscending
            }

            totalSearchMatches = matches.count
            let capped = matches.prefix(400)
            visibleRows = capped.map { file, rel, _ in
                FlatSidebarRow(
                    id: "search::\(file.url.path)",
                    depth: 0,
                    kind: .searchResult(file, relativePath: rel),
                    isExpanded: false,
                    isLoading: false
                )
            }
            return
        }

        totalSearchMatches = 0
        var rows: [FlatSidebarRow] = []
        rows.reserveCapacity(128)

        func appendChildren(of dir: URL, depth: Int) {
            guard let children = loadedChildren[dir] else { return }
            if children.isEmpty && depth > 0 {
                rows.append(
                    FlatSidebarRow(
                        id: "empty::\(dir.path)",
                        depth: depth,
                        kind: .emptyPlaceholder(parentURL: dir),
                        isExpanded: false,
                        isLoading: false
                    )
                )
                return
            }

            for node in children {
                if node.isDirectory {
                    let expanded = expandedFolders.contains(node.url)
                    let loading = loadingFolders.contains(node.url)
                    rows.append(
                        FlatSidebarRow(
                            id: "dir::\(node.url.path)",
                            depth: depth,
                            kind: .directory(node),
                            isExpanded: expanded,
                            isLoading: loading
                        )
                    )
                    if expanded && !loading {
                        appendChildren(of: node.url, depth: depth + 1)
                    }
                } else {
                    rows.append(
                        FlatSidebarRow(
                            id: "file::\(node.url.path)",
                            depth: depth,
                            kind: .file(node),
                            isExpanded: false,
                            isLoading: false
                        )
                    )
                }
            }
        }

        appendChildren(of: root, depth: 0)
        visibleRows = rows
    }

    // MARK: - Nonisolated Disk Scanning Helpers

    nonisolated private static func isSupportedFile(url: URL, lowerName: String) -> Bool {
        let ext = url.pathExtension.lowercased()
        return FileKind.markdownExtensions.contains(ext)
            || FileKind.codeExtensions.contains(ext)
            || FileKind.imageExtensions.contains(ext)
            || FileKind.pdfExtensions.contains(ext)
            || FileKind.allowedExtensionlessNames.contains(lowerName)
            || FileKind.allowedHiddenFiles.contains(lowerName)
    }

    nonisolated private static func listDirectChildren(of directory: URL) -> [FileNode] {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: []
        ) else {
            return []
        }

        var dirs: [FileNode] = []
        var files: [FileNode] = []
        dirs.reserveCapacity(items.count / 4)
        files.reserveCapacity(items.count)

        for rawItem in items {
            let item = normalizeURL(rawItem)
            let name = item.lastPathComponent
            let lowerName = name.lowercased()
            if ignoredDirectoryNames.contains(name) || name.hasSuffix(".app") { continue }

            let values = try? item.resourceValues(forKeys: [.isDirectoryKey])
            let isDir = values?.isDirectory ?? false

            if name.hasPrefix(".") {
                if isDir || !FileKind.allowedHiddenFiles.contains(lowerName) {
                    continue
                }
            }

            if isDir {
                dirs.append(FileNode(id: item, url: item, name: name, isDirectory: true, children: nil))
            } else if isSupportedFile(url: item, lowerName: lowerName) {
                files.append(FileNode(id: item, url: item, name: name, isDirectory: false, children: nil))
            }
        }

        dirs.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        files.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return dirs + files
    }

    nonisolated private static func buildSearchIndex(root: URL, maxFiles: Int) -> [FileNode] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsPackageDescendants]
        ) else {
            return []
        }

        var results: [FileNode] = []
        results.reserveCapacity(256)
        var visited = 0

        while let rawURL = enumerator.nextObject() as? URL {
            visited += 1
            if (visited & 0xFF) == 0 && Task.isCancelled {
                return []
            }

            let url = normalizeURL(rawURL)
            let name = url.lastPathComponent
            let lowerName = name.lowercased()

            let values = try? url.resourceValues(forKeys: [.isDirectoryKey])
            let isDir = values?.isDirectory ?? false

            if isDir {
                if ignoredDirectoryNames.contains(name) || name.hasPrefix(".") || name.hasSuffix(".app") {
                    enumerator.skipDescendants()
                }
                continue
            }

            if name.hasPrefix(".") && !FileKind.allowedHiddenFiles.contains(lowerName) {
                continue
            }

            if isSupportedFile(url: url, lowerName: lowerName) {
                results.append(FileNode(id: url, url: url, name: name, isDirectory: false, children: nil))
                if results.count >= maxFiles {
                    break
                }
            }
        }

        return results
    }

    nonisolated private static func scanFilesForFullText(
        candidates: [FileNode],
        root: URL,
        query: String
    ) async -> [FullTextFileGroup] {
        guard !candidates.isEmpty, !query.isEmpty else { return [] }
        let rootPath = root.standardizedFileURL.path
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        let workerCount = min(8, max(1, candidates.count))
        let chunkSize = (candidates.count + workerCount - 1) / workerCount

        var allGroups: [FullTextFileGroup] = await withTaskGroup(
            of: [FullTextFileGroup].self,
            returning: [FullTextFileGroup].self
        ) { group in
            for w in 0..<workerCount {
                let start = w * chunkSize
                guard start < candidates.count else { break }
                let slice = Array(candidates[start..<min(start + chunkSize, candidates.count)])
                group.addTask {
                    var local: [FullTextFileGroup] = []
                    for file in slice {
                        if Task.isCancelled { return [] }
                        if let matchedGroup = scanSingleFile(file: file, rootPrefix: prefix, query: query) {
                            local.append(matchedGroup)
                        }
                    }
                    return local
                }
            }
            var merged: [FullTextFileGroup] = []
            for await part in group {
                if Task.isCancelled { return [] }
                merged.append(contentsOf: part)
            }
            return merged
        }

        allGroups.sort { lhs, rhs in
            if lhs.node.isMarkdown != rhs.node.isMarkdown {
                return lhs.node.isMarkdown
            }
            if lhs.totalHitsInFile != rhs.totalHitsInFile {
                return lhs.totalHitsInFile > rhs.totalHitsInFile
            }
            return lhs.relativePath.localizedStandardCompare(rhs.relativePath) == .orderedAscending
        }

        return Array(allGroups.prefix(150))
    }

    nonisolated private static func scanSingleFile(
        file: FileNode,
        rootPrefix: String,
        query: String
    ) -> FullTextFileGroup? {
        guard let values = try? file.url.resourceValues(forKeys: [.fileSizeKey]),
              let size = values.fileSize,
              size > 0,
              size <= 2_000_000 else {
            return nil
        }
        guard let data = try? Data(contentsOf: file.url, options: [.mappedIfSafe]) else { return nil }
        // Skip binary blobs containing NUL bytes in prefix
        if data.prefix(512).contains(0) { return nil }

        let content: String
        if let utf8 = String(data: data, encoding: .utf8) {
            content = utf8
        } else {
            let gb18030 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
            if let gb = String(data: data, encoding: gb18030) {
                content = gb
            } else {
                return nil
            }
        }

        guard content.range(of: query, options: [.caseInsensitive]) != nil else { return nil }

        var hits: [FullTextLineHit] = []
        var totalHits = 0
        var lineNum = 0

        content.enumerateLines { rawLine, _ in
            lineNum += 1
            var searchStart = rawLine.startIndex
            while let matchRange = rawLine.range(of: query, options: [.caseInsensitive], range: searchStart..<rawLine.endIndex) {
                totalHits += 1
                if hits.count < 25 {
                    let snippet = buildLineSnippet(in: rawLine, matchRange: matchRange, lineNumber: lineNum)
                    hits.append(snippet)
                }
                searchStart = matchRange.upperBound
                if hits.count >= 25 {
                    // Count remaining lines quickly at most one per iteration or break inner loop
                    break
                }
            }
        }

        guard totalHits > 0 else { return nil }
        let stdPath = file.url.standardizedFileURL.path
        let relPath = stdPath.hasPrefix(rootPrefix) ? String(stdPath.dropFirst(rootPrefix.count)) : file.name
        return FullTextFileGroup(node: file, relativePath: relPath, hits: hits, totalHitsInFile: totalHits)
    }

    nonisolated private static func buildLineSnippet(
        in rawLine: String,
        matchRange: Range<String.Index>,
        lineNumber: Int
    ) -> FullTextLineHit {
        let maxPrefix = 22
        let maxSuffix = 36

        let beforeCount = rawLine.distance(from: rawLine.startIndex, to: matchRange.lowerBound)
        let prefixStart: String.Index
        let hasLeadingEllipsis: Bool
        if beforeCount > maxPrefix {
            prefixStart = rawLine.index(matchRange.lowerBound, offsetBy: -maxPrefix)
            hasLeadingEllipsis = true
        } else {
            prefixStart = rawLine.startIndex
            hasLeadingEllipsis = false
        }

        let afterCount = rawLine.distance(from: matchRange.upperBound, to: rawLine.endIndex)
        let suffixEnd: String.Index
        let hasTrailingEllipsis: Bool
        if afterCount > maxSuffix {
            suffixEnd = rawLine.index(matchRange.upperBound, offsetBy: maxSuffix)
            hasTrailingEllipsis = true
        } else {
            suffixEnd = rawLine.endIndex
            hasTrailingEllipsis = false
        }

        let rawPrefix = String(rawLine[prefixStart..<matchRange.lowerBound]).replacingOccurrences(of: "\t", with: " ")
        let cleanPrefix = hasLeadingEllipsis ? "…" + rawPrefix : String(rawPrefix.drop(while: { $0 == " " }))
        let matched = String(rawLine[matchRange])
        let rawSuffix = String(rawLine[matchRange.upperBound..<suffixEnd]).replacingOccurrences(of: "\t", with: " ")
        let cleanSuffix = hasTrailingEllipsis ? rawSuffix + "…" : rawSuffix.trimmingCharacters(in: .whitespacesAndNewlines)

        return FullTextLineHit(
            lineNumber: lineNumber,
            prefix: cleanPrefix,
            matched: matched,
            suffix: cleanSuffix
        )
    }
}
