import SwiftUI

struct SidebarView: View {
    @ObservedObject var state: AppState
    @ObservedObject var store: SidebarStore
    @FocusState private var isSearchFieldFocused: Bool

    private var p: ThemePalette { state.theme.palette }

    var body: some View {
        filesTabContent
            .padding(.top, 6)
            .background(
                AccessibleMaterialSurface(
                    material: .sidebar,
                    tintColor: p.sidebarBg,
                    tintOpacity: state.theme.isDark ? 0.72 : 0.65
                )
            )
    }

    // MARK: - Files Tab

    private var filesTabContent: some View {
        let queryTrimmed = store.filterQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let isFiltering = !queryTrimmed.isEmpty

        return VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text(store.rootURL?.lastPathComponent ?? "未打开目录")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(p.textMuted)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(store.rootURL?.path ?? "")

                Spacer()

                SidebarHeaderButton(systemName: "doc.badge.plus", helpText: "新建空文件 (⇧⌘N)", palette: p) {
                    state.newEmptyFileInFolder()
                }

                if store.rootURL != nil {
                    SidebarHeaderButton(systemName: "folder.badge.plus", helpText: "在当前目录新建子文件夹", palette: p) {
                        state.newFolderInDirectory(store.rootURL)
                    }
                }

                SidebarHeaderButton(systemName: "folder", helpText: "打开其他文件夹 (⇧⌘O)", palette: p) {
                    state.openFolderPanel()
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)

            if store.rootURL != nil && !store.isRootEmpty {
                VStack(spacing: 5) {
                    HStack(spacing: 6) {
                        Image(systemName: store.searchScope == .fullText ? "doc.text.magnifyingglass" : "magnifyingglass")
                            .font(.system(size: 11))
                            .foregroundStyle(store.searchScope == .fullText ? p.accent : p.textMuted)
                        TextField(
                            store.searchScope == .fullText ? "跨文档搜索正文内容… (⇧⌘F)" : "全目录检索文件名…",
                            text: $store.filterQuery
                        )
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(p.textPrimary)
                        .focused($isSearchFieldFocused)

                        if (store.isIndexing || store.isFullTextSearching) && isFiltering {
                            ProgressView()
                                .controlSize(.mini)
                                .scaleEffect(0.75)
                        } else if !store.filterQuery.isEmpty {
                            Button {
                                store.filterQuery = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 12))
                                    .foregroundStyle(p.textMuted)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("清除搜索"))
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(p.surfaceHover))

                    HStack(spacing: 4) {
                        ForEach(SidebarSearchScope.allCases) { scope in
                            let active = (store.searchScope == scope)
                            Button {
                                withAnimation(.easeInOut(duration: 0.12)) {
                                    store.searchScope = scope
                                }
                            } label: {
                                Text(scope.rawValue)
                                    .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                                    .foregroundStyle(active ? p.accent : p.textMuted)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 3)
                                    .background(
                                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                                            .fill(active ? p.accentSoftBg : Color.clear)
                                    )
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(2)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(p.surfaceHover.opacity(0.65)))
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 6)
                .onChange(of: state.sidebarSearchFocusID) { _ in
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                        isSearchFieldFocused = true
                    }
                }
            }

