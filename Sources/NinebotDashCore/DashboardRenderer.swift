// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import CoreGraphics
import CoreText
import CoreVideo
import Foundation
import ImageIO
import UniformTypeIdentifiers
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Optional per-renderer Nitro effect override (defaults to `nil`, which dispatches each theme's
/// declared `// nitroEntry:` or falls back to the built-in default Nitro effect).
public struct NitroEffectOverride {
    public let opaqueTakeover: Bool
    public let draw: (DashCanvas, NitroEffectContext) -> Void

    public init(
        opaqueTakeover: Bool = false,
        draw: @escaping (DashCanvas, NitroEffectContext) -> Void
    ) {
        self.opaqueTakeover = opaqueTakeover
        self.draw = draw
    }
}

/// Pure offscreen CoreGraphics + CoreText renderer targeting 848x480 BGRA CVPixelBuffer.
/// All 5 themes live in `Sources/NinebotDashCore/Themes/*.swift` (single source of truth
/// shared with Android via `Tools/sync_themes.py`) and draw strictly through `DashCanvas`.
public final class DashboardRenderer {
    public static let width = 848
    public static let height = 480
    /// Default decoded sprite LRU cache budget per renderer (28 MiB fits all 3 tiers + blink states
    /// of the heaviest Live2D theme without thrashing, while evicting older themes on switch).
    public static let defaultSpriteCacheByteLimit = 28 * 1024 * 1024

    /// Known Ninebot 5-inch native overlay regions measured on real hardware (848x480 video centered in 854x480 panel).
    public static let ninebotTopStatusBarZone = CGRect(x: 0, y: 0, width: 848, height: 44)
    public static let ninebotTopLeftZone = CGRect(x: 0, y: 0, width: 244, height: 44)
    public static let ninebotTopRightBarZone = CGRect(x: 590, y: 0, width: 258, height: 44)
    public static let ninebotRightFloatingBox = CGRect(x: 642, y: 44, width: 202, height: 216)

    private struct PoolSizeKey: Hashable {
        let width: Int
        let height: Int
    }

    private struct CachedSprite {
        let image: CGImage
        let bytes: Int
        var lastTick: UInt64
    }

    let colorSpace = CGColorSpaceCreateDeviceRGB()
    private let spriteCacheByteLimit: Int
    private let poolLock = NSLock()
    private var pixelBufferPools: [PoolSizeKey: CVPixelBufferPool] = [:]
    private let fontCacheLock = NSLock()
    private var fontCache: [FontCacheKey: CTFont] = [:]
    private var mechaCGFontLoaded: Bool = false
    private var mechaCGFont: CGFont? = nil
    private var lyricKaiCGFontLoaded: Bool = false
    private var lyricKaiCGFont: CGFont? = nil
    private var speedCondensedCGFontLoaded: Bool = false
    private var speedCondensedCGFont: CGFont? = nil
    private let imageCacheLock = NSLock()
    private var imageCache: [String: CachedSprite] = [:]
    private var imageCacheBytes: Int = 0
    private var imageAccessTick: UInt64 = 0
    private var spriteURLIndex: [String: URL]?
    private var missingImages: Set<String> = []
    private var dynamicMapBackdrop: CGImage?
    /// 歌词仪表中按“尺寸 + 封面/唱臂样式”缓存的静态位图，避免每帧重绘上百条沟槽、斑块和阴影。
    private let lyricGeneratedLayers: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.countLimit = 12
        cache.totalCostLimit = 48 * 1024 * 1024
        return cache
    }()
    /// 歌词背景中的极光/星点属于慢速动画，用独立的小容量低分辨率帧缓存，避免淘汰唱臂、唱片等静态层。
    private let lyricAmbientLayers: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.countLimit = 4
        cache.totalCostLimit = 16 * 1024 * 1024
        return cache
    }()
    private let lyricArtworkCache: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.countLimit = 64
        cache.totalCostLimit = 32 * 1024 * 1024
        return cache
    }()
    private let lyricArtworkLock = NSLock()
    private var lyricArtworkTasks: [String: URLSessionDataTask] = [:]
    private var customWallpaperThemeId: String?
    private var customWallpaperImage: CGImage?
    private var customWallpaperConfig: CustomWallpaperConfig = CustomWallpaperConfig()
    private var customWallpaperGeneration: UInt64 = 0
    private let powerFX = PowerFXState()
    private let reactiveFX = ReactiveThemeState()
    private let nitroFX = NitroOverlayFXState()
    public var nitroEffectOverride: NitroEffectOverride? = nil
    public var hotThemeStore: HotThemeStore? = nil

    private let lyricStateLock = NSLock()
    private var _lyricDashboardState: LyricDashboardState?
    /// 由 App 层每帧写入；enabled 为 true 时整屏切换为歌词仪表。
    public var lyricDashboardState: LyricDashboardState? {
        get { lyricStateLock.withLock { _lyricDashboardState } }
        set { lyricStateLock.withLock { _lyricDashboardState = newValue } }
    }

    // MARK: - P0 frame-path caches (remove per-frame allocations & resampling)

    private struct GradientKey: Hashable {
        let colors: [UInt32]
        let hasLocations: Bool
        let locations: [Int32]
    }

    private struct ScaledImageKey: Hashable {
        let name: String
        let width: Int
        let height: Int
    }

    private static let cgColorCacheLimit = 1024
    private static let cgGradientCacheLimit = 256
    private static let scaledImageCacheByteLimit = 24 * 1024 * 1024

    private let renderCacheLock = NSLock()
    /// `CGColor` objects are re-created on every draw call in the un-cached path (hundreds of
    /// allocations per frame across 19 radial glows / gradient stops). Keyed by packed 8-bit RGBA.
    private var cgColorCache: [UInt32: CGColor] = [:]
    /// Gradients are immutable and fully described by (stops, locations); safe to reuse across frames.
    private var cgGradientCache: [GradientKey: CGGradient] = [:]
    /// Bitmaps scaled once to their real device-pixel size (guarded by `imageCacheLock`),
    /// excluding dynamic `__nav_map_backdrop` tiles and continuously scaled animations.
    private var scaledImageCache: [ScaledImageKey: (image: CGImage, bytes: Int)] = [:]
    private var scaledImageCacheBytes = 0

    // MARK: - Render timing instrumentation

    private let renderTimingLock = NSLock()
    private static let renderMsRingSize = 240
    private var renderMsRing: [Double] = Array(repeating: 0.0, count: renderMsRingSize)
    private var renderMsCount = 0
    private var renderMsWriteIndex = 0
    private var _lastRenderMs: Double = 0.0
    /// CPU time of the most recent frame (milliseconds), measured monotonically around the theme draw.
    public var lastRenderMs: Double {
        renderTimingLock.withLock { _lastRenderMs }
    }

    public init(
        spriteCacheByteLimit: Int = DashboardRenderer.defaultSpriteCacheByteLimit,
        hotThemeStore: HotThemeStore? = nil
    ) {
        self.spriteCacheByteLimit = max(1, spriteCacheByteLimit)
        self.hotThemeStore = hotThemeStore
        let defaultKey = PoolSizeKey(width: Self.width, height: Self.height)
        if let pool = Self.createPool(width: Self.width, height: Self.height) {
            pixelBufferPools[defaultKey] = pool
        }
    }

    // MARK: - P0 cache accessors (shared across the per-frame `CoreGraphicsDashCanvas`)

    @inline(__always)
    private static func clampedByte(_ v: Double) -> UInt32 {
        guard v.isFinite else { return 0 }
        return UInt32(max(0.0, min(255.0, v.rounded())))
    }

    @inline(__always)
    private static func safeClamped(_ v: Double, lo: Double, hi: Double) -> Double {
        guard v.isFinite else { return lo }
        return max(lo, min(hi, v))
    }

    /// Packs a theme color into a stable 8-bit RGBA key so identical colors reuse one `CGColor`.
    @inline(__always)
    private static func packedColorKey(_ c: DashColor) -> UInt32 {
        let r = clampedByte(c.r)
        let g = clampedByte(c.g)
        let b = clampedByte(c.b)
        let a = clampedByte(c.a * 255.0)
        return (r << 24) | (g << 16) | (b << 8) | a
    }

    private func cachedCGColorLocked(_ c: DashColor, colorSpace: CGColorSpace) -> CGColor {
        let key = Self.packedColorKey(c)
        if let hit = cgColorCache[key] { return hit }
        let made = CGColor(colorSpace: colorSpace, components: [
            CGFloat(Self.safeClamped(c.r, lo: 0.0, hi: 255.0) / 255.0),
            CGFloat(Self.safeClamped(c.g, lo: 0.0, hi: 255.0) / 255.0),
            CGFloat(Self.safeClamped(c.b, lo: 0.0, hi: 255.0) / 255.0),
            CGFloat(Self.safeClamped(c.a, lo: 0.0, hi: 1.0))
        ]) ?? CGColor(gray: 0.0, alpha: 1.0)
        if cgColorCache.count >= Self.cgColorCacheLimit {
            cgColorCache.removeAll(keepingCapacity: true)
        }
        cgColorCache[key] = made
        return made
    }

    func cachedCGColor(_ c: DashColor, colorSpace: CGColorSpace) -> CGColor {
        renderCacheLock.withLock {
            cachedCGColorLocked(c, colorSpace: colorSpace)
        }
    }

    func cachedGradient(colors: [DashColor], locations: [Double]?, colorSpace: CGColorSpace) -> CGGradient? {
        var colorKeys: [UInt32] = []
        colorKeys.reserveCapacity(colors.count)
        for c in colors { colorKeys.append(Self.packedColorKey(c)) }
        var locationKeys: [Int32] = []
        var safeLocations: [CGFloat]?
        if let locations {
            locationKeys.reserveCapacity(locations.count)
            var locs: [CGFloat] = []
            locs.reserveCapacity(locations.count)
            for l in locations {
                let clamped = Self.safeClamped(l, lo: 0.0, hi: 1.0)
                locationKeys.append(Int32((clamped * 1000.0).rounded()))
                locs.append(CGFloat(clamped))
            }
            safeLocations = locs
        }
        let key = GradientKey(colors: colorKeys, hasLocations: locations != nil, locations: locationKeys)
        return renderCacheLock.withLock {
            if let hit = cgGradientCache[key] { return hit }
            let cgColors = colors.map { cachedCGColorLocked($0, colorSpace: colorSpace) } as CFArray
            let grad: CGGradient?
            if let safeLocations {
                grad = CGGradient(colorsSpace: colorSpace, colors: cgColors, locations: safeLocations)
            } else {
                grad = CGGradient(colorsSpace: colorSpace, colors: cgColors, locations: nil)
            }
            guard let grad else { return nil }
            if cgGradientCache.count >= Self.cgGradientCacheLimit {
                cgGradientCache.removeAll(keepingCapacity: true)
            }
            cgGradientCache[key] = grad
            return grad
        }
    }

    /// Returns `image` scaled once to its true device-pixel footprint; identity when already 1:1.
    /// Never caches dynamic `__nav_map_backdrop` tiles (which change contents while keeping the same name).
    func cachedScaledImage(
        name: String,
        image: CGImage,
        targetWidthPx: Int,
        targetHeightPx: Int,
        expectedWallpaperGeneration: UInt64? = nil
    ) -> (image: CGImage, scaled: Bool) {
        guard name != "__nav_map_backdrop",
              targetWidthPx > 0, targetHeightPx > 0 else {
            return (image, false)
        }
        if abs(image.width - targetWidthPx) <= 1, abs(image.height - targetHeightPx) <= 1 {
            return (image, false)
        }
        let bytes64 = Int64(targetWidthPx) * Int64(targetHeightPx) * 4
        guard bytes64 > 0, bytes64 < Int64(Self.scaledImageCacheByteLimit) else {
            return (image, false)
        }
        let bytes = Int(bytes64)
        let key = ScaledImageKey(name: name, width: targetWidthPx, height: targetHeightPx)
        if let hit = imageCacheLock.withLock({ scaledImageCache[key]?.image }) {
            return (hit, true)
        }
        guard let scaledCtx = CGContext(
            data: nil,
            width: targetWidthPx,
            height: targetHeightPx,
            bitsPerComponent: 8,
            bytesPerRow: targetWidthPx * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return (image, false) }
        scaledCtx.interpolationQuality = .high
        scaledCtx.draw(image, in: CGRect(x: 0, y: 0, width: targetWidthPx, height: targetHeightPx))
        guard let scaled = scaledCtx.makeImage() else { return (image, false) }
        imageCacheLock.withLock {
            if let expectedGen = expectedWallpaperGeneration, customWallpaperGeneration != expectedGen {
                return
            }
            if let prev = scaledImageCache[key] {
                scaledImageCacheBytes = max(0, scaledImageCacheBytes - prev.bytes)
            }
            if scaledImageCacheBytes + bytes > Self.scaledImageCacheByteLimit {
                scaledImageCache.removeAll(keepingCapacity: true)
                scaledImageCacheBytes = 0
            }
            scaledImageCache[key] = (image: scaled, bytes: bytes)
            scaledImageCacheBytes += bytes
        }
        return (scaled, true)
    }

    /// 生成并缓存歌词仪表的局部静态图层。调用方使用逻辑坐标绘制，缓存位图按当前车机/手机像素倍率栅格化。
    func renderLyricGeneratedLayer(
        named name: String,
        screen: DashScreenProfile,
        pixelWidth: Int,
        pixelHeight: Int,
        scaleX: Double,
        scaleY: Double,
        cache: NSCache<NSString, CGImage>? = nil,
        draw: (DashCanvas) -> Void
    ) -> CGImage? {
        let targetCache = cache ?? lyricGeneratedLayers
        if let cached = targetCache.object(forKey: name as NSString) {
            return cached
        }
        guard pixelWidth > 0, pixelHeight > 0, scaleX > 0, scaleY > 0 else { return nil }
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: pixelWidth * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return nil }

        // 与主渲染缓冲一致：DashCanvas 使用左上原点的逻辑坐标，CGContext 内部翻转 Y。
        ctx.translateBy(x: 0, y: CGFloat(pixelHeight))
        ctx.scaleBy(x: CGFloat(scaleX), y: -CGFloat(scaleY))
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.setAllowsFontSmoothing(true)
        ctx.setShouldSmoothFonts(true)

        let canvas = CoreGraphicsDashCanvas(
            ctx: ctx,
            screen: screen,
            colorSpace: colorSpace,
            fontProvider: self,
            shadowScale: CGFloat(min(scaleX, scaleY)),
            deviceScaleX: scaleX,
            deviceScaleY: scaleY,
            customWallpaperImage: nil,
            customWallpaperConfig: CustomWallpaperConfig(isEnabled: false),
            customWallpaperGeneration: 0
        )
        draw(canvas)
        guard let image = ctx.makeImage() else { return nil }
        let cost = max(1, image.bytesPerRow * image.height)
        targetCache.setObject(image, forKey: name as NSString, cost: cost)
        return image
    }

    /// 歌词慢速环境动画层使用独立缓存；调用方仍传入逻辑坐标，栅格分辨率可低于主缓冲。
    func renderLyricAmbientLayer(
        named name: String,
        screen: DashScreenProfile,
        pixelWidth: Int,
        pixelHeight: Int,
        scaleX: Double,
        scaleY: Double,
        draw: (DashCanvas) -> Void
    ) -> CGImage? {
        renderLyricGeneratedLayer(
            named: name,
            screen: screen,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            scaleX: scaleX,
            scaleY: scaleY,
            cache: lyricAmbientLayers,
            draw: draw
        )
    }

    static let lyricArtworkDrawPrefix = "__lyric_album__/"

    /// 歌词黑胶中心封面：同步返回已解码缓存；未命中时后台下载，后续渲染帧自动替换内置星球。
    func lyricArtworkImage(for urlString: String?) -> CGImage? {
        guard let url = normalizedLyricArtworkURL(urlString) else { return nil }
        let key = url.absoluteString as NSString
        if let cached = lyricArtworkCache.object(forKey: key) { return cached }

        let task = lyricArtworkLock.withLock { () -> URLSessionDataTask? in
            guard lyricArtworkTasks[url.absoluteString] == nil else { return nil }
            let task = URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
                guard let self else { return }
                self.lyricArtworkLock.withLock {
                    _ = self.lyricArtworkTasks.removeValue(forKey: url.absoluteString)
                }
                guard let data,
                      let source = CGImageSourceCreateWithData(data as CFData, nil),
                      let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return }
                let cost = max(1, image.bytesPerRow * image.height)
                self.lyricArtworkCache.setObject(image, forKey: key, cost: cost)
            }
            lyricArtworkTasks[url.absoluteString] = task
            return task
        }
        task?.resume()
        return nil
    }

    private func normalizedLyricArtworkURL(_ urlString: String?) -> URL? {
        guard var value = urlString?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty,
              let url = URL(string: value),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return nil }
        if value.contains("y.gtimg.cn"),
           let range = value.range(of: #"T002R\d+x\d+M000"#, options: .regularExpression) {
            value.replaceSubrange(range, with: "T002R800x800M000")
        }
        return URL(string: value) ?? url
    }

    // MARK: - Render timing

    public func recordRenderMs(_ ms: Double) {
        guard ms.isFinite, ms >= 0.0 else { return }
        renderTimingLock.withLock {
            _lastRenderMs = ms
            renderMsRing[renderMsWriteIndex] = ms
            renderMsWriteIndex = (renderMsWriteIndex + 1) % Self.renderMsRingSize
            if renderMsCount < Self.renderMsRingSize { renderMsCount += 1 }
        }
    }

    /// Rolling p50 / p95 / max of per-frame CPU render time (milliseconds).
    public func renderTimingStats() -> (p50: Double, p95: Double, maxMs: Double, samples: Int) {
        var values: [Double] = renderTimingLock.withLock {
            guard renderMsCount > 0 else { return [] }
            return Array(renderMsRing.prefix(renderMsCount))
        }
        guard !values.isEmpty else { return (0.0, 0.0, 0.0, 0) }
        values.sort()
        let p95Index = min(values.count - 1, Int(Double(values.count - 1) * 0.95))
        return (values[values.count / 2], values[p95Index], values[values.count - 1], values.count)
    }

    /// Current estimated byte size of pre-scaled sprites/wallpapers held in this renderer's cache.
    public var scaledImageCacheByteCount: Int {
        imageCacheLock.withLock { scaledImageCacheBytes }
    }

    /// Current estimated byte size of decoded theme sprites held in this renderer's LRU cache.
    public var spriteCacheByteCount: Int {
        imageCacheLock.withLock { imageCacheBytes }
    }

    /// Number of decoded theme sprites currently held in this renderer's LRU cache.
    public var spriteCacheEntryCount: Int {
        imageCacheLock.withLock { imageCache.count }
    }

    /// Evicts all cached theme sprites from memory (safe to call on memory pressure or view dismiss).
    public func clearSpriteCache() {
        imageCacheLock.withLock {
            imageCache.removeAll(keepingCapacity: false)
            imageCacheBytes = 0
            missingImages.removeAll(keepingCapacity: false)
            scaledImageCache.removeAll(keepingCapacity: false)
            scaledImageCacheBytes = 0
        }
        lyricGeneratedLayers.removeAllObjects()
        lyricAmbientLayers.removeAllObjects()
        lyricArtworkCache.removeAllObjects()
        lyricArtworkLock.withLock {
            lyricArtworkTasks.values.forEach { $0.cancel() }
            lyricArtworkTasks.removeAll()
        }
    }

    /// Evicts cached sprites belonging to a specific hot-loaded theme (call on update or uninstall).
    public func evictHotThemeSprites(installId: String) {
        let prefix = "__hot__/\(installId)/"
        imageCacheLock.withLock {
            for key in imageCache.keys where key.hasPrefix(prefix) {
                if let removed = imageCache.removeValue(forKey: key) {
                    imageCacheBytes = max(0, imageCacheBytes - removed.bytes)
                }
            }
            for key in Array(scaledImageCache.keys) where key.name.hasPrefix(prefix) {
                if let removed = scaledImageCache.removeValue(forKey: key) {
                    scaledImageCacheBytes = max(0, scaledImageCacheBytes - removed.bytes)
                }
            }
            missingImages = missingImages.filter { !$0.hasPrefix(prefix) }
        }
    }

    /// Thread-safely updates the live dark-styled map tile rendered inside navigation widgets.
    public func setDynamicMapBackdrop(_ image: CGImage?) {
        imageCacheLock.withLock {
            dynamicMapBackdrop = image
        }
    }

    /// Thread-safely binds a single active static custom wallpaper for `theme`.
    /// Only one decoded wallpaper image is retained in memory at a time; binding for a specific
    /// theme prevents stale-frame flash during theme transitions.
    public func setCustomWallpaper(
        _ image: CGImage?,
        for theme: DashboardTheme?,
        config: CustomWallpaperConfig = CustomWallpaperConfig()
    ) {
        setCustomWallpaper(
            image,
            forThemeId: theme?.rawValue,
            supportsCustomWallpaper: theme?.capabilities.supportsCustomWallpaper ?? false,
            config: config
        )
    }

    public func setCustomWallpaper(
        _ image: CGImage?,
        forThemeId themeId: String?,
        supportsCustomWallpaper: Bool,
        config: CustomWallpaperConfig = CustomWallpaperConfig()
    ) {
        let safeConfig = config.clamped()
        imageCacheLock.withLock {
            customWallpaperGeneration &+= 1
            for key in Array(scaledImageCache.keys) where key.name.hasPrefix("__wallpaper__/") {
                if let removed = scaledImageCache.removeValue(forKey: key) {
                    scaledImageCacheBytes = max(0, scaledImageCacheBytes - removed.bytes)
                }
            }
            if let image, let themeId, supportsCustomWallpaper {
                customWallpaperThemeId = themeId
                customWallpaperImage = image
                customWallpaperConfig = safeConfig
            } else {
                customWallpaperThemeId = nil
                customWallpaperImage = nil
                customWallpaperConfig = CustomWallpaperConfig(isEnabled: false)
            }
        }
    }

    /// Releases cached HiDPI pixel buffer pools above `maxPixels` (e.g. when leaving phone full-screen mode)
    /// while preserving standard casting pools so scooter streaming stays zero-allocation.
    public func releaseOversizedPixelBufferPools(maxPixels: Int = 1280 * 720) {
        poolLock.withLock {
            pixelBufferPools = pixelBufferPools.filter { key, _ in
                (key.width * key.height) <= maxPixels
            }
        }
    }

    /// 全屏歌词仪表独立渲染路径：按当前屏原生分辨率铺满绘制，不受普通主题的旧 16:9 视口缩放影响。
    private func renderLyricDashboardPixelBuffer(
        snapshot: TelemetrySnapshot,
        screenProfile: DashScreenProfile
    ) -> CVPixelBuffer? {
        guard let lyricState = lyricDashboardState, lyricState.enabled else { return nil }
        let renderStartUptime = ProcessInfo.processInfo.systemUptime
        defer { recordRenderMs(max(0.0, (ProcessInfo.processInfo.systemUptime - renderStartUptime) * 1000.0)) }
        let renderW = screenProfile.backingPixelWidth
        let renderH = screenProfile.backingPixelHeight
        let scaleX = Double(renderW) / max(1.0, screenProfile.width)
        let scaleY = Double(renderH) / max(1.0, screenProfile.height)
        guard let buffer = leasePixelBuffer(width: renderW, height: renderH) else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let baseAddress = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let ctx = CGContext(
            data: baseAddress,
            width: renderW,
            height: renderH,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(renderH))
        ctx.scaleBy(x: CGFloat(scaleX), y: -CGFloat(scaleY))
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.setAllowsFontSmoothing(true)
        ctx.setShouldSmoothFonts(true)
        ctx.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: screenProfile.width, height: screenProfile.height))
        let canvas = CoreGraphicsDashCanvas(
            ctx: ctx,
            screen: screenProfile,
            colorSpace: colorSpace,
            fontProvider: self,
            shadowScale: CGFloat(min(scaleX, scaleY)),
            deviceScaleX: scaleX,
            deviceScaleY: scaleY,
            customWallpaperImage: nil,
            customWallpaperConfig: CustomWallpaperConfig(isEnabled: false),
            customWallpaperGeneration: 0
        )
        canvas.markContentReferenceFrame()
        drawLyricDashboard(
            canvas: canvas,
            snapshot: snapshot.withDashboardSpeedLimit(),
            state: lyricState
        )
        return buffer
    }

    /// Unified entry point supporting both built-in `DashboardTheme` cases and dynamically loaded hot themes.
    public func renderPixelBuffer(
        snapshot: TelemetrySnapshot,
        selection: ThemeSelection,
        screenProfile: DashScreenProfile = .fiveInch,
        drawKeepoutGuides: Bool = false
    ) -> CVPixelBuffer? {
        if lyricDashboardState?.enabled == true {
            return renderLyricDashboardPixelBuffer(snapshot: snapshot, screenProfile: screenProfile)
        }
        switch selection {
        case .builtin(let theme):
            return renderPixelBuffer(
                snapshot: snapshot,
                theme: theme,
                screenProfile: screenProfile,
                drawKeepoutGuides: drawKeepoutGuides
            )
        case .hot(let installId):
            return renderHotThemePixelBuffer(
                snapshot: snapshot,
                installId: installId,
                screenProfile: screenProfile,
                drawKeepoutGuides: drawKeepoutGuides
            )
        }
    }

    private func renderHotThemePixelBuffer(
        snapshot: TelemetrySnapshot,
        installId: String,
        screenProfile: DashScreenProfile,
        drawKeepoutGuides: Bool
    ) -> CVPixelBuffer? {
        guard let store = hotThemeStore, let installed = store.installedTheme(for: installId) else {
            return renderPixelBuffer(
                snapshot: snapshot,
                theme: .cyberSport,
                screenProfile: screenProfile,
                drawKeepoutGuides: drawKeepoutGuides
            )
        }
        let renderStartUptime = ProcessInfo.processInfo.systemUptime
        defer { recordRenderMs(max(0.0, (ProcessInfo.processInfo.systemUptime - renderStartUptime) * 1000.0)) }
        let desc = AnyThemeDescriptor(hot: installed)
        let logicalW = max(64, Int(screenProfile.width.rounded()))
        let logicalH = max(64, Int(screenProfile.height.rounded()))
        let renderW = screenProfile.backingPixelWidth
        let renderH = screenProfile.backingPixelHeight
        let scaleX = Double(renderW) / max(1.0, screenProfile.width)
        let scaleY = Double(renderH) / max(1.0, screenProfile.height)
        guard let buffer = leasePixelBuffer(width: renderW, height: renderH) else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let ctx = CGContext(
            data: baseAddress,
            width: renderW,
            height: renderH,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return nil }

        ctx.translateBy(x: 0, y: CGFloat(renderH))
        ctx.scaleBy(x: CGFloat(scaleX), y: -CGFloat(scaleY))
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.setAllowsFontSmoothing(true)
        ctx.setShouldSmoothFonts(true)
        ctx.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: screenProfile.width, height: screenProfile.height))

        let boundWallpaper: (image: CGImage, config: CustomWallpaperConfig, generation: UInt64)? = imageCacheLock.withLock {
            guard desc.capabilities.supportsCustomWallpaper,
                  customWallpaperThemeId == installId,
                  customWallpaperConfig.isEnabled,
                  let img = customWallpaperImage else {
                return nil
            }
            return (img, customWallpaperConfig, customWallpaperGeneration)
        }

        var effectiveSnapshot = snapshot
        if let wp = boundWallpaper {
            if !effectiveSnapshot.wallpaper.hasWallpaper {
                effectiveSnapshot.wallpaper = wp.config.toPresentation(hasImage: true)
            }
        } else if effectiveSnapshot.wallpaper.hasWallpaper {
            effectiveSnapshot.wallpaper.hasWallpaper = false
        }

        let canvas = CoreGraphicsDashCanvas(
            ctx: ctx,
            screen: screenProfile,
            colorSpace: colorSpace,
            fontProvider: self,
            shadowScale: CGFloat(min(scaleX, scaleY)),
            deviceScaleX: scaleX,
            deviceScaleY: scaleY,
            customWallpaperImage: boundWallpaper?.image,
            customWallpaperConfig: boundWallpaper?.config,
            customWallpaperGeneration: boundWallpaper?.generation ?? 0
        )

        stepNitroOverlayFX(fx: nitroFX, s: effectiveSnapshot, themeKey: installId)
        effectiveSnapshot = effectiveSnapshot.withDashboardSpeedLimit()
        let nitroFullyOpaque: Bool
        if let override = nitroEffectOverride {
            nitroFullyOpaque = override.opaqueTakeover && defaultNitroEffectIsFullyOpaque(nitroFX)
        } else if !desc.capabilities.hasCustomNitroEffect {
            nitroFullyOpaque = defaultNitroEffectIsFullyOpaque(nitroFX)
        } else {
            nitroFullyOpaque = desc.capabilities.nitroOpaqueTakeover && defaultNitroEffectIsFullyOpaque(nitroFX)
        }

        let instance = store.executable(for: installId)
        if !nitroFullyOpaque {
            let needsZeehoViewport = (screenProfile.id == DashScreenProfile.zeehoSixTwoInch.id) && !screenProfile.isZeehoFullScreenViewport
            let needsZeehoFullBleed = DashScreenProfile.isZeehoFullScreen(screenProfile)
            let needsLegacyViewport = !needsZeehoViewport && !needsZeehoFullBleed && !desc.capabilities.isReactiveLayout && (logicalW != Self.width || logicalH != Self.height)
            let needsZeehoFullBleedLegacyScale = needsZeehoFullBleed && !desc.capabilities.isReactiveLayout
            if needsZeehoViewport {
                let srcW = Double(Self.width)
                let srcH = Double(Self.height)
                let cropTop = 48.0
                let activeH = srcH - cropTop
                let s = min(Double(logicalW) / srcW, Double(logicalH) / activeH)
                let fitW = srcW * s
                let fitH = activeH * s
                let dx = (Double(logicalW) - fitW) * 0.5
                let dy = (Double(logicalH) - fitH) * 0.5
                let virtualProfile = DashScreenProfile(
                    id: screenProfile.id,
                    displayName: screenProfile.displayName,
                    width: srcW,
                    height: srcH,
                    physicalInches: screenProfile.physicalInches,
                    topInset: cropTop,
                    floatingAnchor: .none,
                    floatingKeepout: nil,
                    brand: screenProfile.brand,
                    screenSize: screenProfile.screenSize
                )
                canvas.save()
                canvas.clipRect(rect: DashRect(x: dx, y: dy, width: fitW, height: fitH))
                canvas.translate(dx: dx, dy: dy - cropTop * s)
                canvas.scale(sx: s, sy: s)
                canvas.screen = virtualProfile
            } else if needsLegacyViewport {
                let fit = NinebotDashboardModel.aspectFitRect(
                    sourceWidth: Self.width,
                    sourceHeight: Self.height,
                    targetWidth: logicalW,
                    targetHeight: logicalH
                )
                let s = fit.width / Double(Self.width)
                canvas.save()
                canvas.clipRect(rect: DashRect(x: fit.x, y: fit.y, width: fit.width, height: fit.height))
                canvas.translate(dx: fit.x, dy: fit.y)
                canvas.scale(sx: s, sy: s)
                canvas.screen = .fiveInch
            } else if needsZeehoFullBleedLegacyScale {
                let srcW = Double(Self.width)
                let srcH = Double(Self.height)
                let sx = Double(logicalW) / srcW
                let sy = Double(logicalH) / srcH
                let virtualProfile = DashScreenProfile(
                    id: screenProfile.id,
                    displayName: screenProfile.displayName,
                    width: srcW,
                    height: srcH,
                    physicalInches: screenProfile.physicalInches,
                    topInset: 0.0,
                    floatingAnchor: .none,
                    floatingKeepout: nil,
                    brand: screenProfile.brand,
                    screenSize: screenProfile.screenSize
                )
                canvas.save()
                canvas.translate(dx: 0, dy: 0)
                canvas.scale(sx: sx, sy: sy)
                canvas.screen = virtualProfile
            }

            canvas.markContentReferenceFrame()
            if let instance {
                if let err = FluxRuntime.renderTheme(
                    instance: instance,
                    installId: installId,
                    canvas: canvas,
                    powerFX: powerFX,
                    reactiveFX: reactiveFX,
                    snapshot: effectiveSnapshot
                ) {
                    store.recordRuntimeError(err.localizedDescription, for: installId)
                } else {
                    drawHotThemeDateOverlay(
                        canvas: canvas,
                        screen: screenProfile,
                        snapshot: effectiveSnapshot,
                        installId: installId,
                        reactiveFX: reactiveFX
                    )
                    drawHotThemeRidingModeOverlay(
                        canvas: canvas,
                        screen: screenProfile,
                        snapshot: effectiveSnapshot,
                        installId: installId,
                        reactiveFX: reactiveFX
                    )
                }
            } else {
                FluxRuntime.drawFailSafeSpeedHUD(
                    canvas: canvas,
                    snapshot: effectiveSnapshot,
                    errorSummary: store.lastRuntimeError(for: installId) ?? "主题加载失败"
                )
            }
            drawWeatherAlertBanner(canvas: canvas, s: effectiveSnapshot)
            drawHotThemeCruiseIcon(
                canvas: canvas,
                s: effectiveSnapshot,
                installId: installId
            )
            // Shared external-controller temperature badge for hot-loaded community themes too:
            // placed by bestBadgeRect using the theme's painted content rects (no per-theme edits).
            drawControllerTempBadge(
                canvas: canvas,
                s: effectiveSnapshot,
                skipForNativeTempDisplay: false,
                hotThemeInstallId: installId
            )

            if needsZeehoViewport || needsLegacyViewport || needsZeehoFullBleedLegacyScale {
                canvas.restore()
                canvas.screen = screenProfile
            }
        }

        if let override = nitroEffectOverride {
            if isNitroOverlayFXVisible(nitroFX) {
                let nitroCtx = makeNitroEffectContext(
                    canvas: canvas,
                    nitroFX: nitroFX,
                    powerFX: powerFX,
                    reactiveFX: reactiveFX,
                    s: effectiveSnapshot,
                    isLightTheme: desc.isLightAppearance
                )
                override.draw(canvas, nitroCtx)
            }
        } else if isNitroOverlayFXVisible(nitroFX) {
            let nitroCtx = makeNitroEffectContext(
                canvas: canvas,
                nitroFX: nitroFX,
                powerFX: powerFX,
                reactiveFX: reactiveFX,
                s: effectiveSnapshot,
                isLightTheme: desc.isLightAppearance
            )
            if desc.capabilities.hasCustomNitroEffect, let instance {
                if let err = FluxRuntime.renderNitro(instance: instance, installId: installId, canvas: canvas, ctx: nitroCtx) {
                    store.recordRuntimeError(err.localizedDescription, for: installId)
                }
            } else {
                drawDefaultNitroEffect(canvas: canvas, ctx: nitroCtx)
            }
        }

        if drawKeepoutGuides {
            drawKeepoutDebugOverlay(canvas: canvas)
        }
        return buffer
    }
    /// Renders a telemetry frame into a newly leased 32BGRA CVPixelBuffer matching `screenProfile`.
    /// Reactive themes draw natively at `screenProfile.width x screenProfile.height` (rasterized at
    /// `screenProfile.backingPixelWidth x screenProfile.backingPixelHeight` when `backingScale > 1.0`);
    /// unmigrated legacy themes automatically receive a crisp vector AspectFit viewport transform.
    public func renderPixelBuffer(
        snapshot: TelemetrySnapshot,
        theme: DashboardTheme,
        screenProfile: DashScreenProfile = .fiveInch,
        drawKeepoutGuides: Bool = false
    ) -> CVPixelBuffer? {
        let renderStartUptime = ProcessInfo.processInfo.systemUptime
        defer { recordRenderMs(max(0.0, (ProcessInfo.processInfo.systemUptime - renderStartUptime) * 1000.0)) }
        if lyricDashboardState?.enabled == true {
            return renderLyricDashboardPixelBuffer(snapshot: snapshot, screenProfile: screenProfile)
        }
        let logicalW = max(64, Int(screenProfile.width.rounded()))
        let logicalH = max(64, Int(screenProfile.height.rounded()))
        let renderW = screenProfile.backingPixelWidth
        let renderH = screenProfile.backingPixelHeight
        let scaleX = Double(renderW) / max(1.0, screenProfile.width)
        let scaleY = Double(renderH) / max(1.0, screenProfile.height)
        guard let buffer = leasePixelBuffer(width: renderW, height: renderH) else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue

        guard let ctx = CGContext(
            data: baseAddress,
            width: renderW,
            height: renderH,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return nil }

        // Flip to top-left origin and map logical coordinates (0..screenProfile.width x height) to HiDPI backing pixels.
        ctx.translateBy(x: 0, y: CGFloat(renderH))
        ctx.scaleBy(x: CGFloat(scaleX), y: -CGFloat(scaleY))
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.setAllowsFontSmoothing(true)
        ctx.setShouldSmoothFonts(true)
        ctx.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: screenProfile.width, height: screenProfile.height))

        let boundWallpaper: (image: CGImage, config: CustomWallpaperConfig, generation: UInt64)? = imageCacheLock.withLock {
            guard theme.capabilities.supportsCustomWallpaper,
                  customWallpaperThemeId == theme.rawValue,
                  customWallpaperConfig.isEnabled,
                  let img = customWallpaperImage else {
                return nil
            }
            return (img, customWallpaperConfig, customWallpaperGeneration)
        }

        var effectiveSnapshot = snapshot
        if let wp = boundWallpaper {
            if !effectiveSnapshot.wallpaper.hasWallpaper {
                effectiveSnapshot.wallpaper = wp.config.toPresentation(hasImage: true)
            }
        } else if effectiveSnapshot.wallpaper.hasWallpaper {
            effectiveSnapshot.wallpaper.hasWallpaper = false
        }

        let canvas = CoreGraphicsDashCanvas(
            ctx: ctx,
            screen: screenProfile,
            colorSpace: colorSpace,
            fontProvider: self,
            shadowScale: CGFloat(min(scaleX, scaleY)),
            deviceScaleX: scaleX,
            deviceScaleY: scaleY,
            customWallpaperImage: boundWallpaper?.image,
            customWallpaperConfig: boundWallpaper?.config,
            customWallpaperGeneration: boundWallpaper?.generation ?? 0
        )

        stepNitroOverlayFX(fx: nitroFX, s: effectiveSnapshot, themeKey: theme.rawValue)
        effectiveSnapshot = effectiveSnapshot.withDashboardSpeedLimit()
        let lyricState = lyricDashboardState
        let lyricActive = lyricState?.enabled == true
        let nitroFullyOpaque: Bool
        if lyricActive {
            nitroFullyOpaque = false
        } else if let override = nitroEffectOverride {
            nitroFullyOpaque = override.opaqueTakeover && defaultNitroEffectIsFullyOpaque(nitroFX)
        } else {
            nitroFullyOpaque = shouldSkipBaseThemeForNitro(theme: theme, nitroFX: nitroFX)
        }
        if !nitroFullyOpaque {
            let needsZeehoViewport = (screenProfile.id == DashScreenProfile.zeehoSixTwoInch.id) && !screenProfile.isZeehoFullScreenViewport
            let needsZeehoFullBleed = DashScreenProfile.isZeehoFullScreen(screenProfile)
            let needsLegacyViewport = !needsZeehoViewport && !needsZeehoFullBleed && !theme.capabilities.isReactiveLayout && (logicalW != Self.width || logicalH != Self.height)
            let needsZeehoFullBleedLegacyScale = needsZeehoFullBleed && !theme.capabilities.isReactiveLayout
            if needsZeehoViewport {
                // Render themes in their native 16:9 reference coordinate space (848x480 with 48px top bar
                // cropped away since ZEEHO 6.2" draws its own native top/bottom bars outside the 1024x480
                // video window), then isotropically vector-scale the 848x432 active workspace to 942x480
                // centered inside 1024x480. Preserves exact 1:1 proportions without editing theme layouts.
                let srcW = Double(Self.width)
                let srcH = Double(Self.height)
                let cropTop = 48.0
                let activeH = srcH - cropTop
                let s = min(Double(logicalW) / srcW, Double(logicalH) / activeH)
                let fitW = srcW * s
                let fitH = activeH * s
                let dx = (Double(logicalW) - fitW) * 0.5
                let dy = (Double(logicalH) - fitH) * 0.5
                let virtualProfile = DashScreenProfile(
                    id: screenProfile.id,
                    displayName: screenProfile.displayName,
                    width: srcW,
                    height: srcH,
                    physicalInches: screenProfile.physicalInches,
                    topInset: cropTop,
                    floatingAnchor: .none,
                    floatingKeepout: nil,
                    brand: screenProfile.brand,
                    screenSize: screenProfile.screenSize
                )
                canvas.save()
                canvas.clipRect(rect: DashRect(x: dx, y: dy, width: fitW, height: fitH))
                canvas.translate(dx: dx, dy: dy - cropTop * s)
                canvas.scale(sx: s, sy: s)
                canvas.screen = virtualProfile
            } else if needsLegacyViewport {
                let fit = NinebotDashboardModel.aspectFitRect(
                    sourceWidth: Self.width,
                    sourceHeight: Self.height,
                    targetWidth: logicalW,
                    targetHeight: logicalH
                )
                let s = fit.width / Double(Self.width)
                canvas.save()
                canvas.clipRect(rect: DashRect(x: fit.x, y: fit.y, width: fit.width, height: fit.height))
                canvas.translate(dx: fit.x, dy: fit.y)
                canvas.scale(sx: s, sy: s)
                // Legacy themes only understand the reference 5" topology; carry the caller's keepout
                // policy across so a non-Ninebot device keeps its reclaimed upper-right corner.
                let reclaimSlot = screenProfile.floatingKeepout == nil && screenProfile.floatingAnchor == .none
                canvas.screen = DashScreenProfile.fiveInch.reclaimingNativeOverlaySlot(reclaimSlot)
            } else if needsZeehoFullBleedLegacyScale {
                let srcW = Double(Self.width)
                let srcH = Double(Self.height)
                let sx = Double(logicalW) / srcW
                let sy = Double(logicalH) / srcH
                let virtualProfile = DashScreenProfile(
                    id: screenProfile.id,
                    displayName: screenProfile.displayName,
                    width: srcW,
                    height: srcH,
                    physicalInches: screenProfile.physicalInches,
                    topInset: 0.0,
                    floatingAnchor: .none,
                    floatingKeepout: nil,
                    brand: screenProfile.brand,
                    screenSize: screenProfile.screenSize
                )
                canvas.save()
                canvas.translate(dx: 0, dy: 0)
                canvas.scale(sx: sx, sy: sy)
                canvas.screen = virtualProfile
            }

            canvas.markContentReferenceFrame()
            if lyricActive, let lyricState {
                drawLyricDashboard(canvas: canvas, snapshot: effectiveSnapshot, state: lyricState)
            } else {
                dispatchRegisteredTheme(
                    theme: theme,
                    canvas: canvas,
                    powerFX: powerFX,
                    reactiveFX: reactiveFX,
                    snapshot: effectiveSnapshot
                )
                // Shared rain alert strip on top of every theme (Spec §3.4).
                drawWeatherAlertBanner(canvas: canvas, s: effectiveSnapshot)
                // Shared external-controller temperature badge (bottom-right, every theme & screen size).
                drawControllerTempBadge(
                    canvas: canvas,
                    s: snapshot,
                    skipForNativeTempDisplay: theme.rawValue == DashboardTheme.motoSport.rawValue
                )
            }

            if needsZeehoViewport || needsLegacyViewport || needsZeehoFullBleedLegacyScale {
                canvas.restore()
                canvas.screen = screenProfile
            }
        }

        // Full-bleed Nitro Boost dispatch: theme-declared `nitroEntry` (or explicit override) -> built-in default.
        if lyricActive {
            // 歌词仪表为独立满屏画面，不叠加氮气特效。
        } else if let override = nitroEffectOverride {
            if isNitroOverlayFXVisible(nitroFX) {
                let nitroCtx = makeNitroEffectContext(
                    canvas: canvas,
                    nitroFX: nitroFX,
                    powerFX: powerFX,
                    reactiveFX: reactiveFX,
                    s: effectiveSnapshot,
                    isLightTheme: theme.isLightAppearance
                )
                override.draw(canvas, nitroCtx)
            }
        } else {
            dispatchRegisteredNitroEffect(
                theme: theme,
                canvas: canvas,
                nitroFX: nitroFX,
                powerFX: powerFX,
                reactiveFX: reactiveFX,
                snapshot: effectiveSnapshot
            )
        }

        if drawKeepoutGuides {
            drawKeepoutDebugOverlay(canvas: canvas)
        }
        return buffer
    }

    /// Extracts a CGImage snapshot from a rendered 848x480 32BGRA pixel buffer.
    public func makeCGImage(from pixelBuffer: CVPixelBuffer) -> CGImage? {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else { return nil }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue

        guard let ctx = CGContext(
            data: base,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return nil }
        return ctx.makeImage()
    }

    /// Encodes a CGImage to JPEG bytes (used for HTTP MJPEG live preview & snapshots).
    public func encodeJPEG(from cgImage: CGImage, quality: CGFloat = 0.82) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            data,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality
        ]
        CGImageDestinationAddImage(dest, cgImage, opts as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    // MARK: - Pool

    private static func createPool(width: Int, height: Int) -> CVPixelBufferPool? {
        let minBuffers = (width * height) > (1280 * 720) ? 2 : 4
        let poolAttrs: [CFString: Any] = [
            kCVPixelBufferPoolMinimumBufferCountKey: minBuffers
        ]
        let bufAttrs: [CFString: Any] = [
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey: width,
            kCVPixelBufferHeightKey: height,
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary
        ]
        var pool: CVPixelBufferPool?
        CVPixelBufferPoolCreate(kCFAllocatorDefault, poolAttrs as CFDictionary, bufAttrs as CFDictionary, &pool)
        return pool
    }

    private func leasePixelBuffer(width: Int, height: Int) -> CVPixelBuffer? {
        let key = PoolSizeKey(width: width, height: height)
        let pool: CVPixelBufferPool? = poolLock.withLock {
            if let existing = pixelBufferPools[key] {
                return existing
            }
            if pixelBufferPools.count >= 6 {
                pixelBufferPools.removeAll(keepingCapacity: true)
            }
            let created = Self.createPool(width: width, height: height)
            if let created {
                pixelBufferPools[key] = created
            }
            return created
        }

        var buffer: CVPixelBuffer?
        if let pool,
           CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &buffer) == kCVReturnSuccess {
            return buffer
        }
        let attrs: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary
        ]
        CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32BGRA,
            attrs as CFDictionary,
            &buffer
        )
        return buffer
    }

    // MARK: - Cached Cross-Platform Font Loader

    private struct FontCacheKey: Hashable {
        let sizeTenths: Int
        let weight: DashFontWeight
        let monoDigits: Bool
        let design: DashFontDesign
    }

    private func loadMechaCGFontLocked() -> CGFont? {
        if mechaCGFontLoaded {
            return mechaCGFont
        }
        mechaCGFontLoaded = true
        var candidateBundles: [Bundle] = []
        #if SWIFT_PACKAGE
        candidateBundles.append(Bundle.module)
        #endif
        candidateBundles.append(Bundle.main)
        candidateBundles.append(Bundle(for: DashboardRenderer.self))

        let fm = FileManager.default
        var fontURL: URL? = nil
        for bundle in candidateBundles {
            if let resRoot = bundle.url(forResource: "Resources", withExtension: nil),
               let enumerator = fm.enumerator(
                   at: resRoot,
                   includingPropertiesForKeys: [.isRegularFileKey],
                   options: [.skipsHiddenFiles]
               ) {
                for case let url as URL in enumerator where url.lastPathComponent == "ChakraPetch-Bold.ttf" {
                    fontURL = url
                    break
                }
            }
            if fontURL != nil { break }
            if let direct = bundle.url(forResource: "ChakraPetch-Bold", withExtension: "ttf") {
                fontURL = direct
                break
            }
        }
        if let url = fontURL,
           let data = try? Data(contentsOf: url),
           let provider = CGDataProvider(data: data as CFData),
           let cgFont = CGFont(provider) {
            mechaCGFont = cgFont
        }
        return mechaCGFont
    }

    private func loadLyricKaiCGFontLocked() -> CGFont? {
        if lyricKaiCGFontLoaded { return lyricKaiCGFont }
        lyricKaiCGFontLoaded = true
        lyricKaiCGFont = loadBundledCGFontLocked(fileName: "MaShanZheng-Regular", ext: "ttf")
        return lyricKaiCGFont
    }

    private func loadSpeedCondensedCGFontLocked() -> CGFont? {
        if speedCondensedCGFontLoaded { return speedCondensedCGFont }
        speedCondensedCGFontLoaded = true
        speedCondensedCGFont = loadBundledCGFontLocked(fileName: "BarlowSemiCondensed-SemiBold", ext: "ttf")
        return speedCondensedCGFont
    }

    private func loadBundledCGFontLocked(fileName: String, ext: String) -> CGFont? {
        var candidateBundles: [Bundle] = []
        #if SWIFT_PACKAGE
        candidateBundles.append(Bundle.module)
        #endif
        candidateBundles.append(Bundle.main)
        candidateBundles.append(Bundle(for: DashboardRenderer.self))
        let targetName = "\(fileName).\(ext)"
        let fm = FileManager.default
        var fontURL: URL? = nil
        for bundle in candidateBundles {
            if let resRoot = bundle.url(forResource: "Resources", withExtension: nil),
               let enumerator = fm.enumerator(
                   at: resRoot,
                   includingPropertiesForKeys: [.isRegularFileKey],
                   options: [.skipsHiddenFiles]
               ) {
                for case let url as URL in enumerator where url.lastPathComponent == targetName {
                    fontURL = url
                    break
                }
            }
            if fontURL != nil { break }
            if let direct = bundle.url(forResource: fileName, withExtension: ext) {
                fontURL = direct
                break
            }
        }
        if let url = fontURL,
           let data = try? Data(contentsOf: url),
           let provider = CGDataProvider(data: data as CFData),
           let cgFont = CGFont(provider) {
            return cgFont
        }
        return nil
    }

    fileprivate func makeFont(
        size: CGFloat,
        weight: DashFontWeight,
        monoDigits: Bool,
        design: DashFontDesign = .standard
    ) -> CTFont {
        let key = FontCacheKey(
            sizeTenths: Int((size * 10.0).rounded()),
            weight: weight,
            monoDigits: monoDigits,
            design: design
        )
        if let cached = fontCacheLock.withLock({ fontCache[key] }) {
            return cached
        }
        let roundedSize = CGFloat(key.sizeTenths) / 10.0
        let created: CTFont
        switch design {
        case .mecha:
            let cgFont = fontCacheLock.withLock { loadMechaCGFontLocked() }
            if let cgFont {
                created = CTFontCreateWithGraphicsFont(cgFont, roundedSize, nil, nil)
            } else {
                created = CTFontCreateWithName("DINCondensed-Bold" as CFString, roundedSize, nil)
            }
        case .serifOS:
            created = CTFontCreateWithName("TimesNewRomanPS-BoldMT" as CFString, roundedSize, nil)
        case .lyricKai:
            let cgFont = fontCacheLock.withLock { loadLyricKaiCGFontLocked() }
            if let cgFont {
                created = CTFontCreateWithGraphicsFont(cgFont, roundedSize, nil, nil)
            } else {
                created = CTFontCreateWithName("PingFangSC-Semibold" as CFString, roundedSize, nil)
            }
        case .speedCondensed:
            let cgFont = fontCacheLock.withLock { loadSpeedCondensedCGFontLocked() }
            if let cgFont {
                created = CTFontCreateWithGraphicsFont(cgFont, roundedSize, nil, nil)
            } else {
                created = CTFontCreateWithName("DINCondensed-Bold" as CFString, roundedSize, nil)
            }
        case .standard:
            #if canImport(UIKit)
            let uiWeight: UIFont.Weight
            switch weight {
            case .medium: uiWeight = .medium
            case .semibold: uiWeight = .semibold
            case .bold: uiWeight = .bold
            case .heavy: uiWeight = .heavy
            }
            let font = monoDigits
                ? UIFont.monospacedDigitSystemFont(ofSize: roundedSize, weight: uiWeight)
                : UIFont.systemFont(ofSize: roundedSize, weight: uiWeight)
            created = font as CTFont
            #elseif canImport(AppKit)
            let nsWeight: NSFont.Weight
            switch weight {
            case .medium: nsWeight = .medium
            case .semibold: nsWeight = .semibold
            case .bold: nsWeight = .bold
            case .heavy: nsWeight = .heavy
            }
            let font = monoDigits
                ? NSFont.monospacedDigitSystemFont(ofSize: roundedSize, weight: nsWeight)
                : NSFont.systemFont(ofSize: roundedSize, weight: nsWeight)
            created = font as CTFont
            #else
            created = CTFontCreateWithName("HelveticaNeue-Bold" as CFString, roundedSize, nil)
            #endif
        }
        fontCacheLock.withLock {
            if fontCache.count > 384 { fontCache.removeAll(keepingCapacity: true) }
            fontCache[key] = created
        }
        return created
    }

    // MARK: - Cached Cross-Platform Theme Sprite Loader (SwiftPM Bundle.module + iOS Xcode Bundle.main)

    private static func buildSpriteURLIndex() -> [String: URL] {
        var index: [String: URL] = [:]
        var candidateBundles: [Bundle] = []
        #if SWIFT_PACKAGE
        candidateBundles.append(Bundle.module)
        #endif
        candidateBundles.append(Bundle.main)
        candidateBundles.append(Bundle(for: DashboardRenderer.self))

        let fm = FileManager.default
        for bundle in candidateBundles {
            // 1. Recursively index `Resources/` (SwiftPM `.copy("Resources")` or folder references)
            if let resRoot = bundle.url(forResource: "Resources", withExtension: nil),
               let enumerator = fm.enumerator(
                   at: resRoot,
                   includingPropertiesForKeys: [.isRegularFileKey],
                   options: [.skipsHiddenFiles]
               ) {
                for case let url as URL in enumerator where url.pathExtension.lowercased() == "png" {
                    let key = url.deletingPathExtension().lastPathComponent
                    if index[key] == nil {
                        index[key] = url
                    }
                }
            }
            // 2. Index flattened PNGs directly under bundle resource root (Xcode Copy Bundle Resources)
            if let rootURL = bundle.resourceURL,
               let items = try? fm.contentsOfDirectory(
                   at: rootURL,
                   includingPropertiesForKeys: [.isRegularFileKey],
                   options: [.skipsHiddenFiles]
               ) {
                for url in items where url.pathExtension.lowercased() == "png" {
                    let key = url.deletingPathExtension().lastPathComponent
                    if index[key] == nil {
                        index[key] = url
                    }
                }
            }
        }
        return index
    }

    fileprivate func loadImage(named name: String) -> CGImage? {
        if name == "__nav_map_backdrop" {
            return imageCacheLock.withLock { dynamicMapBackdrop }
        }
        if let generated = lyricGeneratedLayers.object(forKey: name as NSString) {
            return generated
        }
        if let ambient = lyricAmbientLayers.object(forKey: name as NSString) {
            return ambient
        }
        if name.hasPrefix(Self.lyricArtworkDrawPrefix) {
            let rawURL = String(name.dropFirst(Self.lyricArtworkDrawPrefix.count))
            return lyricArtworkImage(for: rawURL)
        }

        let cachedHit: (CGImage?, Bool, URL?, Bool) = imageCacheLock.withLock {
            if var entry = imageCache[name] {
                imageAccessTick &+= 1
                entry.lastTick = imageAccessTick
                imageCache[name] = entry
                return (entry.image, false, nil, true)
            }
            if missingImages.contains(name) {
                return (nil, true, nil, true)
            }
            if let index = spriteURLIndex {
                return (nil, false, index[name], true)
            }
            return (nil, false, nil, false)
        }
        if let hit = cachedHit.0 { return hit }
        if cachedHit.1 { return nil }

        var foundURL = cachedHit.2
        if name.hasPrefix("__hot__/") {
            foundURL = hotThemeStore?.resolveAssetURL(scopedKey: name)
        } else {
            if !cachedHit.3 {
                let built = Self.buildSpriteURLIndex()
                foundURL = imageCacheLock.withLock {
                    if spriteURLIndex == nil {
                        spriteURLIndex = built
                    }
                    return spriteURLIndex?[name]
                }
            }
            if foundURL == nil {
                var fallbackBundles: [Bundle] = []
                #if SWIFT_PACKAGE
                fallbackBundles.append(Bundle.module)
                #endif
                fallbackBundles.append(Bundle.main)
                fallbackBundles.append(Bundle(for: DashboardRenderer.self))
                for bundle in fallbackBundles {
                    if let url = bundle.url(forResource: name, withExtension: "png") {
                        foundURL = url
                        imageCacheLock.withLock { spriteURLIndex?[name] = url }
                        break
                    }
                }
            }
        }

        guard let url = foundURL,
              let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            imageCacheLock.withLock {
                if missingImages.count > 256 {
                    missingImages.removeAll(keepingCapacity: true)
                }
                missingImages.insert(name)
            }
            return nil
        }

        let approxBytes = max(1, max(cg.bytesPerRow * cg.height, cg.width * cg.height * 4))
        imageCacheLock.withLock {
            imageAccessTick &+= 1
            if let prev = imageCache[name] {
                imageCacheBytes = max(0, imageCacheBytes - prev.bytes)
            }
            imageCache[name] = CachedSprite(image: cg, bytes: approxBytes, lastTick: imageAccessTick)
            imageCacheBytes += approxBytes

            while imageCacheBytes > spriteCacheByteLimit && imageCache.count > 1 {
                var oldestKey: String?
                var oldestTick: UInt64 = .max
                for (k, v) in imageCache where k != name {
                    if v.lastTick < oldestTick {
                        oldestTick = v.lastTick
                        oldestKey = k
                    }
                }
                guard let evictKey = oldestKey, let removed = imageCache.removeValue(forKey: evictKey) else {
                    break
                }
                imageCacheBytes = max(0, imageCacheBytes - removed.bytes)
            }
        }
        return cg
    }
}

