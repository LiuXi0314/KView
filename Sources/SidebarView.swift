import SwiftUI

struct SidebarView: View {
    @ObservedObject var state: AppState

    private var p: ThemePalette { state.theme.palette }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(state.rootFolderURL?.lastPathComponent ?? "目录")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(p.textMuted)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer()

                Button {
                    state.newEmptyFileInFolder()
                } label: {
                    Image(systemName: "doc.badge.plus")
                        .font(.system(size: 11.5))
                        .foregroundStyle(p.textMuted)
                }
                .buttonStyle(.plain)
                .help("在目录中新建空文件 (⇧⌘N)")

                Button {
                    state.openFolderPanel()
                } label: {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 11.5))
                        .foregroundStyle(p.textMuted)
                }
                .buttonStyle(.plain)
                .help("打开文件夹 (⇧⌘O)")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            if state.sidebarNodes.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "folder")
                        .font(.system(size: 22, weight: .light))
                        .foregroundStyle(p.textMuted.opacity(0.65))
                    Text(state.rootFolderURL == nil ? "拖入文件夹或点击打开" : "暂无可预览文件")
                        .font(.system(size: 11.5))
                        .foregroundStyle(p.textMuted)
                    Button("打开文件夹") {
                        state.openFolderPanel()
                    }
                    .font(.system(size: 11.5, weight: .medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(p.surfaceHover)
                    .foregroundStyle(p.textPrimary)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .buttonStyle(.plain)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 12)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(state.sidebarNodes) { node in
                            SidebarNodeRow(node: node, state: state, depth: 0)
                        }
                    }
                    .padding(.vertical, 4)
                    .padding(.horizontal, 6)
                }
            }
        }
        .background(p.sidebarBg)
    }
}

private struct SidebarNodeRow: View {
    let node: FileNode
    @ObservedObject var state: AppState
    let depth: Int

    private var p: ThemePalette { state.theme.palette }

    var isExpanded: Bool {
        !state.collapsedFolders.contains(node.url)
    }

    var isSelected: Bool {
        state.currentFileURL == node.url
    }

    private var iconName: String {
        switch node.fileKind {
        case .markdown: return "doc.richtext"
        case .image: return "photo"
        case .code: return "chevron.left.forwardslash.chevron.right"
        }
    }

    private var iconColor: Color {
        if isSelected { return p.accent }
        switch node.fileKind {
        case .markdown: return p.textMuted
        case .image: return p.imageIconTint.opacity(0.85)
        case .code: return p.codeIconTint.opacity(0.85)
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
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(p.textMuted)
                            .frame(width: 10)
                        Image(systemName: "folder.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(p.accent.opacity(0.80))
                        Text(node.name)
                            .font(.system(size: 12))
                            .foregroundStyle(p.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                    }
                    .padding(.leading, CGFloat(depth) * 12 + 6)
                    .padding(.trailing, 8)
                    .padding(.vertical, 4.5)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(node.name)
                .contextMenu {
                    Button("复制") { state.copyFileToClipboard(node.url) }
                    Button("复制路径") { state.copyFilePath(node.url) }
                    Button("复制相对路径") { state.copyRelativePath(node.url) }
                    Button("复制文件夹名") { state.copyFileName(node.url) }
                    Divider()
                    Button("在 Finder 中显示") { state.revealInFinder(node.url) }
                }

                if isExpanded, let children = node.children {
                    ForEach(children) { child in
                        SidebarNodeRow(node: child, state: state, depth: depth + 1)
                    }
                }
            }
        } else {
            Button {
                state.openFile(url: node.url)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: iconName)
                        .font(.system(size: 10.5))
                        .foregroundStyle(iconColor)
                        .frame(width: 14)
                    Text(node.name)
                        .font(.system(size: 12, weight: isSelected ? .medium : .regular))
                        .foregroundStyle(isSelected ? p.textPrimary : p.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                }
                .padding(.leading, CGFloat(depth) * 12 + 21)
                .padding(.trailing, 8)
                .padding(.vertical, 4.5)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(isSelected ? p.activeTabBg : Color.clear)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(node.name)
            .contextMenu {
                Button("复制") { state.copyFileToClipboard(node.url) }
                Button("复制路径") { state.copyFilePath(node.url) }
                Button("复制相对路径") { state.copyRelativePath(node.url) }
                Button("复制文件名") { state.copyFileName(node.url) }
                Divider()
                Button("在 Finder 中显示") { state.revealInFinder(node.url) }
            }
        }
    }
}
