import SwiftUI

struct SidebarView: View {
    @ObservedObject var state: AppState

    private var p: ThemePalette { state.theme.palette }

    var body: some View {
        VStack(spacing: 0) {
            // Segmented Switch: 目录 / 大纲
            HStack(spacing: 2) {
                ForEach(SidebarTab.allCases) { tab in
                    let active = (state.sidebarTab == tab)
                    Button {
                        withAnimation(.easeInOut(duration: 0.14)) {
                            state.sidebarTab = tab
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: tab == .files ? "folder" : "list.bullet.indent")
                                .font(.system(size: 11.5))
                            Text(tab.rawValue)
                                .font(.system(size: 12, weight: active ? .semibold : .regular))
                            if tab == .outline && !state.outlineHeadings.isEmpty {
                                Text("\(state.outlineHeadings.count)")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(active ? p.accent : p.textMuted)
                            }
                        }
                        .foregroundStyle(active ? p.textPrimary : p.textMuted)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(active ? p.activeTabBg : Color.clear)
                                .shadow(color: active && !state.theme.isDark ? Color.black.opacity(0.07) : Color.clear, radius: 1.5, y: 0.5)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(tab.rawValue))
                }
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(p.surfaceHover))
            .padding(.horizontal, 10)
            .padding(.top, 10)
            .padding(.bottom, 6)

            if state.sidebarTab == .files {
                filesTabContent
            } else {
                outlineTabContent
            }
        }
        .background(
            ZStack {
                VisualEffectBackground(material: .sidebar, blendingMode: .withinWindow)
                p.sidebarBg.opacity(state.theme.isDark ? 0.72 : 0.65)
            }
        )
    }

    // MARK: - Files Tab

    private var filesTabContent: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text(state.rootFolderURL?.lastPathComponent ?? "未打开目录")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(p.textMuted)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(state.rootFolderURL?.path ?? "")

                Spacer()

                SidebarHeaderButton(systemName: "doc.badge.plus", helpText: "新建空文件 (⇧⌘N)", palette: p) {
                    state.newEmptyFileInFolder()
                }

                if state.rootFolderURL != nil {
                    SidebarHeaderButton(systemName: "folder.badge.plus", helpText: "在当前目录新建子文件夹", palette: p) {
                        state.newFolderInDirectory(state.rootFolderURL)
                    }
                }

                SidebarHeaderButton(systemName: "folder", helpText: "打开其他文件夹 (⇧⌘O)", palette: p) {
                    state.openFolderPanel()
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)

            if !state.sidebarNodes.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(p.textMuted)
                    TextField("过滤文件名…", text: $state.sidebarFilterQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(p.textPrimary)
                    if !state.sidebarFilterQuery.isEmpty {
                        Button {
                            state.sidebarFilterQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(p.textMuted)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("清除过滤"))
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(p.surfaceHover))
                .padding(.horizontal, 10)
                .padding(.bottom, 6)
            }

            let nodes = state.filteredSidebarNodes
            if state.sidebarNodes.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "folder")
                        .font(.system(size: 24, weight: .regular))
                        .foregroundStyle(p.textMuted.opacity(0.80))
                    Text(state.rootFolderURL == nil ? "拖入文件夹或点击打开" : "暂无可预览文件")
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
            } else if nodes.isEmpty {
                VStack(spacing: 6) {
                    Spacer()
                    Text("没有匹配「\(state.sidebarFilterQuery)」的文件")
                        .font(.system(size: 12))
                        .foregroundStyle(p.textMuted)
                        .multilineTextAlignment(.center)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 12)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(nodes) { node in
                            SidebarNodeRow(
                                node: node,
                                state: state,
                                depth: 0,
                                forceExpand: !state.sidebarFilterQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            )
                        }
                    }
                    .padding(.vertical, 4)
                    .padding(.horizontal, 6)
                }
            }
        }
    }

    // MARK: - Outline (TOC) Tab

    private var outlineTabContent: some View {
        let headings = state.outlineHeadings
        return VStack(spacing: 0) {
            if !state.currentFileKind.isMarkdown {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "doc.text")
                        .font(.system(size: 22, weight: .regular))
                        .foregroundStyle(p.textMuted.opacity(0.80))
                    Text("大纲视图仅支持 Markdown 文档")
                        .font(.system(size: 12))
                        .foregroundStyle(p.textMuted)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 12)
            } else if headings.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "list.bullet.indent")
                        .font(.system(size: 22, weight: .regular))
                        .foregroundStyle(p.textMuted.opacity(0.80))
                    Text("当前文档暂无 # 标题")
                        .font(.system(size: 12))
                        .foregroundStyle(p.textMuted)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 12)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(headings) { item in
                            OutlineHeadingRow(item: item, palette: p) {
                                state.jumpToHeading(item)
                            }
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
                .frame(width: 24, height: 24)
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

private struct OutlineHeadingRow: View {
    let item: HeadingItem
    let palette: ThemePalette
    let action: () -> Void

    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text("H\(item.level)")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(item.level <= 2 ? palette.accent : palette.textMuted)
                    .frame(width: 20, alignment: .leading)

                Text(item.title)
                    .font(.system(size: item.level == 1 ? 13 : 12.5, weight: item.level <= 2 ? .medium : .regular))
                    .foregroundStyle(item.level <= 2 ? palette.textPrimary : palette.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 0)
            }
            .padding(.leading, CGFloat(max(0, item.level - 1)) * 10 + 8)
            .padding(.trailing, 8)
            .padding(.vertical, 5.5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(hover.isHovered ? palette.surfaceHover : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.isHovered = $0 }
        .help(item.title)
    }
}