// MARK: - CoreGraphics + CoreText Backend Adapter for DashCanvas

private final class CoreGraphicsDashCanvas: DashCanvas {
    var screen: DashScreenProfile
    private let ctx: CGContext
    private let colorSpace: CGColorSpace
    private let fontProvider: DashboardRenderer
    private let shadowScale: CGFloat
    private var ctmScaleX: Double
    private var ctmScaleY: Double
    private var ctmScaleStack: [(Double, Double)] = []
    private let customWallpaperImage: CGImage?
    private let customWallpaperConfig: CustomWallpaperConfig?
    private let customWallpaperGeneration: UInt64
    private var currentFontDesign: DashFontDesign = .standard
    private var fontDesignStack: [DashFontDesign] = []

    /// 主题已画过的文字/卡片区域，控温徽标等浮层据此避让。
    private(set) var paintedContentRects: [DashRect] = []

    /// 主题开始绘制时的 CTM：把各处局部坐标换算回主题坐标系。
    private var contentReferenceCTM: CGAffineTransform?

    /// 在主题绘制前打一个坐标参考点（此时画布已经做完 viewport 变换）。
    func markContentReferenceFrame() {
        contentReferenceCTM = ctx.ctm
    }

    func notePaintedContent(_ rect: DashRect) {
        guard rect.width > 0.5, rect.height > 0.5, paintedContentRects.count < 600 else { return }
        var record = rect
        if let reference = contentReferenceCTM {
            let device = CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
                .applying(ctx.ctm)
                .applying(reference.inverted())
                .standardized
            record = DashRect(
                x: Double(device.minX),
                y: Double(device.minY),
                width: Double(device.width),
                height: Double(device.height)
            )
        }
        paintedContentRects.append(record)
    }

