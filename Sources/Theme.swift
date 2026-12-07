import AppKit
import SwiftUI

enum AppTheme: String, CaseIterable {
    case dark
    case light

    var isDark: Bool { self == .dark }

    var label: String {
        isDark ? "深色" : "浅色"
    }

    var toggleIcon: String {
        isDark ? "sun.max" : "moon.stars"
    }

    var toggleHelp: String {
        isDark ? "切换到浅色模式 (⇧⌘L)" : "切换到深色模式 (⇧⌘L)"
    }

    var colorScheme: ColorScheme {
        isDark ? .dark : .light
    }

    var nsAppearance: NSAppearance? {
        NSAppearance(named: isDark ? .darkAqua : .aqua)
    }

    var palette: ThemePalette {
        isDark ? .dark : .light
    }
}

/// Native macOS NSVisualEffectView wrapper for functional chrome layers (Sidebar, floating Quick Open / Find bars)
struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    var blendingMode: NSVisualEffectView.BlendingMode = .withinWindow
    var state: NSVisualEffectView.State = .followsWindowActiveState

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = state
    }
}

/// Lightweight ObservableObject for hover states (avoids SwiftUIMacros @State dependency in CommandLineTools)
final class HoverState: ObservableObject {
    @Published var isHovered: Bool = false
}

/// macOS HIG-compliant toolbar icon button (28x28 pt hit target, pointer hover pill, VoiceOver label)
struct ToolbarIconButton: View {
    let systemName: String
    let helpText: String
    var isActive: Bool = false
    var tint: Color? = nil
    let palette: ThemePalette
    let action: () -> Void

    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(isActive ? palette.accent : (tint ?? (hover.isHovered ? palette.textPrimary : palette.textSecondary)))
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isActive ? palette.accentSoftBg : (hover.isHovered ? palette.surfaceHover : Color.clear))
                )
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                hover.isHovered = hovering
            }
        }
        .help(helpText)
        .accessibilityLabel(Text(helpText))
    }
}

struct ThemePalette {
    // SwiftUI Colors
    let headerBg: Color
    let sidebarBg: Color
    let editorBg: Color
    let previewBg: Color
    let statusBarBg: Color
    let surfaceHover: Color
    let activeTabBg: Color
    let hairline: Color
    let textPrimary: Color
    let textSecondary: Color
    let textMuted: Color
    let accent: Color
    let accentSoftBg: Color
    let codeIconTint: Color
    let imageIconTint: Color

    // AppKit NSColors
    let nsWindowBg: NSColor
    let nsEditorBg: NSColor
    let nsEditorText: NSColor
    let nsEditorSelection: NSColor
    let nsEditorCursor: NSColor

    // Syntax NSColors
    let synKw: NSColor
    let synStr: NSColor
    let synCom: NSColor
    let synNum: NSColor
    let synType: NSColor
    let synFn: NSColor
    let synProp: NSColor
    let synTag: NSColor

    /// Refined Zed One Dark / macOS Dark slate palette (WCAG AA >= 4.5:1 text contrast)
    static let dark = ThemePalette(
        headerBg: Color(red: 0.133, green: 0.149, blue: 0.173),      // #22262C
        sidebarBg: Color(red: 0.145, green: 0.161, blue: 0.188),     // #252930
        editorBg: Color(red: 0.157, green: 0.173, blue: 0.204),      // #282C34
        previewBg: Color(red: 0.149, green: 0.165, blue: 0.196),     // #262A32
        statusBarBg: Color(red: 0.129, green: 0.145, blue: 0.169),   // #21252B
        surfaceHover: Color.white.opacity(0.075),
        activeTabBg: Color(red: 0.196, green: 0.216, blue: 0.255),   // #323741
        hairline: Color.white.opacity(0.095),
        textPrimary: Color(red: 0.878, green: 0.898, blue: 0.941),   // #E0E5F0 (~12.4:1)
        textSecondary: Color(red: 0.690, green: 0.725, blue: 0.792), // #B0B9CA (~7.6:1)
        textMuted: Color(red: 0.569, green: 0.608, blue: 0.682),     // #919BAE (~5.1:1 on #252930)
        accent: Color(red: 0.435, green: 0.651, blue: 1.000),        // #6FA6FF
        accentSoftBg: Color(red: 0.435, green: 0.651, blue: 1.000).opacity(0.20),
        codeIconTint: Color(red: 0.898, green: 0.753, blue: 0.482),
        imageIconTint: Color(red: 0.596, green: 0.765, blue: 0.475),

        nsWindowBg: NSColor(red: 0.133, green: 0.149, blue: 0.173, alpha: 1.0),
        nsEditorBg: NSColor(red: 0.157, green: 0.173, blue: 0.204, alpha: 1.0),
        nsEditorText: NSColor(red: 0.867, green: 0.886, blue: 0.929, alpha: 1.0),
        nsEditorSelection: NSColor(red: 0.239, green: 0.298, blue: 0.408, alpha: 1.0),
        nsEditorCursor: NSColor(red: 0.435, green: 0.651, blue: 1.000, alpha: 1.0),

        synKw: NSColor(red: 0.776, green: 0.471, blue: 0.867, alpha: 1.0),   // #C678DD
        synStr: NSColor(red: 0.596, green: 0.765, blue: 0.475, alpha: 1.0),  // #98C379
        synCom: NSColor(red: 0.518, green: 0.557, blue: 0.631, alpha: 1.0),  // #848EA1
        synNum: NSColor(red: 0.820, green: 0.604, blue: 0.400, alpha: 1.0),  // #D19A66
        synType: NSColor(red: 0.898, green: 0.753, blue: 0.482, alpha: 1.0), // #E5C07B
        synFn: NSColor(red: 0.380, green: 0.686, blue: 0.937, alpha: 1.0),   // #61AFEF
        synProp: NSColor(red: 0.337, green: 0.714, blue: 0.761, alpha: 1.0), // #56B6C2
        synTag: NSColor(red: 0.878, green: 0.424, blue: 0.459, alpha: 1.0)   // #E06C75
    )

