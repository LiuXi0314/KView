import AppKit
import SwiftUI
import WebKit

private final class CachedImageEntry {
    let image: NSImage
    let modDate: Date?
    let pixelSizeText: String
    let fileSizeText: String

    init(image: NSImage, modDate: Date?, pixelSizeText: String, fileSizeText: String) {
        self.image = image
        self.modDate = modDate
        self.pixelSizeText = pixelSizeText
        self.fileSizeText = fileSizeText
    }
}

private enum ImagePreviewCache {
    private static var cache: [URL: CachedImageEntry] = [:]

    static func entry(for url: URL) -> CachedImageEntry? {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let modDate = attrs?[.modificationDate] as? Date
        if let existing = cache[url], existing.modDate == modDate {
            return existing
        }
        guard let img = NSImage(contentsOf: url) else { return nil }
        let pixelText: String
        if let rep = img.representations.first, rep.pixelsWide > 0 && rep.pixelsHigh > 0 {
            pixelText = "\(rep.pixelsWide) × \(rep.pixelsHigh) px"
        } else {
            pixelText = "\(Int(img.size.width)) × \(Int(img.size.height)) pt"
        }
        let sizeText: String
        if let size = attrs?[.size] as? Int64 {
            sizeText = ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
        } else {
            sizeText = ""
        }
        let entry = CachedImageEntry(image: img, modDate: modDate, pixelSizeText: pixelText, fileSizeText: sizeText)
        if cache.count > 24 { cache.removeAll() }
        cache[url] = entry
        return entry
    }
}

struct ImagePreviewView: View {
    let url: URL
    @ObservedObject var state: AppState

    private var p: ThemePalette { state.theme.palette }

    private var isSVG: Bool {
        url.pathExtension.lowercased() == "svg"
    }

    private var cachedEntry: CachedImageEntry? {
        guard !isSVG else { return nil }
        return ImagePreviewCache.entry(for: url)
    }

    private var pixelSizeText: String {
        if isSVG { return "矢量 SVG" }
        return cachedEntry?.pixelSizeText ?? "未知尺寸"
    }

    private var fileSizeText: String {
        if let cached = cachedEntry?.fileSizeText { return cached }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? Int64 else {
            return ""
        }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(pixelSizeText)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(p.textSecondary)

                if !fileSizeText.isEmpty {
                    Text("· \(fileSizeText)")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(p.textMuted)
                }

                Spacer()

                Button {
                    state.imageFitToWindow = true
                    state.imageZoom = 1.0
                } label: {
                    Text("适应窗口")
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(state.imageFitToWindow ? p.accentSoftBg : p.surfaceHover)
                        )
                        .foregroundStyle(state.imageFitToWindow ? p.accent : p.textSecondary)
                }
                .buttonStyle(.plain)

                Button {
                    state.imageFitToWindow = false
                    state.imageZoom = 1.0
                } label: {
                    Text("100%")
                        .font(.system(size: 11, design: .monospaced))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(!state.imageFitToWindow && abs(state.imageZoom - 1.0) < 0.01 ? p.accentSoftBg : p.surfaceHover)
                        )
                        .foregroundStyle(p.textSecondary)
                }
                .buttonStyle(.plain)

                HStack(spacing: 6) {
                    Button {
                        state.imageFitToWindow = false
                        state.imageZoom = max(0.2, state.imageZoom - 0.2)
                    } label: {
                        Image(systemName: "minus.magnifyingglass")
                            .font(.system(size: 11.5))
                            .foregroundStyle(p.textSecondary)
                    }
                    .buttonStyle(.plain)

                    Slider(
                        value: Binding(
                            get: { state.imageZoom },
                            set: {
                                state.imageFitToWindow = false
                                state.imageZoom = $0
                            }
                        ),
                        in: 0.2...4.0
                    )
                    .frame(width: 96)
                    .tint(p.accent)

                    Button {
                        state.imageFitToWindow = false
                        state.imageZoom = min(4.0, state.imageZoom + 0.2)
                    } label: {
                        Image(systemName: "plus.magnifyingglass")
                            .font(.system(size: 11.5))
                            .foregroundStyle(p.textSecondary)
                    }
                    .buttonStyle(.plain)

                    Text("\(Int(state.imageZoom * 100))%")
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

            GeometryReader { geo in
                ZStack {
                    p.previewBg

                    if isSVG {
                        SVGImageWebView(url: url, zoom: state.imageFitToWindow ? 1.0 : state.imageZoom, isDark: state.theme.isDark, reloadVersion: state.activeTab.reloadVersion)
                    } else if let img = cachedEntry?.image {
                        if state.imageFitToWindow {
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
                                        width: img.size.width * state.imageZoom,
                                        height: img.size.height * state.imageZoom
                                    )
                                    .padding(32)
                                    .frame(
                                        minWidth: geo.size.width,
                                        minHeight: geo.size.height
                                    )
                            }
                        }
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
            }
        }
    }
}

private struct SVGImageWebView: NSViewRepresentable {
    let url: URL
    let zoom: Double
    let isDark: Bool
    let reloadVersion: Int

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> WKWebView {
        let webView = WKWebView(frame: .zero)
        webView.setValue(false, forKey: "drawsBackground")
        context.coordinator.loadIfNeeded(into: webView, url: url, zoom: zoom, isDark: isDark, reloadVersion: reloadVersion)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.loadIfNeeded(into: webView, url: url, zoom: zoom, isDark: isDark, reloadVersion: reloadVersion)
    }

    final class Coordinator {
        private var lastURL: URL?
        private var lastZoom: Double = -1
        private var lastIsDark: Bool?
        private var lastReloadVersion: Int = -1

        func loadIfNeeded(into webView: WKWebView, url: URL, zoom: Double, isDark: Bool, reloadVersion: Int) {
            let bg = isDark ? "#262A32" : "#FCFCFE"
            if lastURL != url || lastReloadVersion != reloadVersion {
                lastURL = url
                lastReloadVersion = reloadVersion
                lastZoom = zoom
                lastIsDark = isDark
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

            if lastIsDark != isDark {
                lastIsDark = isDark
                webView.evaluateJavaScript("document.documentElement.style.background='\(bg)';document.body.style.background='\(bg)';", completionHandler: nil)
            }
            if abs(lastZoom - zoom) > 0.005 {
                lastZoom = zoom
                webView.evaluateJavaScript("var w=document.querySelector('.wrap');if(w)w.style.transform='scale(\(zoom))';", completionHandler: nil)
            }
        }
    }
}
