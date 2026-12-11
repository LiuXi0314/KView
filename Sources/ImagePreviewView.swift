import AppKit
import SwiftUI
import WebKit

private struct LoadedImageAsset {
    let image: NSImage?
    let pixelSizeText: String
    let fileSizeText: String
    let isSVG: Bool
}

@MainActor
private final class ImagePreviewLoader: ObservableObject {
    @Published private(set) var asset: LoadedImageAsset?
    @Published private(set) var isLoading: Bool = false
    @Published var showCheckerboard: Bool = false
    @Published var isViewportHovered: Bool = false

    private var currentKey: String = ""
    private var loadTask: Task<Void, Never>?
    private var scrollMonitor: Any?
    var onZoomStep: ((Double) -> Void)?

    private static var memoryCache: [String: LoadedImageAsset] = [:]

    deinit {
        if let monitor = scrollMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    func startScrollMonitorIfNeeded() {
        guard scrollMonitor == nil else { return }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self = self,
                  self.isViewportHovered,
                  event.modifierFlags.contains(.command),
                  abs(event.scrollingDeltaY) > 0.1 else {
                return event
            }
            let step: Double = event.scrollingDeltaY > 0 ? 0.12 : -0.12
            self.onZoomStep?(step)
            return nil
        }
    }

    func stopScrollMonitor() {
        if let monitor = scrollMonitor {
            NSEvent.removeMonitor(monitor)
            scrollMonitor = nil
        }
    }

    func load(url: URL, reloadVersion: Int) {
        let key = "\(url.standardizedFileURL.path)#\(reloadVersion)"
        if key == currentKey && asset != nil {
            return
        }
        currentKey = key

        if let cached = Self.memoryCache[key] {
            self.asset = cached
            self.isLoading = false
            return
        }

        loadTask?.cancel()
        isLoading = true

        loadTask = Task { [weak self] in
            let loaded = await Task.detached(priority: .userInitiated) {
                Self.loadFromDisk(url: url)
            }.value
            guard !Task.isCancelled, let self = self, self.currentKey == key else { return }
            if Self.memoryCache.count > 24 {
                Self.memoryCache.removeAll()
            }
            Self.memoryCache[key] = loaded
            self.asset = loaded
            self.isLoading = false
        }
    }

    nonisolated private static func loadFromDisk(url: URL) -> LoadedImageAsset {
        let isSVG = url.pathExtension.lowercased() == "svg"
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let sizeText: String
        if let size = attrs?[.size] as? Int64 {
            sizeText = ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
        } else {
            sizeText = ""
        }

        if isSVG {
            return LoadedImageAsset(image: nil, pixelSizeText: "矢量 SVG", fileSizeText: sizeText, isSVG: true)
        }

        guard let img = NSImage(contentsOf: url) else {
            return LoadedImageAsset(image: nil, pixelSizeText: "未知尺寸", fileSizeText: sizeText, isSVG: false)
        }

        let pixelText: String
        if let rep = img.representations.first, rep.pixelsWide > 0 && rep.pixelsHigh > 0 {
            pixelText = "\(rep.pixelsWide) × \(rep.pixelsHigh) px"
        } else {
            pixelText = "\(Int(img.size.width)) × \(Int(img.size.height)) pt"
        }
        return LoadedImageAsset(image: img, pixelSizeText: pixelText, fileSizeText: sizeText, isSVG: false)
    }
}

private struct CheckerboardBackdrop: View {
    let isDark: Bool

    var body: some View {
        Canvas { ctx, size in
            let tile: CGFloat = 12
            let light = isDark ? Color.white.opacity(0.06) : Color.black.opacity(0.05)
            let dark = isDark ? Color.white.opacity(0.02) : Color.black.opacity(0.015)

            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(dark))

            var y: CGFloat = 0
            var row = 0
            while y < size.height {
                var x: CGFloat = (row % 2 == 0) ? 0 : tile
                while x < size.width {
                    ctx.fill(Path(CGRect(x: x, y: y, width: tile, height: tile)), with: .color(light))
                    x += tile * 2
                }
                y += tile
                row += 1
            }
        }
        .allowsHitTesting(false)
    }
}

private final class PinchZoomState: ObservableObject {
    var baseZoom: Double? = nil
}

struct ImagePreviewView: View {
    let url: URL
    @ObservedObject var state: AppState
    var slot: SplitPaneSlot = .primary
    var isPresentation: Bool = false
    @StateObject private var loader = ImagePreviewLoader()
    @StateObject private var pinchState = PinchZoomState()

    private var p: ThemePalette { state.theme.palette }

    private var pane: PaneDocument { state.pane(for: slot) }

    private var isSVG: Bool {
        url.pathExtension.lowercased() == "svg"
    }

    private var isOneHundredPercentActive: Bool {
        !pane.imageFitToWindow && abs(pane.imageZoom - 1.0) < 0.01
    }

