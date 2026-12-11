import AppKit
import SwiftUI

private struct QuickOpenItem: Identifiable {
    let id: URL
    let url: URL
    let name: String
    let relativePath: String
    let fileKind: FileKind
    let score: Int
}

final class QuickOpenModel: ObservableObject {
    @Published var query: String = ""
    @Published var selectedIndex: Int = 0
}

private struct QuickOpenSearchField: NSViewRepresentable {
    @Binding var text: String
    var theme: AppTheme
    var onMoveUp: () -> Void
    var onMoveDown: () -> Void
    var onSubmit: (Bool) -> Void
    var onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField()
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = NSFont.systemFont(ofSize: 15, weight: .regular)
        field.placeholderString = "输入文件名快速跳转（按住 ⌥ 回车或点击可在分屏打开）…"
        field.delegate = context.coordinator
        field.textColor = theme.palette.nsEditorText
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
        nsView.textColor = theme.palette.nsEditorText
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: QuickOpenSearchField
        init(_ parent: QuickOpenSearchField) { self.parent = parent }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.moveUp(_:)) {
                parent.onMoveUp()
                return true
            }
            if commandSelector == #selector(NSResponder.moveDown(_:)) {
                parent.onMoveDown()
                return true
            }
            if commandSelector == #selector(NSResponder.insertNewline(_:)) || commandSelector == #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)) {
                let inSplit = NSEvent.modifierFlags.contains(.option)
                parent.onSubmit(inSplit)
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                parent.onCancel()
                return true
            }
            return false
        }
    }
}

struct QuickOpenView: View {
    @ObservedObject var state: AppState
    @StateObject private var model = QuickOpenModel()

    private var p: ThemePalette { state.theme.palette }