            if store.rootURL == nil || (store.isRootEmpty && !isFiltering) {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "folder")
                        .font(.system(size: 24, weight: .regular))
                        .foregroundStyle(p.textMuted.opacity(0.80))
                    Text(store.rootURL == nil ? "拖入文件夹或点击打开" : "暂无可预览文件")
                        .font(.system(size: 12))
                        .foregroundStyle(p.textMuted)
                    Button("打开文件夹") {
                        state.openFolderPanel()
                    }
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(p.surfaceHover)
                    .foregroundStyle(p.textPrimary)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .buttonStyle(.plain)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 12)
            } else if store.visibleRows.isEmpty && isFiltering {
                VStack(spacing: 6) {
                    Spacer()
                    Text((store.isIndexing || store.isFullTextSearching)
                         ? (store.searchScope == .fullText ? "正在并发检索文档正文…" : "正在建立全目录索引…")
                         : (store.searchScope == .fullText ? "未在文档正文中找到「\(queryTrimmed)」" : "没有匹配「\(queryTrimmed)」的文件"))
                        .font(.system(size: 12))
                        .foregroundStyle(p.textMuted)
                        .multilineTextAlignment(.center)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 12)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        if isFiltering && store.searchScope == .fullText && store.matchedFileCount > 0 {
                            Text("在 \(store.matchedFileCount) 个文件中找到 \(store.totalSearchMatches) 处命中")
                                .font(.system(size: 10.5))
                                .foregroundStyle(p.textMuted)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                        } else if isFiltering && store.totalSearchMatches > 400 {
                            Text("共找到 \(store.totalSearchMatches) 项，当前展示前 400 项")
                                .font(.system(size: 10.5))
                                .foregroundStyle(p.textMuted)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                        }

                        ForEach(store.visibleRows) { row in
                            FlatSidebarRowView(
                                row: row,
                                selectedFileURL: state.currentFileURL,
                                companionSplitFileURL: state.activeTab.isPairedSplit
                                    ? (state.activeTab.effectiveFocusedSlot == .primary ? state.activeTab.secondary?.fileURL : state.activeTab.primary.fileURL)
                                    : nil,
                                palette: p,
                                onToggleFolder: { url in
                                    store.toggleFolder(url)
                                },
                                onToggleFullTextGroup: { url in
                                    store.toggleFullTextFileGroup(url)
                                },
                                onOpenFile: { url in
                                    if NSEvent.modifierFlags.contains(.option) {
                                        state.openInSplit(url: url)
                                    } else {
                                        state.openFile(url: url)
                                    }
                                },
                                onOpenFullTextHit: { url, line in
                                    if NSEvent.modifierFlags.contains(.option) {
                                        state.openInSplit(url: url, targetLine: line, highlightTerm: queryTrimmed)
                                    } else {
                                        state.openFile(url: url, targetLine: line, highlightTerm: queryTrimmed)
                                    }
                                },
                                state: state
                            )
                        }
                    }
                    .padding(.vertical, 4)
                    .padding(.horizontal, 6)
                }
            }
        }
    }
}

private struct SidebarHeaderButton: View {
    let systemName: String
    let helpText: String
    let palette: ThemePalette
    let action: () -> Void

    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12))
                .foregroundStyle(hover.isHovered ? palette.textPrimary : palette.textMuted)
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(hover.isHovered ? palette.surfaceHover : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.isHovered = $0 }
        .help(helpText)
        .accessibilityLabel(Text(helpText))
    }
}

private struct FlatSidebarRowView: View {
    let row: FlatSidebarRow
    let selectedFileURL: URL?
    let companionSplitFileURL: URL?
    let palette: ThemePalette
    let onToggleFolder: (URL) -> Void
    let onToggleFullTextGroup: (URL) -> Void
    let onOpenFile: (URL) -> Void
    let onOpenFullTextHit: (URL, Int) -> Void
    let state: AppState

    @StateObject private var hover = HoverState()

    private func iconName(for kind: FileKind) -> String {
        switch kind {
        case .markdown: return "doc.richtext"
        case .image: return "photo"
        case .pdf: return "doc.text.fill"
        case .code: return "chevron.left.forwardslash.chevron.right"
        }
    }

    private func iconColor(for kind: FileKind, isSelected: Bool) -> Color {
        if isSelected { return palette.accent }
        switch kind {
        case .markdown: return palette.textMuted
        case .image: return palette.imageIconTint.opacity(0.90)
        case .pdf: return palette.pdfIconTint
        case .code: return palette.codeIconTint.opacity(0.90)
        }
    }

    private func treeLeadingIndent(depth: Int, extra: CGFloat) -> CGFloat {
        let base: CGFloat = depth <= 4
            ? CGFloat(depth) * 12
            : CGFloat(48 + min(depth - 4, 5) * 6)
        return base + extra
    }