    init(
        ctx: CGContext,
        screen: DashScreenProfile,
        colorSpace: CGColorSpace,
        fontProvider: DashboardRenderer,
        shadowScale: CGFloat = 1.0,
        deviceScaleX: Double = 1.0,
        deviceScaleY: Double = 1.0,
        customWallpaperImage: CGImage? = nil,
        customWallpaperConfig: CustomWallpaperConfig? = nil,
        customWallpaperGeneration: UInt64 = 0
    ) {
        self.ctx = ctx
        self.screen = screen
        self.colorSpace = colorSpace
        self.fontProvider = fontProvider
        self.shadowScale = max(1.0, shadowScale)
        self.ctmScaleX = max(0.1, abs(deviceScaleX))
        self.ctmScaleY = max(0.1, abs(deviceScaleY))
        self.customWallpaperImage = customWallpaperImage
        self.customWallpaperConfig = customWallpaperConfig
        self.customWallpaperGeneration = customWallpaperGeneration
    }

    var hasCustomWallpaper: Bool {
        customWallpaperImage != nil && customWallpaperConfig != nil
    }

    func drawCustomWallpaper(rect: DashRect) {
        guard let img = customWallpaperImage, let cfg = customWallpaperConfig,
              rect.width > 0.0, rect.height > 0.0 else { return }
        let dest = computeWallpaperDrawRect(
            imageWidth: Double(img.width),
            imageHeight: Double(img.height),
            target: rect,
            zoom: cfg.zoom,
            offsetX: cfg.offsetX,
            offsetY: cfg.offsetY
        )
        ctx.saveGState()
        ctx.clip(to: cgRect(rect))
        // A full-screen photo re-sampled at `.high` on every frame is one of the most expensive
        // per-frame ops; bake it once to its real device-pixel size and blit with fast `.low` filtering.
        let targetW = dest.width * ctmScaleX
        let targetH = dest.height * ctmScaleY
        let scaledWp: (image: CGImage, scaled: Bool)
        if targetW.isFinite, targetH.isFinite, targetW > 0.0, targetH > 0.0 {
            scaledWp = fontProvider.cachedScaledImage(
                name: "__wallpaper__/\(customWallpaperGeneration)",
                image: img,
                targetWidthPx: Int(targetW.rounded()),
                targetHeightPx: Int(targetH.rounded()),
                expectedWallpaperGeneration: customWallpaperGeneration
            )
        } else {
            scaledWp = (img, false)
        }
        ctx.interpolationQuality = scaledWp.scaled ? .low : .high
        // Flip local Y inside the flipped top-left-origin CGContext so CGImage draws right-side-up.
        ctx.translateBy(x: CGFloat(dest.x), y: CGFloat(dest.y + dest.height))
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(scaledWp.image, in: CGRect(x: 0, y: 0, width: CGFloat(dest.width), height: CGFloat(dest.height)))
        ctx.restoreGState()

        // ZEEHO 全屏主题把状态栏（天气图标/°C、时钟、航向）放在最上方；
        // 浅色天空壁纸会让白色/浅蓝图标几乎看不见，这里在壁纸顶部补一层很淡的暗角。
        if screen.isZeehoFullScreenViewport {
            let topH = min(CGFloat(rect.height * 0.17), 104.0)
            if let gradient = fontProvider.cachedGradient(
                colors: [rgba(0.0, 0.0, 0.0, 0.46), rgba(0.0, 0.0, 0.0, 0.0)],
                locations: [0.0, 1.0],
                colorSpace: colorSpace
            ) {
                ctx.saveGState()
                ctx.clip(to: cgRect(rect))
                ctx.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: 0.0, y: CGFloat(rect.y)),
                    end: CGPoint(x: 0.0, y: CGFloat(rect.y) + topH),
                    options: []
                )
                ctx.restoreGState()
            }
        }
    }

    func save() {
        ctx.saveGState()
        fontDesignStack.append(currentFontDesign)
        ctmScaleStack.append((ctmScaleX, ctmScaleY))
    }

    func restore() {
        ctx.restoreGState()
        if let prev = fontDesignStack.popLast() {
            currentFontDesign = prev
        }
        if let prevScale = ctmScaleStack.popLast() {
            ctmScaleX = prevScale.0
            ctmScaleY = prevScale.1
        }
    }

    func setFontDesign(design: DashFontDesign) {
        currentFontDesign = design
    }

    func translate(dx: Double, dy: Double) {
        ctx.translateBy(x: CGFloat(dx), y: CGFloat(dy))
    }

    func rotate(angle: Double) {
        ctx.rotate(by: CGFloat(angle))
    }

    func setAdditiveBlend() {
        ctx.setBlendMode(.plusLighter)
    }

    func scale(sx: Double, sy: Double) {
        ctx.scaleBy(x: CGFloat(sx), y: CGFloat(sy))
        if sx.isFinite, sy.isFinite {
            ctmScaleX *= max(0.01, abs(sx))
            ctmScaleY *= max(0.01, abs(sy))
        }
    }

    func clipRect(rect: DashRect) {
        ctx.clip(to: cgRect(rect))
    }

    func clipPath(path: DashPath, evenOdd: Bool) {
        ctx.addPath(cgPath(path))
        ctx.clip(using: evenOdd ? .evenOdd : .winding)
    }

    func clipStrokedPath(path: DashPath, lineWidth: Double, cap: DashLineCap, join: DashLineJoin) {
        ctx.addPath(cgPath(path))
        ctx.setLineWidth(CGFloat(lineWidth))
        ctx.setLineCap(cgCap(cap))
        ctx.setLineJoin(cgJoin(join))
        ctx.replacePathWithStrokedPath()
        ctx.clip()
    }

    func clipOutKeepouts() {
        let sp = screen
        let safeW = max(0.0, sp.width - sp.leftInset - sp.rightInset)
        let safeH = max(0.0, sp.height - sp.topInset - sp.bottomInset)
        ctx.clip(to: CGRect(x: sp.leftInset, y: sp.topInset, width: safeW, height: safeH))

        let fullCanvas = CGRect(x: 0, y: 0, width: sp.width, height: sp.height)
        func subtractRect(_ r: DashRect) {
            let clamped = cgRect(r).intersection(fullCanvas)
            guard !clamped.isNull, clamped.width > 0, clamped.height > 0 else { return }
            let p = CGMutablePath()
            p.addRect(fullCanvas)
            p.addRect(clamped)
            ctx.addPath(p)
            ctx.clip(using: .evenOdd)
        }

        if let fk = sp.floatingKeepout {
            subtractRect(fk)
        }
        for extra in sp.extraKeepouts {
            subtractRect(extra)
        }
    }

    func clipOutNinebotKeepouts() {
        clipOutKeepouts()
    }

    private func scaledShadowBlur(_ logicalBlur: CGFloat) -> CGFloat {
        min(42.0, logicalBlur * shadowScale)
    }

    func setShadow(blur: Double, color: DashColor) {
        ctx.setShadow(offset: .zero, blur: scaledShadowBlur(CGFloat(blur)), color: cgColor(color))
    }

    func clearShadow() {
        ctx.setShadow(offset: .zero, blur: 0, color: nil)
    }

    func fillRect(rect: DashRect, color: DashColor) {
        ctx.saveGState()
        ctx.setFillColor(cgColor(color))
        ctx.fill(cgRect(rect))
        ctx.restoreGState()
    }

    func fillPath(path: DashPath, color: DashColor) {
        ctx.saveGState()
        ctx.addPath(cgPath(path))
        ctx.setFillColor(cgColor(color))
        ctx.fillPath()
        ctx.restoreGState()
    }

    func strokePath(path: DashPath, color: DashColor, lineWidth: Double, cap: DashLineCap, join: DashLineJoin, dash: [Double]?) {
        ctx.saveGState()
        ctx.addPath(cgPath(path))
        ctx.setStrokeColor(cgColor(color))
        ctx.setLineWidth(CGFloat(lineWidth))
        ctx.setLineCap(cgCap(cap))
        ctx.setLineJoin(cgJoin(join))
        if let dash, !dash.isEmpty {
            ctx.setLineDash(phase: 0, lengths: dash.map { CGFloat($0) })
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    func fillCircle(cx: Double, cy: Double, radius: Double, color: DashColor) {
        ctx.saveGState()
        ctx.setFillColor(cgColor(color))
        let r = CGFloat(radius)
        ctx.fillEllipse(in: CGRect(x: CGFloat(cx) - r, y: CGFloat(cy) - r, width: r * 2, height: r * 2))
        ctx.restoreGState()
    }

    func drawLine(x1: Double, y1: Double, x2: Double, y2: Double, color: DashColor, width: Double, cap: DashLineCap) {
        ctx.saveGState()
        ctx.setStrokeColor(cgColor(color))
        ctx.setLineWidth(CGFloat(width))
        ctx.setLineCap(cgCap(cap))
        ctx.move(to: CGPoint(x: x1, y: y1))
        ctx.addLine(to: CGPoint(x: x2, y: y2))
        ctx.strokePath()
        ctx.restoreGState()
    }

    func drawArc(cx: Double, cy: Double, radius: Double, startDeg: Double, endDeg: Double, color: DashColor, lineWidth: Double, cap: DashLineCap) {
        ctx.saveGState()
        ctx.setStrokeColor(cgColor(color))
        ctx.setLineWidth(CGFloat(lineWidth))
        ctx.setLineCap(cgCap(cap))
        ctx.addArc(
            center: CGPoint(x: cx, y: cy),
            radius: CGFloat(radius),
            startAngle: CGFloat(startDeg * .pi / 180.0),
            endAngle: CGFloat(endDeg * .pi / 180.0),
            clockwise: false
        )
        ctx.strokePath()
        ctx.restoreGState()
    }

    func drawPill(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double) {
        let r = cgRect(rect)
        guard r.width > 0, r.height > 0 else { return }
        notePaintedContent(rect)
        let cr = safeCornerRadius(radius, for: r)
        let path: CGPath
        if cr > 0 {
            path = CGPath(roundedRect: r, cornerWidth: cr, cornerHeight: cr, transform: nil)
        } else {
            path = CGPath(rect: r, transform: nil)
        }
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setFillColor(cgColor(fill))
        ctx.fillPath()
        ctx.addPath(path)
        ctx.setStrokeColor(cgColor(stroke))
        ctx.setLineWidth(1.2)
        ctx.strokePath()
        ctx.restoreGState()
    }

    func drawSolidCard(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double) {
        drawPill(rect: rect, fill: fill, stroke: stroke, radius: radius)
    }

    func drawGlassCard(rect: DashRect) {
        drawSolidCard(
            rect: rect,
            fill: rgba(16.0, 24.0, 42.0, 0.78),
            stroke: rgba(95.0, 165.0, 255.0, 0.22),
            radius: 16.0
        )
    }

    func fillLinearGradient(rect: DashRect, x1: Double, y1: Double, x2: Double, y2: Double, colors: [DashColor], locations: [Double]?) {
        guard let grad = fontProvider.cachedGradient(colors: colors, locations: locations, colorSpace: colorSpace) else { return }
        ctx.saveGState()
        ctx.clip(to: cgRect(rect))
        ctx.drawLinearGradient(
            grad,
            start: CGPoint(x: x1, y: y1),
            end: CGPoint(x: x2, y: y2),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
        ctx.restoreGState()
    }

    func drawRadialGlow(cx: Double, cy: Double, radius: Double, innerColor: DashColor, outerColor: DashColor) {
        drawRadialGradient(cx: cx, cy: cy, radius: radius, colors: [innerColor, outerColor], locations: [0.0, 1.0])
    }

    func drawRadialGradient(cx: Double, cy: Double, radius: Double, colors: [DashColor], locations: [Double]) {
        guard let grad = fontProvider.cachedGradient(colors: colors, locations: locations, colorSpace: colorSpace) else { return }
        let center = CGPoint(x: cx, y: cy)
        ctx.saveGState()
        ctx.drawRadialGradient(grad, startCenter: center, startRadius: 0, endCenter: center, endRadius: CGFloat(radius), options: [])
        ctx.restoreGState()
    }

    func drawText(
        text: String,
        x: Double,
        y: Double,
        size: Double,
        weight: DashFontWeight,
        color: DashColor,
        align: DashTextAlign,
        monoDigits: Bool,
        glowColor: DashColor?,
        skew: Double,
        kern: Double,
        strokeColor: DashColor?,
        strokeWidthPercent: Double
    ) {
        let font = fontProvider.makeFont(size: CGFloat(size), weight: weight, monoDigits: monoDigits, design: currentFontDesign)
        var attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): cgColor(color)
        ]
        if kern != 0.0 {
            attrs[NSAttributedString.Key(kCTKernAttributeName as String)] = NSNumber(value: kern)
        }
        if let strokeColor, strokeWidthPercent != 0.0 {
            attrs[NSAttributedString.Key(kCTStrokeColorAttributeName as String)] = cgColor(strokeColor)
            attrs[NSAttributedString.Key(kCTStrokeWidthAttributeName as String)] = NSNumber(value: strokeWidthPercent)
        }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
        var a: CGFloat = 0, d: CGFloat = 0, l: CGFloat = 0
        var lineWidth = CGFloat(CTLineGetTypographicBounds(line, &a, &d, &l))
        if kern != 0.0 { lineWidth -= CGFloat(kern) }

        let drawX: CGFloat
        switch align {
        case .left: drawX = CGFloat(x)
        case .center: drawX = CGFloat(x) - lineWidth * 0.5
        case .right: drawX = CGFloat(x) - lineWidth
        }
        let capHeight = CTFontGetCapHeight(font)
        let baselineY = CGFloat(y) + capHeight * 0.5

        // 文字占位登记：宽用排版宽度，高按字号估算（略放宽），供浮层避让。
        notePaintedContent(
            DashRect(
                x: Double(drawX),
                y: Double(y) - Double(size) * 0.58,
                width: Double(lineWidth),
                height: Double(size) * 1.16
            )
        )

        ctx.saveGState()
        if let glowColor {
            ctx.setShadow(offset: .zero, blur: scaledShadowBlur(kern != 0.0 ? 12 : 14), color: cgColor(glowColor))
        }
        ctx.textMatrix = CGAffineTransform(a: 1, b: 0, c: CGFloat(skew), d: -1, tx: 0, ty: 0)
        ctx.textPosition = CGPoint(x: drawX, y: baselineY)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    func drawGradientText(
        text: String,
        x: Double,
        y: Double,
        size: Double,
        colors: [DashColor],
        glowColor: DashColor,
        skew: Double,
        align: DashTextAlign,
        kern: Double,
        horizontal: Bool
    ) {
        let font = fontProvider.makeFont(size: CGFloat(size), weight: .heavy, monoDigits: true, design: currentFontDesign)
        let fallbackColor = colors.last ?? rgba(255.0, 255.0, 255.0)
        var attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): cgColor(fallbackColor)
        ]
        if kern != 0.0 {
            attrs[NSAttributedString.Key(kCTKernAttributeName as String)] = NSNumber(value: kern)
        }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
        var a: CGFloat = 0, d: CGFloat = 0, l: CGFloat = 0
        var width = CGFloat(CTLineGetTypographicBounds(line, &a, &d, &l))
        if kern != 0.0 { width -= CGFloat(kern) }
        let cap = CTFontGetCapHeight(font)

        let x0: CGFloat
        switch align {
        case .left: x0 = CGFloat(x)
        case .center: x0 = CGFloat(x) - width * 0.5
        case .right: x0 = CGFloat(x) - width
        }
        let baseline = CGFloat(y) + cap * 0.5
        let matrix = CGAffineTransform(a: 1, b: 0, c: CGFloat(skew), d: -1, tx: 0, ty: 0)

        // Glow pass
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: scaledShadowBlur(size > 60.0 ? 26 : 12), color: cgColor(glowColor))
        ctx.textMatrix = matrix
        ctx.textPosition = CGPoint(x: x0, y: baseline)
        CTLineDraw(line, ctx)
        ctx.restoreGState()

        // Clipped glyph gradient pass
        guard let grad = fontProvider.cachedGradient(colors: colors, locations: nil, colorSpace: colorSpace) else { return }
        let glyphPath = CGMutablePath()
        for run in (CTLineGetGlyphRuns(line) as? [CTRun]) ?? [] {
            let count = CTRunGetGlyphCount(run)
            guard count > 0 else { continue }
            let runAttrs = CTRunGetAttributes(run) as NSDictionary
            guard let fontRef = runAttrs[kCTFontAttributeName as String] else { continue }
            let runFont = fontRef as! CTFont
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
            for i in 0..<count {
                var t = CGAffineTransform(a: 1, b: 0, c: CGFloat(skew), d: -1, tx: x0 + positions[i].x, ty: baseline - positions[i].y)
                if let gp = CTFontCreatePathForGlyph(runFont, glyphs[i], &t) {
                    glyphPath.addPath(gp)
                }
            }
        }
        guard !glyphPath.isEmpty else { return }
        ctx.saveGState()
        ctx.addPath(glyphPath)
        ctx.clip()
        let start = horizontal ? CGPoint(x: x0, y: baseline) : CGPoint(x: x0, y: baseline - cap)
        let end = horizontal ? CGPoint(x: x0 + width, y: baseline) : CGPoint(x: x0, y: baseline)
        ctx.drawLinearGradient(grad, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
    }

    func drawImage(
        name: String,
        cx: Double,
        cy: Double,
        width: Double,
        height: Double,
        anchorX: Double,
        anchorY: Double,
        rotationDeg: Double,
        scaleX: Double,
        scaleY: Double,
        alpha: Double,
        additive: Bool
    ) {
        guard alpha > 0.004, width.isFinite, height.isFinite, width > 0.0, height > 0.0,
              let img = fontProvider.loadImage(named: name) else { return }
        // Only pre-scale static sprites with steady 1:1 local scale (allows ±1 mirror flips).
        // Never cache dynamic `__nav_map_backdrop` tiles (same name, changing tile contents) or
        // continuously breathing/scaling Live2D sprites (which would thrash the scaled cache).
        let isDynamicBackdrop = (name == "__nav_map_backdrop")
        let isSteadyUnitScale = scaleX.isFinite && scaleY.isFinite
            && abs(abs(scaleX) - 1.0) <= 1e-4
            && abs(abs(scaleY) - 1.0) <= 1e-4
        let scaled: (image: CGImage, scaled: Bool)
        if !isDynamicBackdrop && isSteadyUnitScale {
            let targetW = width * abs(scaleX) * ctmScaleX
            let targetH = height * abs(scaleY) * ctmScaleY
            if targetW.isFinite, targetH.isFinite, targetW > 0.0, targetH > 0.0 {
                scaled = fontProvider.cachedScaledImage(
                    name: name,
                    image: img,
                    targetWidthPx: Int(targetW.rounded()),
                    targetHeightPx: Int(targetH.rounded())
                )
            } else {
                scaled = (img, false)
            }
        } else {
            scaled = (img, false)
        }
        let drawImage = scaled.image
        ctx.saveGState()
        ctx.setAlpha(CGFloat(dClamp(alpha, 0.0, 1.0)))
        if additive {
            ctx.setBlendMode(.plusLighter)
        }
        // Keep anti-aliased interpolation on rotated sprites/maps (never nearest-neighbor `.none`),
        // and use fast bilinear `.low` on unrotated 1:1 pre-scaled bitmaps to avoid subpixel shimmer.
        if isDynamicBackdrop || !scaled.scaled {
            ctx.interpolationQuality = .high
        } else if abs(rotationDeg) > 1e-4 {
            ctx.interpolationQuality = .medium
        } else {
            ctx.interpolationQuality = .low
        }
        ctx.translateBy(x: CGFloat(cx), y: CGFloat(cy))
        if rotationDeg != 0.0 {
            ctx.rotate(by: CGFloat(rotationDeg * .pi / 180.0))
        }
        if scaleX != 1.0 || scaleY != 1.0 {
            ctx.scaleBy(x: CGFloat(scaleX), y: CGFloat(scaleY))
        }
        let x0 = -width * anchorX
        let y0 = -height * anchorY
        // Flip local Y inside the flipped top-left-origin CGContext so CGImage draws right-side-up
        ctx.translateBy(x: CGFloat(x0), y: CGFloat(y0 + height))
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(drawImage, in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        ctx.restoreGState()
    }

    // MARK: - Conversions

    private func cgColor(_ c: DashColor) -> CGColor {
        // Cached on the long-lived renderer: called hundreds of times per frame, previously
        // allocating a brand-new CGColor object on every single call.
        fontProvider.cachedCGColor(c, colorSpace: colorSpace)
    }

    private func cgRect(_ r: DashRect) -> CGRect {
        CGRect(x: r.x, y: r.y, width: r.width, height: r.height)
    }

    private func cgCap(_ cap: DashLineCap) -> CGLineCap {
        switch cap {
        case .butt: return .butt
        case .round: return .round
        case .square: return .square
        }
    }

    private func cgJoin(_ join: DashLineJoin) -> CGLineJoin {
        switch join {
        case .miter: return .miter
        case .round: return .round
        case .bevel: return .bevel
        }
    }

    private func safeCornerRadius(_ radius: Double, for rect: CGRect) -> CGFloat {
        let minDim = min(rect.width, rect.height)
        guard minDim > 0, radius > 0 else { return 0 }
        let clamped = min(CGFloat(radius), minDim * 0.5)
        // Strict CoreGraphics builds (macOS 14/15, iOS 16–18) assert `2 * r <= minDim`.
        return (clamped * 2.0 > minDim) ? max(0, clamped.nextDown) : clamped
    }

    private func cgPath(_ path: DashPath) -> CGPath {
        let out = CGMutablePath()
        for op in path.ops {
            switch op {
            case .moveTo(let x, let y):
                out.move(to: CGPoint(x: x, y: y))
            case .lineTo(let x, let y):
                out.addLine(to: CGPoint(x: x, y: y))
            case .quadTo(let cpx, let cpy, let x, let y):
                out.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: cpx, y: cpy))
            case .addRect(let rect):
                out.addRect(cgRect(rect))
            case .addRoundedRect(let rect, let radius):
                let r = cgRect(rect)
                guard r.width > 0, r.height > 0 else { continue }
                let cr = safeCornerRadius(radius, for: r)
                if cr > 0 {
                    out.addRoundedRect(in: r, cornerWidth: cr, cornerHeight: cr)
                } else {
                    out.addRect(r)
                }
            case .close:
                out.closeSubpath()
            }
        }
        return out
    }
}