private struct SidebarNodeRow: View {
    let node: FileNode
    @ObservedObject var state: AppState
    let depth: Int
    var forceExpand: Bool = false

    @StateObject private var hover = HoverState()

    private var p: ThemePalette { state.theme.palette }

    var isExpanded: Bool {
        forceExpand || !state.collapsedFolders.contains(node.url)
    }

    var isSelected: Bool {
        state.currentFileURL == node.url
    }

    private var iconName: String {
        switch node.fileKind {
        case .markdown: return "doc.richtext"
        case .image: return "photo"
        case .pdf: return "doc.text.fill"
        case .code: return "chevron.left.forwardslash.chevron.right"
        }
    }

    private var iconColor: Color {
        if isSelected { return p.accent }
        switch node.fileKind {
        case .markdown: return p.textMuted
        case .image: return p.imageIconTint.opacity(0.90)
        case .pdf: return Color(red: 0.88, green: 0.36, blue: 0.38).opacity(0.90)
        case .code: return p.codeIconTint.opacity(0.90)
        }
    }

    var body: some View {
        if node.isDirectory {
            VStack(alignment: .leading, spacing: 1) {
                Button {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        if state.collapsedFolders.contains(node.url) {
                            state.collapsedFolders.remove(node.url)
                        } else {
                            state.collapsedFolders.insert(node.url)
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(p.textMuted)
                            .frame(width: 11)
                        Image(systemName: "folder.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(p.accent.opacity(0.85))
                        Text(node.name)
                            .font(.system(size: 12.5))
                            .foregroundStyle(p.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                    }
                    .padding(.leading, CGFloat(depth) * 12 + 6)
                    .padding(.trailing, 8)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(hover.isHovered ? p.surfaceHover : Color.clear)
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

                if isExpanded, let children = node.children {
                    ForEach(children) { child in
                        SidebarNodeRow(node: child, state: state, depth: depth + 1, forceExpand: forceExpand)
                    }
                }
            }
        } else {
            Button {
                state.openFile(url: node.url)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: iconName)
                        .font(.system(size: 11.5))
                        .foregroundStyle(iconColor)
                        .frame(width: 15)
                    Text(node.name)
                        .font(.system(size: 12.5, weight: isSelected ? .medium : .regular))
                        .foregroundStyle(isSelected ? p.textPrimary : p.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                }
                .padding(.leading, CGFloat(depth) * 12 + 22)
                .padding(.trailing, 8)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isSelected ? p.activeTabBg : (hover.isHovered ? p.surfaceHover : Color.clear))
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hover.isHovered = $0 }
            .help(node.name)
            .contextMenu {
                Button("重命名…") { state.renameFileOrFolder(node.url) }
                Divider()
                Button("复制") { state.copyFileToClipboard(node.url) }
                Button("复制路径") { state.copyFilePath(node.url) }
                Button("复制相对路径") { state.copyRelativePath(node.url) }
                Button("复制文件名") { state.copyFileName(node.url) }
                Divider()
                Button("在 Finder 中显示") { state.revealInFinder(node.url) }
                Button("移到废纸篓", role: .destructive) { state.moveToTrash(node.url) }
            }
        }
    }
}