    var body: some View {
        VStack(spacing: 0) {
            if !isPresentation {
                HStack(spacing: 10) {
                Text(loader.asset?.pixelSizeText ?? (isSVG ? "矢量 SVG" : "加载中…"))
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(p.textSecondary)

                if let sizeText = loader.asset?.fileSizeText, !sizeText.isEmpty {
                    Text("· \(sizeText)")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(p.textMuted)
                }

                Spacer()

                Button {
                    loader.showCheckerboard.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "checkerboard.rectangle")
                            .font(.system(size: 11))
                        Text("棋盘格")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(loader.showCheckerboard ? p.accentSoftBg : p.surfaceHover)
                    )
                    .foregroundStyle(loader.showCheckerboard ? p.accent : p.textSecondary)
                }
                .buttonStyle(.plain)
                .help("切换透明背景棋盘格底纹")

                Button {
                    state.focusSplitPane(slot)
                    state.updatePane(slot) { $0.imageFitToWindow = true; $0.imageZoom = 1.0 }
                } label: {
                    Text("适应窗口")
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(pane.imageFitToWindow ? p.accentSoftBg : p.surfaceHover)
                        )
                        .foregroundStyle(pane.imageFitToWindow ? p.accent : p.textSecondary)
                }
                .buttonStyle(.plain)

                Button {
                    state.focusSplitPane(slot)
                    state.updatePane(slot) { $0.imageFitToWindow = false; $0.imageZoom = 1.0 }
                } label: {
                    Text("100%")
                        .font(.system(size: 11, weight: isOneHundredPercentActive ? .medium : .regular, design: .monospaced))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isOneHundredPercentActive ? p.accentSoftBg : p.surfaceHover)
                        )
                        .foregroundStyle(isOneHundredPercentActive ? p.accent : p.textSecondary)
                }
                .buttonStyle(.plain)

                HStack(spacing: 6) {
                    Button {
                        state.focusSplitPane(slot)
                        state.updatePane(slot) {
                            $0.imageFitToWindow = false
                            $0.imageZoom = max(0.2, $0.imageZoom - 0.2)
                        }
                    } label: {
                        Image(systemName: "minus.magnifyingglass")
                            .font(.system(size: 11.5))
                            .foregroundStyle(p.textSecondary)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("缩小图片")
                    .accessibilityLabel(Text("缩小图片"))

                    Slider(
                        value: Binding(
                            get: { pane.imageZoom },
                            set: { newVal in
                                state.focusSplitPane(slot)
                                state.updatePane(slot) {
                                    $0.imageFitToWindow = false
                                    $0.imageZoom = newVal
                                }
                            }
                        ),
                        in: 0.2...4.0
                    )
                    .frame(width: 96)
                    .tint(p.accent)
                    .accessibilityLabel(Text("图片缩放滑块"))

                    Button {
                        state.focusSplitPane(slot)
                        state.updatePane(slot) {
                            $0.imageFitToWindow = false
                            $0.imageZoom = min(4.0, $0.imageZoom + 0.2)
                        }
                    } label: {
                        Image(systemName: "plus.magnifyingglass")
                            .font(.system(size: 11.5))
                            .foregroundStyle(p.textSecondary)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("放大图片")
                    .accessibilityLabel(Text("放大图片"))

                    Text("\(Int(round(pane.imageZoom * 100)))%")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(p.textMuted)
                        .frame(width: 38, alignment: .trailing)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(p.headerBg)

            Rectangle()
                .fill(p.hairline)
                .frame(height: 1)
            }

            GeometryReader { geo in
                ZStack {
                    p.previewBg

                    if loader.showCheckerboard {
                        CheckerboardBackdrop(isDark: state.theme.isDark)
                    }

                    if isSVG {
                        SVGImageWebView(
                            url: url,
                            zoom: pane.imageFitToWindow ? 1.0 : pane.imageZoom,
                            bgHex: p.svgPreviewBgHex,
                            showCheckerboard: loader.showCheckerboard,
                            reloadVersion: pane.reloadVersion,
                            onZoomStep: { delta in
                                state.focusSplitPane(slot)
                                state.stepPreviewZoom(by: delta)
                            }
                        )
                    } else if let img = loader.asset?.image {
                        if pane.imageFitToWindow {
                            Image(nsImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(maxWidth: max(geo.size.width - 48, 100), maxHeight: max(geo.size.height - 48, 100))
                                .shadow(color: Color.black.opacity(state.theme.isDark ? 0.35 : 0.12), radius: 14, y: 6)
                        } else {
                            ScrollView([.horizontal, .vertical]) {
                                Image(nsImage: img)
                                    .resizable()
                                    .frame(
                                        width: img.size.width * pane.imageZoom,
                                        height: img.size.height * pane.imageZoom
                                    )
                                    .padding(32)
                                    .frame(
                                        minWidth: geo.size.width,
                                        minHeight: geo.size.height
                                    )
                            }
                        }
                    } else if loader.isLoading {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        VStack(spacing: 10) {
                            Image(systemName: "photo.badge.exclamationmark")
                                .font(.system(size: 32, weight: .light))
                                .foregroundStyle(p.textMuted)
                            Text("无法加载图片：\(url.lastPathComponent)")
                                .font(.system(size: 13))
                                .foregroundStyle(p.textSecondary)
                        }
                    }
                }
                .contentShape(Rectangle())
                .simultaneousGesture(TapGesture().onEnded {
                    state.focusSplitPane(slot)
                })
                .onHover { hovering in
                    loader.isViewportHovered = hovering
                }
                .gesture(
                    MagnificationGesture()
                        .onChanged { value in
                            state.focusSplitPane(slot)
                            if pinchState.baseZoom == nil {
                                pinchState.baseZoom = pane.imageZoom
                            }
                            let base = pinchState.baseZoom ?? 1.0
                            state.updatePane(slot) {
                                $0.imageFitToWindow = false
                                $0.imageZoom = min(max(base * Double(value), 0.2), 4.0)
                            }
                        }
                        .onEnded { _ in
                            pinchState.baseZoom = nil
                        }
                )
            }
        }
        .onAppear {
            loader.onZoomStep = { delta in
                state.focusSplitPane(slot)
                state.stepPreviewZoom(by: delta)
            }
            loader.startScrollMonitorIfNeeded()
            loader.load(url: url, reloadVersion: pane.reloadVersion)
        }
        .onDisappear {
            loader.stopScrollMonitor()
        }
        .onChange(of: url) { newURL in
            loader.load(url: newURL, reloadVersion: pane.reloadVersion)
        }
        .onChange(of: pane.reloadVersion) { newVersion in
            loader.load(url: url, reloadVersion: newVersion)
        }
    }
}