// MARK: - Shared External Controller Temperature Badge

/// MiSport 与 MiSport Ultra 极核布局的顶部状态栏原本只画 `HH:mm`（MiSport 仅带温度、无图标）。
/// 热主题无法直接改布局，因此在极核全屏渲染完成后，先把右上角原“天气 + 时钟”区域恢复成
/// 同一份壁纸/遮罩背景，再用原主题的白色字体重排为单行：
/// `天气图标 20°C  12月29日 13:57`，并把天气整体左移，避免与日期时间重叠。
private func drawHotThemeDateOverlay(
    canvas: DashCanvas,
    screen: DashScreenProfile,
    snapshot: TelemetrySnapshot,
    installId: String,
    reactiveFX: ReactiveThemeState
) {
    let isUltra = installId == "hot.silencexsj.misport_ultra"
    let isMiSport = installId == "hot.zyfzsi.misport"
    guard isUltra || isMiSport, screen.isZeehoFullScreenViewport else { return }
    let parts = Calendar.current.dateComponents([.month, .day], from: snapshot.timestamp)
    guard let month = parts.month, let day = parts.day else { return }
    let dateTimeText = "\(month)月\(day)日 \(snapshotClockText(snapshot))"

    let width = screen.width
    let height = screen.height
    let u = width / 848.0
    let isNav = isNavigationSessionActive(snapshot.navigation)
    let anchorX: Double
    let headerY: Double
    let clockSize: Double

    if isNav {
        let geomScale = width / 848.0
        let heightScale = height / 480.0
        let edge = dClamp(width * 0.018, 10.0 * geomScale, 22.0 * geomScale)
        let stageW = width - edge * 2.0
        let navGap = dMax(10.0, 14.0 * geomScale)
        let navW = stageW * 0.655
        let rightX = edge + navW + navGap
        let rightW = dMax(110.0, (width - edge) - rightX)
        let navY = 6.0 * heightScale
        let navH = dMax(120.0, (height - 6.0 * heightScale) - navY)
        let headerH = dClamp(navH * 0.13, 30.0, 56.0 * geomScale)
        anchorX = rightX + rightW - 4.0
        headerY = navY + headerH * 0.45
        clockSize = dClamp(headerH * 0.44, 14.0, 24.0 * geomScale)
    } else if isMiSport {
        // MiSport 走全屏无框布局：顶部状态栏位于上边距下方，右侧时钟与温度在栏内居中。
        let edge = dClamp(width * 0.018, 10.0 * u, 22.0 * u)
        let stageX = edge
        let stageW = dMax(240.0, (width - edge) - stageX)
        let topBarY = dMax(4.0, height * 0.022)
        let topBarH = dClamp(height * 0.108, 36.0 * u, 58.0 * u)
        let sc = dMin(u, dMin(stageW / 780.0, topBarH / 46.0))
        anchorX = stageX + stageW
        headerY = topBarY + topBarH * 0.42 + 1.0 * sc
        clockSize = dMax(15.0, 21.5 * sc)
    } else {
        anchorX = width * 0.5 + 394.0 * u
        headerY = 0.046 * height
        clockSize = 20.0 * u
    }

    let weather = snapshot.weather
    let showWeather = !isNav
    let dateTimeSize = clockSize
    // 保持两个主题各自原有的天气/温度字号比例。
    let weatherSize = isUltra ? clockSize * 0.875 : clockSize * (19.5 / 21.5)
    let tempText: String
    if let temp = weather.temperatureC {
        tempText = "\(Int(temp.rounded()))°C"
    } else if weather.conditionText.isEmpty {
        tempText = "—°"
    } else {
        tempText = ""
    }

    let dateWidth = hotApproxTextWidth(dateTimeText, size: dateTimeSize)
    let tempWidth = hotApproxTextWidth(tempText, size: weatherSize)
    let iconSlotW = weatherSize * 1.22
    let weatherGroupW = iconSlotW + (tempText.isEmpty ? 0.0 : 2.0 + tempWidth)
    // 日期时间实际粗体宽度比估算值更宽；留出更明显的间隔，避免温度与日期贴在一起。
    let gap = dMax(18.0, 26.0 * u)
    let weatherRight = anchorX - dateWidth - gap
    let weatherLeft = weatherRight - weatherGroupW

    // 先恢复原天气/时钟所在的右上角背景，再按新布局重绘，避免留下旧文字残影。
    let oldClockWidth = clockSize * 3.2
    let restoreLeft = showWeather
        ? dMin(weatherLeft, anchorX - oldClockWidth) - 10.0
        : anchorX - oldClockWidth - 10.0
    let restoreRight = anchorX + 8.0
    let restoreTop = dMax(0.0, headerY - clockSize * 0.92 - 5.0)
    let restoreH = clockSize * 1.84 + 10.0
    redrawHotThemeBackdropRegion(
        canvas: canvas,
        screen: screen,
        snapshot: snapshot,
        reactiveFX: reactiveFX,
        region: DashRect(
            x: restoreLeft,
            y: restoreTop,
            width: restoreRight - restoreLeft,
            height: restoreH
        )
    )

    // 与原主题一致的白色粗体时钟：日期 + 时间同一行，右对齐在原时钟右边缘。
    canvas.drawText(
        text: dateTimeText,
        x: anchorX,
        y: headerY,
        size: dateTimeSize,
        weight: DashFontWeight.bold,
        color: rgba(255.0, 255.0, 255.0, 0.96),
        align: DashTextAlign.right,
        monoDigits: true
    )

    if showWeather {
        let iconColor: DashColor
        if !weather.hasData {
            iconColor = rgba(210.0, 222.0, 236.0, 0.72)
        } else if weather.conditionText.contains("晴") && !weather.conditionText.contains("多云") {
            iconColor = rgba(255.0, 229.0, 31.0, 0.95)
        } else {
            iconColor = rgba(164.0, 216.0, 255.0, 0.94)
        }
        let iconCenterX = weatherLeft + iconSlotW * 0.5
        canvas.save()
        canvas.translate(dx: iconCenterX, dy: headerY)
        canvas.scale(sx: weatherSize / 18.0, sy: weatherSize / 18.0)
        canvas.strokePath(
            path: hotWeatherIconPath(for: weather.conditionText),
            color: iconColor,
            lineWidth: 2.15,
            cap: DashLineCap.round,
            join: DashLineJoin.round
        )
        canvas.restore()
        if !tempText.isEmpty {
            canvas.drawText(
                text: tempText,
                x: weatherLeft + iconSlotW + 2.0,
                y: headerY,
                size: weatherSize,
                weight: DashFontWeight.bold,
                color: weather.hasData
                    ? rgba(255.0, 255.0, 255.0, 0.96)
                    : rgba(210.0, 222.0, 236.0, 0.75),
                align: DashTextAlign.left,
                monoDigits: true
            )
        }
    }
}