    private var candidates: [QuickOpenItem] {
        var seen = Set<URL>()
        var pool: [(URL, String, FileKind)] = []

        for node in state.allSidebarFiles {
            if seen.insert(node.url).inserted {
                pool.append((node.url, node.name, node.fileKind))
            }
        }
        for tab in state.tabs {
            if let url = tab.primary.fileURL, seen.insert(url).inserted {
                pool.append((url, url.lastPathComponent, tab.primary.fileKind))
            }
            if let sec = tab.secondary, let url = sec.fileURL, seen.insert(url).inserted {
                pool.append((url, url.lastPathComponent, sec.fileKind))
            }
        }

        let q = model.query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var scored: [QuickOpenItem] = []

        for (url, name, kind) in pool {
            let rel = state.relativePath(for: url)
            if q.isEmpty {
                scored.append(QuickOpenItem(id: url, url: url, name: name, relativePath: rel, fileKind: kind, score: 0))
            } else if let s = fuzzyScore(query: q, name: name.lowercased(), path: rel.lowercased()) {
                scored.append(QuickOpenItem(id: url, url: url, name: name, relativePath: rel, fileKind: kind, score: s))
            }
        }

        if !q.isEmpty {
            scored.sort { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
        }
        return Array(scored.prefix(50))
    }

    private func fuzzyScore(query: String, name: String, path: String) -> Int? {
        if name == query { return 1000 }
        if name.hasPrefix(query) { return 850 - name.count }
        if name.contains(query) { return 700 - name.count }
        if path.contains(query) { return 550 - path.count }
        if let sub = subsequenceScore(query: query, target: name) {
            return 350 + sub
        }
        if let sub = subsequenceScore(query: query, target: path) {
            return 150 + sub
        }
        return nil
    }

    private func subsequenceScore(query: String, target: String) -> Int? {
        var qIdx = query.startIndex
        var tIdx = target.startIndex
        var consecutive = 0
        var bonus = 0
        while qIdx < query.endIndex && tIdx < target.endIndex {
            if query[qIdx] == target[tIdx] {
                consecutive += 1
                bonus += consecutive * 4
                qIdx = query.index(after: qIdx)
            } else {
                consecutive = 0
            }
            tIdx = target.index(after: tIdx)
        }
        return qIdx == query.endIndex ? bonus : nil
    }

    private func iconName(for kind: FileKind) -> String {
        switch kind {
        case .markdown: return "doc.richtext"
        case .image: return "photo"
        case .pdf: return "doc.text.fill"
        case .code: return "chevron.left.forwardslash.chevron.right"
        }
    }

    private func iconColor(for kind: FileKind, selected: Bool) -> Color {
        if selected { return p.accent }
        switch kind {
        case .markdown: return p.textMuted
        case .image: return p.imageIconTint.opacity(0.85)
        case .pdf: return p.pdfIconTint
        case .code: return p.codeIconTint.opacity(0.85)
        }
    }

    private func openSelected(inSplit: Bool = false) {
        let list = candidates
        guard !list.isEmpty else { return }
        let idx = min(max(model.selectedIndex, 0), list.count - 1)
        let target = list[idx]
        state.closeQuickOpen()
        if inSplit {
            state.openInSplit(url: target.url)
        } else {
            state.openFile(url: target.url)
        }
    }

    var body: some View {
        let items = candidates
        let safeIndex = items.isEmpty ? 0 : min(max(model.selectedIndex, 0), items.count - 1)

        ZStack(alignment: .top) {
            Color.black.opacity(state.theme.isDark ? 0.42 : 0.22)
                .ignoresSafeArea()
                .onTapGesture {
                    state.closeQuickOpen()
                }

            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(p.accent)

                    QuickOpenSearchField(
                        text: $model.query,
                        theme: state.theme,
                        onMoveUp: {
                            guard !items.isEmpty else { return }
                            model.selectedIndex = (safeIndex - 1 + items.count) % items.count
                        },
                        onMoveDown: {
                            guard !items.isEmpty else { return }
                            model.selectedIndex = (safeIndex + 1) % items.count
                        },
                        onSubmit: { inSplit in openSelected(inSplit: inSplit) },
                        onCancel: { state.closeQuickOpen() }
                    )
                    .frame(height: 24)

                    if !model.query.isEmpty {
                        Button {
                            model.query = ""
                            model.selectedIndex = 0
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(p.textMuted)
                                .frame(width: 24, height: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("清除搜索"))
                    }

                    Text("ESC")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(p.textMuted)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 4).fill(p.surfaceHover))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)

                Rectangle()
                    .fill(p.hairline)
                    .frame(height: 1)

                if items.isEmpty {
                    VStack(spacing: 6) {
                        Text(state.allSidebarFiles.isEmpty && state.tabs.allSatisfy { $0.fileURL == nil }
                             ? "当前尚未打开文件夹，请先按 ⇧⌘O 打开目录"
                             : "没有匹配的文件")
                            .font(.system(size: 12.5))
                            .foregroundStyle(p.textMuted)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 2) {
                                ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                                    let selected = (idx == safeIndex)
                                    Button {
                                        model.selectedIndex = idx
                                        openSelected(inSplit: NSEvent.modifierFlags.contains(.option))
                                    } label: {
                                        HStack(spacing: 9) {
                                            Image(systemName: iconName(for: item.fileKind))
                                                .font(.system(size: 12))
                                                .foregroundStyle(iconColor(for: item.fileKind, selected: selected))
                                                .frame(width: 16)

                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(item.name)
                                                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                                                    .foregroundStyle(selected ? p.textPrimary : p.textSecondary)
                                                    .lineLimit(1)
                                                    .truncationMode(.middle)

                                                if item.relativePath != item.name {
                                                    Text(item.relativePath)
                                                        .font(.system(size: 10.5))
                                                        .foregroundStyle(p.textMuted)
                                                        .lineLimit(1)
                                                        .truncationMode(.middle)
                                                }
                                            }

                                            Spacer()

                                            Text(item.fileKind.displayLabel)
                                                .font(.system(size: 10, design: .monospaced))
                                                .foregroundStyle(p.textMuted)
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 7)
                                        .background(
                                            RoundedRectangle(cornerRadius: 7)
                                                .fill(selected ? p.accentSoftBg : Color.clear)
                                        )
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .id(idx)
                                }
                            }
                            .padding(6)
                        }
                        .frame(maxHeight: 340)
                        .onChange(of: safeIndex) { newIdx in
                            proxy.scrollTo(newIdx, anchor: .center)
                        }
                    }
                }
            }
            .frame(width: 540)
            .background(
                AccessibleMaterialSurface(
                    material: .popover,
                    tintColor: p.headerBg,
                    tintOpacity: state.theme.isDark ? 0.72 : 0.78
                )
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .shadow(color: Color.black.opacity(state.theme.isDark ? 0.48 : 0.20), radius: 26, y: 12)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(p.accent.opacity(0.45), lineWidth: 1.2)
            )
            .padding(.top, 76)
        }
        .onChange(of: model.query) { _ in
            model.selectedIndex = 0
        }
    }
}