    /// Refined Apple macOS Light paper palette (WCAG AA >= 4.5:1 text contrast)
    static let light = ThemePalette(
        headerBg: Color(red: 0.945, green: 0.953, blue: 0.965),      // #F1F3F6
        sidebarBg: Color(red: 0.957, green: 0.961, blue: 0.973),     // #F4F5F8
        editorBg: Color(red: 1.000, green: 1.000, blue: 1.000),      // #FFFFFF
        previewBg: Color(red: 0.988, green: 0.990, blue: 0.996),     // #FCFCFE
        statusBarBg: Color(red: 0.949, green: 0.957, blue: 0.969),   // #F2F4F7
        surfaceHover: Color.black.opacity(0.060),
        activeTabBg: Color(red: 1.000, green: 1.000, blue: 1.000),   // #FFFFFF
        hairline: Color.black.opacity(0.095),
        textPrimary: Color(red: 0.114, green: 0.133, blue: 0.176),   // #1D222D (~14.8:1)
        textSecondary: Color(red: 0.275, green: 0.314, blue: 0.384), // #465062 (~7.4:1)
        textMuted: Color(red: 0.357, green: 0.392, blue: 0.459),     // #5B6475 (~5.4:1 on #F1F3F6)
        accent: Color(red: 0.098, green: 0.369, blue: 0.894),        // #195EE4 (~5.3:1 on white)
        accentSoftBg: Color(red: 0.098, green: 0.369, blue: 0.894).opacity(0.13),
        codeIconTint: Color(red: 0.678, green: 0.412, blue: 0.055),
        imageIconTint: Color(red: 0.125, green: 0.502, blue: 0.255),

        nsWindowBg: NSColor(red: 0.945, green: 0.953, blue: 0.965, alpha: 1.0),
        nsEditorBg: NSColor(red: 1.000, green: 1.000, blue: 1.000, alpha: 1.0),
        nsEditorText: NSColor(red: 0.114, green: 0.133, blue: 0.176, alpha: 1.0),
        nsEditorSelection: NSColor(red: 0.788, green: 0.871, blue: 0.996, alpha: 1.0),
        nsEditorCursor: NSColor(red: 0.098, green: 0.369, blue: 0.894, alpha: 1.0),

        synKw: NSColor(red: 0.604, green: 0.204, blue: 0.659, alpha: 1.0),   // #9A34A8
        synStr: NSColor(red: 0.106, green: 0.498, blue: 0.216, alpha: 1.0),  // #1B7F37
        synCom: NSColor(red: 0.443, green: 0.482, blue: 0.553, alpha: 1.0),  // #717B8D
        synNum: NSColor(red: 0.706, green: 0.325, blue: 0.035, alpha: 1.0),  // #B45309
        synType: NSColor(red: 0.604, green: 0.404, blue: 0.000, alpha: 1.0), // #9A6700
        synFn: NSColor(red: 0.114, green: 0.388, blue: 0.824, alpha: 1.0),   // #1D63D2
        synProp: NSColor(red: 0.055, green: 0.455, blue: 0.565, alpha: 1.0), // #0E7490
        synTag: NSColor(red: 0.812, green: 0.133, blue: 0.180, alpha: 1.0)   // #CF222E
    )
}