/// MiSport / MiSport Ultra 顶部中央状态：E/D/S 时把原 `READY` 替换为中文骑行模式。
/// 颜色沿用主题档位域：E 经济绿、D 舒适蓝、S 运动红；P/H/R 等特殊状态不在这里改写。
private func drawHotThemeRidingModeOverlay(
    canvas: DashCanvas,
    screen: DashScreenProfile,
    snapshot: TelemetrySnapshot,
    installId: String,
    reactiveFX: ReactiveThemeState
) {
    let isUltra = installId == "hot.silencexsj.misport_ultra"
    let isMiSport = installId == "hot.zyfzsi.misport"
    guard isUltra || isMiSport, screen.isZeehoFullScreenViewport else { return }
    guard !isNavigationSessionActive(snapshot.navigation) else { return }

    let gear = snapshot.vehicleGear.label.uppercased()
    let modeText: String
    let modeColor: DashColor
    switch gear {
    case "E":
        modeText = "经济"
        modeColor = rgba(52.0, 238.0, 142.0, 1.0)
    case "D":
        modeText = "舒适"
        modeColor = rgba(72.0, 168.0, 255.0, 1.0)
    case "S":
        modeText = "运动"
        modeColor = rgba(255.0, 78.0, 82.0, 1.0)
    default:
        return
    }

    let width = screen.width
    let height = screen.height
    let u = width / 848.0
    let edge = dClamp(width * 0.018, 10.0 * u, 22.0 * u)
    let stageX = edge
    let stageW = dMax(240.0, (width - edge) - stageX)
    let topBarY = dMax(4.0, height * 0.022)
    let topBarH = dClamp(height * 0.108, 36.0 * u, 58.0 * u)
    let sc = dMin(u, dMin(stageW / 780.0, topBarH / 46.0))
    let centerX = width * 0.5
    let centerY = topBarY + topBarH * 0.42 + 1.0 * sc
    let fontSize = dMax(14.5, 20.0 * sc)

    let restoreW = fontSize * 4.8
    let restoreH = fontSize * 1.85
    redrawHotThemeBackdropRegion(
        canvas: canvas,
        screen: screen,
        snapshot: snapshot,
        reactiveFX: reactiveFX,
        region: DashRect(
            x: centerX - restoreW * 0.5,
            y: centerY - fontSize * 0.92,
            width: restoreW,
            height: restoreH
        )
    )

    canvas.save()
    canvas.clipOutKeepouts()
    canvas.drawText(
        text: modeText,
        x: centerX,
        y: centerY,
        size: fontSize,
        weight: DashFontWeight.heavy,
        color: modeColor,
        align: DashTextAlign.center,
        monoDigits: false
    )
    canvas.restore()
}

