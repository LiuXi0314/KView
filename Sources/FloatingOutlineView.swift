import AppKit
import SwiftUI

private final class FloatingOutlineHoverController: ObservableObject {
    @Published var isExpanded: Bool = false
    private var collapseWorkItem: DispatchWorkItem?

    func handleHover(_ hovering: Bool, isPinned: Bool) {
        collapseWorkItem?.cancel()
        collapseWorkItem = nil

        if hovering {
            if !isExpanded {
                if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                    isExpanded = true
                } else {
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.86)) {
                        isExpanded = true
                    }
                }
            }
        } else if !isPinned {
            let item = DispatchWorkItem { [weak self] in
                guard let self = self else { return }
                if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                    self.isExpanded = false
                } else {
                    withAnimation(.easeOut(duration: 0.16)) {
                        self.isExpanded = false
                    }
                }
            }
            collapseWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: item)
        }
    }

    func collapseNow() {
        collapseWorkItem?.cancel()
        collapseWorkItem = nil
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            isExpanded = false
        } else {
            withAnimation(.easeOut(duration: 0.16)) {
                isExpanded = false
            }
        }
    }
}

/// Gemini-style right-edge miniature outline bar that expands into a full TOC popover on hover or click.
struct FloatingOutlineView: View {
    @ObservedObject var state: AppState
    @StateObject private var hoverController = FloatingOutlineHoverController()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var p: ThemePalette { state.theme.palette }

    private var headings: [HeadingItem] { state.outlineHeadings }

    private var activeHeadingID: Int? {
        guard !headings.isEmpty else { return nil }
        if let explicit = state.activeOutlineHeadingID, headings.contains(where: { $0.id == explicit }) {
            return explicit
        }
        let totalLen = max(1, (state.text as NSString).length)
        let targetPos = Int(Double(totalLen) * min(max(state.scrollFraction, 0), 1))
        var current = headings.first?.id
        for h in headings {
            if h.range.location <= targetPos + 80 {
                current = h.id
            } else {
                break
            }
        }
        return current
    }

    private var showExpandedPanel: Bool {
        hoverController.isExpanded || state.isOutlinePinned
    }

    var body: some View {
        if state.currentFileKind.isMarkdown && !headings.isEmpty {
            ZStack(alignment: .trailing) {
                if showExpandedPanel {
                    expandedPanel
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96, anchor: .trailing)))
                } else {
                    miniatureRail
                        .transition(.opacity)
                }
            }
            .padding(.trailing, 10)
            .onHover { hovering in
                hoverController.handleHover(hovering, isPinned: state.isOutlinePinned)
            }
            .onChange(of: state.isOutlinePinned) { pinned in
                if !pinned {
                    hoverController.collapseNow()
                }
            }
        }
    }

    // MARK: - Miniature Tick Rail (Default Collapsed State)

    private var miniatureRail: some View {
        let displayHeadings = Array(headings.prefix(36))
        let currentID = activeHeadingID

        return Button {
            hoverController.handleHover(true, isPinned: state.isOutlinePinned)
        } label: {
            VStack(alignment: .trailing, spacing: 6) {
                ForEach(displayHeadings) { item in
                    let isActive = (item.id == currentID)
                    Capsule(style: .continuous)
                        .fill(isActive ? p.accent : tickColor(for: item.level))
                        .frame(width: tickWidth(for: item.level, active: isActive), height: item.level == 1 ? 2.5 : 2.0)
                }
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 7)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(reduceTransparency ? p.sidebarBg : (state.theme.isDark ? Color.black.opacity(0.22) : Color.white.opacity(0.72)))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(p.hairline, lineWidth: 0.75)
                    )
            )
            .contentShape(Rectangle().inset(by: -8))
        }
        .buttonStyle(.plain)
        .help("悬停或点击展开文档大纲 (⌥⌘O 固定/收起)")
        .accessibilityLabel(Text("展开文档大纲"))
    }

    private func tickWidth(for level: Int, active: Bool) -> CGFloat {
        let base: CGFloat
        switch level {
        case 1: base = 18
        case 2: base = 13
        case 3: base = 9
        default: base = 7
        }
        return active ? base + 3 : base
    }

    private func tickColor(for level: Int) -> Color {
        switch level {
        case 1: return p.textSecondary.opacity(0.82)
        case 2: return p.textMuted.opacity(0.68)
        default: return p.textMuted.opacity(0.45)
        }
    }

    // MARK: - Expanded Full Outline Popover Card

    private var expandedPanel: some View {
        let currentID = activeHeadingID

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "list.bullet.indent")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(p.accent)

                Text("大纲")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(p.textPrimary)

                Text("\(headings.count)")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(p.textMuted)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(p.surfaceHover))

                Spacer()

                Button {
                    if reduceMotion {
                        state.isOutlinePinned.toggle()
                    } else {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            state.isOutlinePinned.toggle()
                        }
                    }
                } label: {
                    Image(systemName: state.isOutlinePinned ? "pin.fill" : "pin")
                        .font(.system(size: 11.5))
                        .foregroundStyle(state.isOutlinePinned ? p.accent : p.textMuted)
                        .frame(width: 24, height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(state.isOutlinePinned ? p.accentSoftBg : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(state.isOutlinePinned ? "取消固定大纲 (⌥⌘O)" : "固定大纲面板 (⌥⌘O)")
                .accessibilityLabel(Text(state.isOutlinePinned ? "取消固定大纲" : "固定大纲面板"))
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 8)

            Rectangle()
                .fill(p.hairline)
                .frame(height: 1)

            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(headings) { item in
                        FloatingOutlineRow(
                            item: item,
                            isActive: item.id == currentID,
                            palette: p
                        ) {
                            state.jumpToHeading(item)
                        }
                    }
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 6)
            }
            .frame(maxHeight: min(440, CGFloat(headings.count) * 32 + 16))
        }
        .frame(width: 248)
        .background(
            AccessibleMaterialSurface(
                material: .popover,
                tintColor: p.sidebarBg,
                tintOpacity: state.theme.isDark ? 0.86 : 0.90
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(p.hairline.opacity(state.theme.isDark ? 1.4 : 1.1), lineWidth: 1)
        )
        .shadow(
            color: Color.black.opacity(state.theme.isDark ? 0.42 : 0.14),
            radius: 18,
            x: 0,
            y: 6
        )
    }
}

private struct FloatingOutlineRow: View {
    let item: HeadingItem
    let isActive: Bool
    let palette: ThemePalette
    let action: () -> Void

    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text("H\(item.level)")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(isActive ? palette.accent : (item.level <= 2 ? palette.accent.opacity(0.85) : palette.textMuted))
                    .frame(width: 19, alignment: .leading)

                Text(item.title)
                    .font(.system(size: item.level == 1 ? 12.5 : 12, weight: isActive ? .semibold : (item.level <= 2 ? .medium : .regular)))
                    .foregroundStyle(isActive ? palette.accent : (item.level <= 2 ? palette.textPrimary : palette.textSecondary))
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 0)
            }
            .padding(.leading, CGFloat(max(0, item.level - 1)) * 10 + 8)
            .padding(.trailing, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isActive ? palette.accentSoftBg : (hover.isHovered ? palette.surfaceHover : Color.clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.isHovered = $0 }
        .help(item.title)
    }
}