private final class ZoomableSVGWebView: WKWebView {
    var onZoomStep: ((Double) -> Void)?

    override func scrollWheel(with event: NSEvent) {
        if event.modifierFlags.contains(.command) && abs(event.scrollingDeltaY) > 0.1 {
            let step: Double = event.scrollingDeltaY > 0 ? 0.12 : -0.12
            onZoomStep?(step)
            return
        }
        super.scrollWheel(with: event)
    }

    override func magnify(with event: NSEvent) {
        if abs(event.magnification) > 0.002 {
            onZoomStep?(Double(event.magnification))
            return
        }
        super.magnify(with: event)
    }
}

private struct SVGImageWebView: NSViewRepresentable {
    let url: URL
    let zoom: Double
    let bgHex: String
    let showCheckerboard: Bool
    let reloadVersion: Int
    var onZoomStep: ((Double) -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> WKWebView {
        let webView = ZoomableSVGWebView(frame: .zero)
        webView.onZoomStep = onZoomStep
        webView.setValue(false, forKey: "drawsBackground")
        context.coordinator.loadIfNeeded(into: webView, url: url, zoom: zoom, bgHex: bgHex, showCheckerboard: showCheckerboard, reloadVersion: reloadVersion)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        if let zoomable = webView as? ZoomableSVGWebView {
            zoomable.onZoomStep = onZoomStep
        }
        context.coordinator.loadIfNeeded(into: webView, url: url, zoom: zoom, bgHex: bgHex, showCheckerboard: showCheckerboard, reloadVersion: reloadVersion)
    }

    final class Coordinator {
        private var lastURL: URL?
        private var lastZoom: Double = -1
        private var lastBgHex: String?
        private var lastCheckerboard: Bool?
        private var lastReloadVersion: Int = -1

        func loadIfNeeded(into webView: WKWebView, url: URL, zoom: Double, bgHex: String, showCheckerboard: Bool, reloadVersion: Int) {
            let bg = showCheckerboard ? "transparent" : bgHex
            if lastURL != url || lastReloadVersion != reloadVersion {
                lastURL = url
                lastReloadVersion = reloadVersion
                lastZoom = zoom
                lastBgHex = bgHex
                lastCheckerboard = showCheckerboard
                let svgContent = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
                let html = """
                <!DOCTYPE html>
                <html>
                <head><meta charset="UTF-8"><style>
                  html, body {
                    margin: 0; padding: 24px; min-height: 100vh;
                    display: flex; align-items: center; justify-content: center;
                    background: \(bg); box-sizing: border-box;
                  }
                  .wrap { transform: scale(\(zoom)); transform-origin: center center; transition: transform 0.08s ease-out; }
                  svg { max-width: 90vw; max-height: 85vh; height: auto; }
                </style></head>
                <body><div class="wrap">\(svgContent)</div></body>
                </html>
                """
                webView.loadHTMLString(html, baseURL: url.deletingLastPathComponent())
                return
            }

            if lastBgHex != bgHex || lastCheckerboard != showCheckerboard {
                lastBgHex = bgHex
                lastCheckerboard = showCheckerboard
                webView.evaluateJavaScript("document.documentElement.style.background='\(bg)';document.body.style.background='\(bg)';", completionHandler: nil)
            }
            if abs(lastZoom - zoom) > 0.005 {
                lastZoom = zoom
                webView.evaluateJavaScript("var w=document.querySelector('.wrap');if(w)w.style.transform='scale(\(zoom))';", completionHandler: nil)
            }
        }
    }
}