/// 把指定区域恢复成极核主题的底图 / 壁纸 + 与 `drawThemeBackdrop` 相同的遮罩层。
private func redrawHotThemeBackdropRegion(
    canvas: DashCanvas,
    screen: DashScreenProfile,
    snapshot: TelemetrySnapshot,
    reactiveFX: ReactiveThemeState,
    region: DashRect
) {
    let fullRect = DashRect(x: 0.0, y: 0.0, width: screen.width, height: screen.height)
    canvas.save()
    canvas.clipRect(rect: region)
    if !canvas.hasCustomWallpaper {
        canvas.fillRect(rect: fullRect, color: rgba(0.0, 0.0, 0.0, 1.0))
        canvas.restore()
        return
    }

    canvas.drawCustomWallpaper(rect: fullRect)

    let wp = snapshot.wallpaper
    let dim = dClamp(wp.dimStrength, 0.0, 0.85)
    let veilScale = dClamp(dim / 0.38, 0.0, 1.0)
    let lumaBoost = dClamp((wp.imageLuminance - 0.35) / 0.65, 0.0, 1.0) * 0.18 * veilScale
    let rideAlpha = dClamp(dim + lumaBoost, 0.0, 0.88)
    let parkedAlpha = dClamp(rideAlpha - 0.20 * veilScale, 0.0, 0.72)
    let rideEase = wp.dynamicRidingVeil ? smoothstep(dClamp(reactiveFX.wallpaperRideMix, 0.0, 1.0)) : 1.0
    let baseAlpha = dLerp(parkedAlpha, rideAlpha, rideEase)

    if baseAlpha > 0.004 {
        canvas.fillRect(rect: fullRect, color: rgba(4.0, 6.0, 12.0, baseAlpha))
    }
    if veilScale > 0.01 {
        let topH = dMax(24.0, screen.height * 0.20)
        canvas.fillLinearGradient(
            rect: DashRect(x: 0.0, y: 0.0, width: screen.width, height: topH),
            x1: screen.width * 0.5, y1: 0.0,
            x2: screen.width * 0.5, y2: topH,
            colors: [
                rgba(2.0, 4.0, 10.0, (0.26 + 0.10 * rideEase) * veilScale),
                rgba(2.0, 4.0, 10.0, 0.0)
            ]
        )
        let botH = dMax(32.0, screen.height * 0.28)
        let botY = screen.height - botH
        canvas.fillLinearGradient(
            rect: DashRect(x: 0.0, y: botY, width: screen.width, height: botH),
            x1: screen.width * 0.5, y1: botY,
            x2: screen.width * 0.5, y2: screen.height,
            colors: [
                rgba(2.0, 4.0, 10.0, 0.0),
                rgba(2.0, 4.0, 10.0, (0.28 + 0.14 * rideEase) * veilScale)
            ]
        )
    }
    let centerVeil = (0.16 * rideEase + 0.08 * lumaBoost) * veilScale
    if centerVeil > 0.01 {
        let rad = dMax(screen.width, screen.height) * 0.48
        canvas.drawRadialGradient(
            cx: screen.width * 0.5,
            cy: screen.height * 0.48,
            radius: rad,
            colors: [
                rgba(4.0, 6.0, 12.0, centerVeil),
                rgba(4.0, 6.0, 12.0, centerVeil * 0.45),
                rgba(4.0, 6.0, 12.0, 0.0)
            ],
            locations: [0.0, 0.55, 1.0]
        )
    }
    canvas.restore()
}