    var body: some View {
        switch row.kind {
        case .directory(let node):
            Button {
                onToggleFolder(node.url)
            } label: {
                HStack(spacing: 5) {
                    if row.isLoading {
                        ProgressView()
                            .controlSize(.mini)
                            .scaleEffect(0.65)
                            .frame(width: 11, height: 11)
                    } else {
                        Image(systemName: row.isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(palette.textMuted)
                            .frame(width: 11)
                    }
                    Image(systemName: "folder.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.accent.opacity(0.85))
                    Text(node.name)
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                }
                .padding(.leading, treeLeadingIndent(depth: row.depth, extra: 6))
                .padding(.trailing, 8)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(hover.isHovered ? palette.surfaceHover : Color.clear)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hover.isHovered = $0 }
            .help(node.name)
            .contextMenu {
                Button("新建子文件夹…") { state.newFolderInDirectory(node.url) }
                Button("重命名…") { state.renameFileOrFolder(node.url) }
                Divider()
                Button("复制") { state.copyFileToClipboard(node.url) }
                Button("复制路径") { state.copyFilePath(node.url) }
                Button("复制相对路径") { state.copyRelativePath(node.url) }
                Button("复制文件夹名") { state.copyFileName(node.url) }
                Divider()
                Button("在访达中显示") { state.revealInFinder(node.url) }
                Button("移到废纸篓", role: .destructive) { state.moveToTrash(node.url) }
            }

        case .file(let node):
            let isSelected = (selectedFileURL?.standardizedFileURL == node.url.standardizedFileURL)
            let isCompanion = !isSelected && (companionSplitFileURL?.standardizedFileURL == node.url.standardizedFileURL)
            Button {
                onOpenFile(node.url)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: iconName(for: node.fileKind))
                        .font(.system(size: 11.5))
                        .foregroundStyle(iconColor(for: node.fileKind, isSelected: isSelected || isCompanion))
                        .frame(width: 15)
                    Text(node.name)
                        .font(.system(size: 12.5, weight: isSelected ? .medium : .regular))
                        .foregroundStyle(isSelected ? palette.textPrimary : palette.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    if isCompanion {
                        Image(systemName: "square.split.2x1")
                            .font(.system(size: 10))
                            .foregroundStyle(palette.accent.opacity(0.85))
                    }
                }
                .padding(.leading, treeLeadingIndent(depth: row.depth, extra: 22))
                .padding(.trailing, 8)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isSelected ? palette.activeTabBg : (isCompanion ? palette.accentSoftBg.opacity(0.45) : (hover.isHovered ? palette.surfaceHover : Color.clear)))
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hover.isHovered = $0 }
            .help("\(node.name)（按住 ⌥ 点击可在分屏中打开）")
            .contextMenu {
                Button("在分屏中对照打开 (⌥+点击)") { state.openInSplit(url: node.url) }
                Divider()
                Button("重命名…") { state.renameFileOrFolder(node.url) }
                Divider()
                Button("复制") { state.copyFileToClipboard(node.url) }
                Button("复制路径") { state.copyFilePath(node.url) }
                Button("复制相对路径") { state.copyRelativePath(node.url) }
                Button("复制文件名") { state.copyFileName(node.url) }
                Divider()
                Button("在访达中显示") { state.revealInFinder(node.url) }
                Button("移到废纸篓", role: .destructive) { state.moveToTrash(node.url) }
            }

        case .emptyPlaceholder:
            HStack(spacing: 5) {
                Text("空文件夹")
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.textMuted.opacity(0.65))
                    .italic()
                Spacer()
            }
            .padding(.leading, treeLeadingIndent(depth: row.depth, extra: 22))
            .padding(.trailing, 8)
            .padding(.vertical, 4)

        case .searchResult(let node, let relativePath):
            let isSelected = (selectedFileURL?.standardizedFileURL == node.url.standardizedFileURL)
            let parentDir = (relativePath as NSString).deletingLastPathComponent
            Button {
                onOpenFile(node.url)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: iconName(for: node.fileKind))
                        .font(.system(size: 11.5))
                        .foregroundStyle(iconColor(for: node.fileKind, isSelected: isSelected))
                        .frame(width: 15)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(node.name)
                            .font(.system(size: 12.5, weight: isSelected ? .medium : .regular))
                            .foregroundStyle(isSelected ? palette.textPrimary : palette.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if !parentDir.isEmpty {
                            Text(parentDir)
                                .font(.system(size: 10.5))
                                .foregroundStyle(palette.textMuted)
                                .lineLimit(1)
                                .truncationMode(.head)
                        }
                    }
                    Spacer()
                }
                .padding(.leading, 8)
                .padding(.trailing, 8)
                .padding(.vertical, 4.5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isSelected ? palette.activeTabBg : (hover.isHovered ? palette.surfaceHover : Color.clear))
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hover.isHovered = $0 }
            .help(relativePath)
            .contextMenu {
                Button("在分屏中对照打开 (⌥+点击)") { state.openInSplit(url: node.url) }
                Divider()
                Button("重命名…") { state.renameFileOrFolder(node.url) }
                Divider()
                Button("复制") { state.copyFileToClipboard(node.url) }
                Button("复制路径") { state.copyFilePath(node.url) }
                Button("复制相对路径") { state.copyRelativePath(node.url) }
                Button("复制文件名") { state.copyFileName(node.url) }
                Divider()
                Button("在访达中显示") { state.revealInFinder(node.url) }
                Button("移到废纸篓", role: .destructive) { state.moveToTrash(node.url) }
            }

        case .fullTextFileHeader(let node, let relativePath, let hitCount):
            let isSelected = (selectedFileURL?.standardizedFileURL == node.url.standardizedFileURL)
            Button {
                onToggleFullTextGroup(node.url)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: row.isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.textMuted)
                        .frame(width: 11)
                    Image(systemName: iconName(for: node.fileKind))
                        .font(.system(size: 11.5))
                        .foregroundStyle(iconColor(for: node.fileKind, isSelected: isSelected))
                        .frame(width: 14)
                    Text(node.name)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isSelected ? palette.textPrimary : palette.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 4)
                    Text("\(hitCount)")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(palette.accent)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(palette.accentSoftBg))
                }
                .padding(.leading, 6)
                .padding(.trailing, 8)
                .padding(.vertical, 4.5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(hover.isHovered ? palette.surfaceHover : Color.clear)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hover.isHovered = $0 }
            .help(relativePath)
            .contextMenu {
                Button("打开文件") { state.openFile(url: node.url) }
                Button("在分屏中对照打开") { state.openInSplit(url: node.url) }
                Divider()
                Button("复制相对路径") { state.copyRelativePath(node.url) }
                Button("在访达中显示") { state.revealInFinder(node.url) }
            }

        case .fullTextHit(let node, let hit):
            Button {
                onOpenFullTextHit(node.url, hit.lineNumber)
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(hit.lineNumber)")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(palette.textMuted)
                        .frame(width: 28, alignment: .trailing)

                    (
                        Text(hit.prefix)
                            .foregroundColor(palette.textMuted)
                        + Text(hit.matched)
                            .fontWeight(.semibold)
                            .foregroundColor(palette.accent)
                        + Text(hit.suffix)
                            .foregroundColor(palette.textSecondary)
                    )
                    .font(.system(size: 11.5))
                    .lineLimit(1)
                    .truncationMode(.tail)

                    Spacer(minLength: 0)
                }
                .padding(.leading, 14)
                .padding(.trailing, 8)
                .padding(.vertical, 3.5)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(hover.isHovered ? palette.surfaceHover : Color.clear)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hover.isHovered = $0 }
            .help("第 \(hit.lineNumber) 行：\(hit.prefix)\(hit.matched)\(hit.suffix)")
        }
    }
}