/// 给右上角单行排版用的保守文本宽度估算（不依赖运行时字体测量）。
private func hotApproxTextWidth(_ text: String, size: Double) -> Double {
    var units = 0.0
    for scalar in text.unicodeScalars {
        let v = scalar.value
        if v >= 0x4E00 {
            units += 1.0
        } else if v >= 48 && v <= 57 {
            units += 0.62
        } else if v == 32 {
            units += 0.30
        } else if v == 58 || v == 46 || v == 47 || v == 45 {
            units += 0.32
        } else if v == 176 {
            units += 0.42
        } else if v == 67 {
            units += 0.68
        } else {
            units += 0.56
        }
    }
    return units * size
}

private func hotWeatherIconPath(for condition: String) -> DashPath {
    let kind: String
    if condition.contains("雷") {
        kind = "雷"
    } else if condition.contains("雪") || condition.contains("冰雹") || condition.contains("冰粒") {
        kind = "雪"
    } else if condition.contains("雨") {
        kind = "雨"
    } else if condition.contains("雾") || condition.contains("霾") || condition.contains("沙") || condition.contains("尘") {
        kind = "雾"
    } else if condition.contains("多云") || condition.contains("少云") || condition.contains("晴间云") {
        kind = "多云"
    } else if condition.contains("阴") || condition.contains("云") {
        kind = "阴"
    } else if condition.contains("晴") {
        kind = "晴"
    } else if condition.contains("风") || condition.contains("飓") || condition.contains("龙卷") {
        kind = "风"
    } else {
        kind = "气温"
    }
    return hotWeatherPath(kind)
}

private func hotWeatherPath(_ kind: String) -> DashPath {
    let p = DashPath()
    if kind == "晴" {
        p.addRoundedRect(DashRect(x: -4.3, y: -4.3, width: 8.6, height: 8.6), 4.3)
        for i in 0..<8 {
            let a = Double(i) * Double.pi / 4.0
            p.moveTo(7.4 * cos(a), 7.4 * sin(a))
            p.lineTo(10.0 * cos(a), 10.0 * sin(a))
        }
    } else if kind == "风" {
        p.moveTo(-9.5, -2.0)
        p.lineTo(2.0, -2.0)
        p.quadTo(11.0, -2.0, 7.0, -7.0)
        p.quadTo(4.0, -10.0, 2.0, -6.4)
        p.moveTo(-7.0, 2.5)
        p.lineTo(4.0, 2.5)
        p.quadTo(11.0, 2.5, 7.0, 7.0)
        p.quadTo(5.0, 9.0, 3.0, 7.0)
    } else if kind == "气温" {
        p.moveTo(-2.5, 1.5)
        p.lineTo(-2.5, -6.5)
        p.quadTo(-2.5, -11.0, 1.2, -9.0)
        p.quadTo(2.5, -8.2, 2.5, -6.5)
        p.lineTo(2.5, 1.5)
        p.quadTo(8.0, 9.5, 0.0, 9.5)
        p.quadTo(-8.0, 9.5, -2.5, 1.5)
        p.close()
        p.moveTo(0.0, -2.0)
        p.lineTo(0.0, 5.5)
    } else {
        let base = (kind == "阴" || kind == "多云") ? 5.5 : 1.5
        p.moveTo(-5.8, base)
        p.quadTo(-12.0, base - 0.2, -9.0, base - 5.0)
        p.quadTo(-7.8, base - 7.0, -5.2, base - 6.2)
        p.quadTo(-2.5, base - 13.8, 3.0, base - 10.0)
        p.quadTo(5.0, base - 8.6, 5.1, base - 6.3)
        p.quadTo(10.0, base - 6.5, 10.0, base - 2.8)
        p.quadTo(9.8, base, 6.1, base)
        p.close()
        if kind == "多云" {
            p.moveTo(1.6, -6.8)
            p.quadTo(6.0, -12.5, 9.5, -3.6)
            p.moveTo(5.2, -10.0)
            p.lineTo(5.2, -11.3)
            p.moveTo(9.1, -8.4)
            p.lineTo(10.2, -9.4)
        } else if kind == "雷" {
            p.moveTo(1.7, 3.2)
            p.lineTo(-2.5, 6.8)
            p.lineTo(1.1, 6.8)
            p.lineTo(-1.8, 10.2)
        } else if kind == "雪" {
            for i in 0..<3 {
                let a = Double.pi * (0.5 + Double(i) / 3.0)
                p.moveTo(-3.4 * cos(a), 7.0 - 3.4 * sin(a))
                p.lineTo(3.4 * cos(a), 7.0 + 3.4 * sin(a))
            }
        } else if kind == "雨" {
            for i in 0..<3 {
                let x = -4.5 + 5.0 * Double(i)
                p.moveTo(x, 4.5)
                p.lineTo(x - 2.0, 8.8)
            }
        } else if kind == "雾" {
            p.moveTo(-7.8, 5.0)
            p.lineTo(5.3, 5.0)
            p.moveTo(-4.7, 9.0)
            p.lineTo(8.3, 9.0)
        }
    }
    return p
}

/// MiSport / MiSport Ultra 极核全屏：不加胶囊，用主题原有的白色/灰色粗体文字直接显示控温。
/// Ultra 放在顶部状态栏正中空白处；MiSport 放在 READY 与天气之间（紧贴天气左侧）。
/// 导航模式下两者都放在右侧日期时间下方。
private func drawHotThemeControllerTempText(
    canvas: DashCanvas,
    s: TelemetrySnapshot,
    temp: Int,
    installId: String
) -> Bool {
    let isUltra = installId == "hot.silencexsj.misport_ultra"
    let isMiSport = installId == "hot.zyfzsi.misport"
    let sp = canvas.screen
    guard isUltra || isMiSport, sp.isZeehoFullScreenViewport else { return false }

    let text = "控温 \(temp)℃"
    let normalColor: DashColor = isMiSport
        ? rgba(248.0, 250.0, 252.0, 1.0)   // 与 MiSport 顶栏电量/公里数字一致
        : rgba(216.0, 228.0, 242.0, 0.90) // 与 MiSport Ultra 公里数字一致
    let color: DashColor
    if temp >= 55 {
        color = rgba(255.0, 84.0, 84.0, 0.95)
    } else if temp >= 40 {
        color = rgba(255.0, 176.0, 32.0, 0.95)
    } else {
        color = normalColor
    }

    let width = sp.width
    let height = sp.height
    let u = width / 848.0
    let isNav = isNavigationSessionActive(s.navigation)
    let anchorX: Double
    let headerY: Double
    let clockSize: Double
    var miSportTopBarScale = 1.0

    if isNav {
        let geomScale = width / 848.0
        let heightScale = height / 480.0
        let edge = dClamp(width * 0.018, 10.0 * geomScale, 22.0 * geomScale)
        let stageW = width - edge * 2.0
        let navGap = dMax(10.0, 14.0 * geomScale)
        let navW = stageW * 0.655
        let rightX = edge + navW + navGap
        let rightW = dMax(110.0, (width - edge) - rightX)
        let navY = 6.0 * heightScale
        let navH = dMax(120.0, (height - 6.0 * heightScale) - navY)
        let headerH = dClamp(navH * 0.13, 30.0, 56.0 * geomScale)
        anchorX = rightX + rightW - 4.0
        headerY = navY + headerH * 0.45
        clockSize = dClamp(headerH * 0.44, 14.0, 24.0 * geomScale)
    } else if isMiSport {
        let edge = dClamp(width * 0.018, 10.0 * u, 22.0 * u)
        let stageX = edge
        let stageW = dMax(240.0, (width - edge) - stageX)
        let topBarY = dMax(4.0, height * 0.022)
        let topBarH = dClamp(height * 0.108, 36.0 * u, 58.0 * u)
        let sc = dMin(u, dMin(stageW / 780.0, topBarH / 46.0))
        miSportTopBarScale = sc
        anchorX = stageX + stageW
        headerY = topBarY + topBarH * 0.42 + 1.0 * sc
        clockSize = dMax(15.0, 21.5 * sc)
    } else {
        anchorX = width * 0.5 + 394.0 * u
        headerY = 0.046 * height
        clockSize = 20.0 * u
    }

    canvas.save()
    canvas.clipOutKeepouts()
    if isNav {
        let size = dClamp(clockSize * 0.48, 12.0, 16.0)
        canvas.drawText(
            text: text,
            x: anchorX,
            y: headerY + clockSize * 0.80,
            size: size,
            weight: DashFontWeight.semibold,
            color: color,
            align: DashTextAlign.right,
            monoDigits: true
        )
    } else {
        // 巡航状态统一放在左上角；若左上角已有主题文字（如电池/航向），自动排到它右侧继续贴近左上区域。
        let size: Double
        if isUltra {
            size = dClamp(clockSize * 0.80, 15.0, 20.0)
        } else {
            // 与 MiSport 顶栏电量/公里数 primarySize 保持一致。
            size = dMax(14.5, 21.0 * miSportTopBarScale)
        }
        let leftStart: Double
        if isUltra {
            leftStart = width * 0.5 - 394.0 * u
        } else {
            leftStart = dClamp(width * 0.018, 10.0 * u, 22.0 * u)
        }
        let textW = hotApproxTextWidth(text, size: size) + 4.0
        var x = leftStart
        let limitX = width * 0.56
        let probeH = size * 1.5
        let probeY = headerY - probeH * 0.5
        let painted = canvas.paintedContentRects.sorted { $0.x < $1.x }
        for _ in 0..<4 {
            let probe = DashRect(x: x - 3.0, y: probeY, width: textW, height: probeH)
            var nextX = x
            for rect in painted {
                if rect.x > limitX { break }
                if overlapArea(probe, rect) > 0.0 {
                    nextX = dMax(nextX, rect.maxX + 8.0 * u)
                    break
                }
            }
            if nextX <= x + 0.1 { break }
            x = nextX
        }
        if x + textW <= width * 0.60 {
            canvas.drawText(
                text: text,
                x: x,
                y: headerY,
                size: size,
                weight: DashFontWeight.bold,
                color: color,
                align: DashTextAlign.left,
                monoDigits: true
            )
        } else {
            canvas.drawText(
                text: text,
                x: width * 0.5,
                y: headerY,
                size: size,
                weight: DashFontWeight.bold,
                color: color,
                align: DashTextAlign.center,
                monoDigits: true
            )
        }
    }
    canvas.restore()
    return true
}

/// MiSport / MiSport Ultra 的 APT 定速巡航状态：绿色矢量巡航表图标，
/// 锚定在中央大速度数字右上角。两套极核主题共用同一套位置与绘制，避免风格漂移。
private func drawHotThemeCruiseIcon(
    canvas: DashCanvas,
    s: TelemetrySnapshot,
    installId: String
) {
    guard s.cruiseControlActive else { return }
    let isUltra = installId == "hot.silencexsj.misport_ultra"
    let isMiSport = installId == "hot.zyfzsi.misport"
    let sp = canvas.screen
    guard isUltra || isMiSport, sp.isZeehoFullScreenViewport else { return }
    // 导航态速度区会移动到右侧信息面板；当前先只处理用户实车截图对应的巡航主界面。
    guard !isNavigationSessionActive(s.navigation) else { return }

    let width = sp.width
    let height = sp.height
    let speedDigits = max(1, dashboardSpeedText(s).count)
    // 一位数“0”时中心约在 W*0.59；速度位数增加时随数字右缘向右避让。
    let centerX = width * (0.565 + 0.026 * Double(min(speedDigits, 3)))
    let centerY = height * 0.268
    let side = dClamp(width * 0.043, 32.0, 48.0)
    let green = rgba(54.0, 232.0, 116.0, 0.98)

    canvas.save()
    canvas.clipOutKeepouts()
    canvas.setShadow(blur: 4.0, color: rgba(0.0, 0.0, 0.0, 0.58))
    canvas.translate(dx: centerX - side * 0.5, dy: centerY - side * 0.5)
    canvas.scale(sx: side / 64.0, sy: side / 64.0)

    let gaugeCX = 35.0
    let gaugeCY = 39.0
    let gaugeR = 17.5

    // 下方开口的 270° 速度表弧线。用折线采样，避免不同 Canvas 后端对圆弧方向解释不一致。
    let arc = DashPath()
    let arcSteps = 30
    for i in 0...arcSteps {
        let theta = (135.0 + 270.0 * Double(i) / Double(arcSteps)) * Double.pi / 180.0
        let x = gaugeCX + gaugeR * cos(theta)
        let y = gaugeCY + gaugeR * sin(theta)
        if i == 0 {
            arc.moveTo(x, y)
        } else {
            arc.lineTo(x, y)
        }
    }
    canvas.strokePath(
        path: arc,
        color: green,
        lineWidth: 4.4,
        cap: DashLineCap.round,
        join: DashLineJoin.round,
        dash: nil
    )

    // 刻度
    for degree in [180.0, 225.0, 270.0, 315.0, 360.0] {
        let theta = degree * Double.pi / 180.0
        let innerR = 9.2
        let outerR = 13.2
        canvas.drawLine(
            x1: gaugeCX + innerR * cos(theta),
            y1: gaugeCY + innerR * sin(theta),
            x2: gaugeCX + outerR * cos(theta),
            y2: gaugeCY + outerR * sin(theta),
            color: green,
            width: 3.5,
            cap: DashLineCap.round
        )
    }

    // 指针指向左上方，与巡航箭头形成标准 cruise 标识。
    let needleTheta = 225.0 * Double.pi / 180.0
    canvas.drawLine(
        x1: gaugeCX + 2.0 * cos(needleTheta),
        y1: gaugeCY + 2.0 * sin(needleTheta),
        x2: gaugeCX + 12.0 * cos(needleTheta),
        y2: gaugeCY + 12.0 * sin(needleTheta),
        color: green,
        width: 4.2,
        cap: DashLineCap.round
    )
    canvas.fillCircle(cx: gaugeCX, cy: gaugeCY, radius: 3.8, color: green)

    // 左上方斜向箭头（填充三角 + 圆头短杆）。
    canvas.drawLine(x1: 20.8, y1: 6.2, x2: 13.0, y2: 14.0, color: green, width: 4.2, cap: DashLineCap.round)
    let arrowHead = DashPath()
    arrowHead.moveTo(6.4, 19.6)
    arrowHead.lineTo(7.4, 9.4)
    arrowHead.lineTo(16.6, 18.6)
    arrowHead.close()
    canvas.fillPath(path: arrowHead, color: green)

    canvas.restore()
}

/// 外接控制器（APT NeoPolo A8 / 远驱）MOS 温度徽标。
///
/// 与雨情横幅同一层级画在所有主题之上，因此 24 个主题、4 种屏幕尺寸都自动生效，
/// 不需要改任何主题文件；只在快照带 `controllerTempC` 时出现（即外接控制器已连上并回包），
/// 其余情况一个像素都不画。
///
/// 摆放不再写死右下角：优先贴着底部信息带，但会避开主题已经画上屏的文字/卡片，
/// 逐个候选位置打分（文字压盖面积 + 硬件禁绘区 + 越界），取分最低的一处；
/// 底部整条都被占满时自动往上抬一行，所以任何主题都不会压到读数。
private func drawControllerTempBadge(
    canvas: DashCanvas,
    s: TelemetrySnapshot,
    skipForNativeTempDisplay: Bool,
    hotThemeInstallId: String? = nil
) {
    guard let temp = s.controllerTempC else { return }
    // 主题已经把温度做进自带的底部状态行（如 MotoSport 的「控温」格）时不再叠加浮层。
    if skipForNativeTempDisplay { return }
    if let hotId = hotThemeInstallId,
       drawHotThemeControllerTempText(canvas: canvas, s: s, temp: temp, installId: hotId) {
        return
    }
    let sp = canvas.screen
    let h = dClamp(sp.height * 0.062, 20.0, 34.0)
    let text = "控温 \(temp)℃"
    let w = dClamp(h * (1.6 + Double(strLen(text)) * 0.44), h * 3.6, sp.width * 0.32)
    let rect = bestBadgeRect(
        canvas: canvas,
        screen: sp,
        width: w,
        height: h
    )
    let accent = temp >= 55
        ? rgba(255.0, 84.0, 84.0)
        : (temp >= 40 ? rgba(255.0, 176.0, 32.0) : rgba(120.0, 205.0, 255.0))

    canvas.save()
    canvas.clipOutKeepouts()
    canvas.drawPill(
        rect: rect,
        fill: rgba(8.0, 12.0, 22.0, 0.82),
        stroke: withAlpha(accent, 0.9),
        radius: h * 0.5
    )
    canvas.drawText(
        text: text,
        x: rect.x + rect.width * 0.5,
        y: rect.y + rect.height * 0.5,
        size: dClamp(h * 0.52, 11.0, 18.0),
        weight: DashFontWeight.semibold,
        color: accent,
        align: DashTextAlign.center
    )
    canvas.restore()
}

/// 在屏幕安全区内为一枚徽标找最不碍事的位置。
///
/// 候选顺序体现偏好：右下 → 左下 → 右上一行 → 左上一行 → 底部居中 → 再高一档；
/// 打分只惩罚三类问题：压到主题文字/卡片、落进硬件禁绘区、越出安全区。
private func bestBadgeRect(
    canvas: DashCanvas,
    screen sp: DashScreenProfile,
    width: Double,
    height: Double
) -> DashRect {
    let margin = 8.0
    let gap = 6.0
    let leftLimit = sp.leftInset + margin
    let rightLimit = sp.width - sp.rightInset - margin
    let topLimit = sp.topInset + margin
    let bottomLimit = sp.height - sp.bottomInset - margin

    let candidates: [DashRect] = [
        DashRect(x: rightLimit - width, y: bottomLimit - height, width: width, height: height),
        DashRect(x: leftLimit, y: bottomLimit - height, width: width, height: height),
        DashRect(x: rightLimit - width, y: bottomLimit - height * 2.0 - gap, width: width, height: height),
        DashRect(x: leftLimit, y: bottomLimit - height * 2.0 - gap, width: width, height: height),
        DashRect(x: (sp.width - width) * 0.5, y: bottomLimit - height, width: width, height: height),
        DashRect(x: rightLimit - width, y: bottomLimit - height * 3.0 - gap * 2.0, width: width, height: height)
    ]

    let painted = canvas.paintedContentRects
    let keepouts: [DashRect] = (sp.floatingKeepout.map { [$0] } ?? []) + sp.extraKeepouts

    var best: DashRect?
    var bestCost = Double.greatestFiniteMagnitude
    // 徽标始终待在下半屏的状态带里，避免为了避让被顶到画面中央。
    let lowestAllowedY = sp.height * 0.45
    for candidate in candidates {
        let insideBounds =
            candidate.x >= leftLimit - 0.5 &&
            candidate.maxX <= rightLimit + 0.5 &&
            candidate.y >= topLimit - 0.5 &&
            candidate.maxY <= bottomLimit + 0.5
        guard insideBounds, candidate.minY >= lowestAllowedY else { continue }

        var cost = 0.0
        for blocked in painted {
            cost += overlapArea(candidate.insetBy(dx: -3.0, dy: -3.0), blocked)
        }
        for keepout in keepouts {
            let overlap = overlapArea(candidate, keepout)
            if overlap > 0 { cost += overlap * 60.0 + 5000.0 }
        }
        // 同分时偏好在下方：每往上抬一档轻微加价。
        cost += (bottomLimit - candidate.maxY) * 1.5

        if cost < bestCost {
            bestCost = cost
            best = candidate
        }
    }

    // 所有候选都越界（极小屏）时退回右下角，至少保证可见。
    return best ?? DashRect(
        x: dMax(leftLimit, rightLimit - width),
        y: dMax(topLimit, bottomLimit - height),
        width: width,
        height: height
    )
}

private func overlapArea(_ a: DashRect, _ b: DashRect) -> Double {
    let w = min(a.maxX, b.maxX) - max(a.minX, b.minX)
    let h = min(a.maxY, b.maxY) - max(a.minY, b.minY)
    guard w > 0, h > 0 else { return 0 }
    return w * h
}

extension TelemetrySnapshot {
    // Apply the cap to the render input only, including custom themes and the fallback HUD.
    func withDashboardSpeedLimit() -> Self {
        guard maxScaleKmh == 25 else { return self }
        var snapshot = self
        snapshot.speedKmh = min(speedKmh, maxScaleKmh)
        snapshot.maxSpeedKmh = min(maxSpeedKmh, maxScaleKmh)
        snapshot.avgSpeedKmh = min(avgSpeedKmh, maxScaleKmh)
        if speedHistory.contains(where: { $0 > maxScaleKmh }) {
            snapshot.speedHistory = speedHistory.map { min($0, maxScaleKmh) }
        }
        return snapshot
    }
}
