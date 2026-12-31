// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

private struct LyricLCG {
    var state: UInt32
    mutating func next() -> Double {
        state = state &* 1664525 &+ 1013904223
        return Double(state) / 4294967296.0
    }
}

private struct LyricStarParticle {
    let x: Double
    let y: Double
    let r: Double
    let a: Double
    let phase: Double
    let speed: Double
}

private struct LyricAuroraCurve {
    let base: Double
    let amp: Double
    let freq: Double
    let phase: Double
    let slope: Double
    let drift: Double
    let width: Double
    let thick: Double
    let rise: Double
}

private struct LyricAuroraParticle {
    let x0: Double
    let speed: Double
    let curve: Int
    let offset: Double
    let phase: Double
    let twinkle: Double
    let r: Double
    let alpha: Double
}

private struct LyricPalette {
    let c0: DashColor
    let c1: DashColor
    let c2: DashColor
    let c3: DashColor
}

private let lyricDesignStars: [LyricStarParticle] = {
    var rng = LyricLCG(state: 20261231)
    var list: [LyricStarParticle] = []
    for _ in 0..<140 {
        let x = rng.next()
        let y = rng.next()
        let r = 0.6 + rng.next() * 1.65
        let a = 0.22 + rng.next() * 0.62
        let phase = rng.next() * Double.pi * 2.0
        let speed = 0.25 + rng.next() * 1.15
        list.append(LyricStarParticle(x: x, y: y, r: r, a: a, phase: phase, speed: speed))
    }
    return list
}()

private let lyricAuroraCurves: [LyricAuroraCurve] = [
    LyricAuroraCurve(base: 0.930, amp: 0.095, freq: 0.58, phase: -2.05, slope: -0.008, drift: 0.22, width: 1.00, thick: 18.0, rise: 0.0),
    LyricAuroraCurve(base: 0.968, amp: 0.058, freq: 0.82, phase: 0.75, slope: 0.020, drift: -0.17, width: 0.86, thick: 12.5, rise: 0.0),
    LyricAuroraCurve(base: 0.912, amp: 0.038, freq: 1.00, phase: 2.20, slope: 0.012, drift: 0.27, width: 0.62, thick: 7.5, rise: 0.0),
    LyricAuroraCurve(base: 0.988, amp: 0.032, freq: 0.48, phase: 0.30, slope: -0.004, drift: 0.14, width: 0.55, thick: 6.0, rise: 0.0),
    LyricAuroraCurve(base: 0.972, amp: 0.030, freq: 0.72, phase: 2.35, slope: 0.0, drift: -0.19, width: 0.88, thick: 11.0, rise: 0.088)
]

private let lyricAuroraParticles: [LyricAuroraParticle] = {
    var rng = LyricLCG(state: 884422)
    var list: [LyricAuroraParticle] = []
    for _ in 0..<32 {
        let x0 = rng.next()
        let speed = 0.030 + rng.next() * 0.060
        let curve = Int(rng.next() * 5.0)
        let offset = (rng.next() - 0.5) * 26.0
        let phase = rng.next() * Double.pi * 2.0
        let twinkle = 1.2 + rng.next() * 2.4
        let r = 1.0 + rng.next() * 1.4
        let alpha = 0.28 + rng.next() * 0.40
        list.append(LyricAuroraParticle(x0: x0, speed: speed, curve: curve, offset: offset, phase: phase, twinkle: twinkle, r: r, alpha: alpha))
    }
    return list
}()

private struct LyricToken {
    var text: String
    let space: Bool
    let idx: Int
    let width: Double
}

private struct LyricLineLayout {
    let rows: [[LyricToken]]
    let total: Int
    let overflow: Bool
}

extension DashboardRenderer {
    /// 全屏歌词仪表：与 `CarDash-仪表模拟器.html` 的黑胶唱片设计稿保持一致。
    func drawLyricDashboard(canvas: DashCanvas, snapshot: TelemetrySnapshot, state: LyricDashboardState) {
        let W = canvas.screen.width
        let H = canvas.screen.height
        let fs = max(0.72, H / 600.0)
        let white = lc(255, 255, 255)
        let cyan = lc(54, 174, 255)
        let softWhite = lc(228, 238, 255, 0.72)
        let dimWhite = lc(205, 222, 246, 0.42)

        canvas.save()
        let timeSec = Date().timeIntervalSinceReferenceDate

        // 1. 星空、星轨、底部流光背景
        drawLyricDesignBackground(canvas: canvas, W: W, H: H, fs: fs, timeSec: timeSec)

        // 2. 顶栏：仅右上角天气图标 + 温度 + M月D日 HH:mm
        let cal = Calendar.current
        let comps = cal.dateComponents([.month, .day, .hour, .minute], from: snapshot.timestamp)
        let timeText = String(format: "%02d:%02d", comps.hour ?? 0, comps.minute ?? 0)
        let dateText = "\(comps.month ?? 1)月\(comps.day ?? 1)日"
        let dateTimeText = "\(dateText) \(timeText)"
        let topY = H * 0.062
        let rightEdge = W * 0.965
        let dtSize = 22 * fs
        let dtW = lyricEstimatedWidth(dateTimeText, fontSize: dtSize)
        let dtX = rightEdge - dtW
        drawLyricText(canvas, dateTimeText, x: rightEdge, y: topY, size: dtSize, weight: .semibold, color: white, align: .right, glow: cyan.withAlpha(0.18))

        let tempText: String
        if let t = snapshot.weather.temperatureC {
            tempText = String(format: "%.0f°C", t)
        } else {
            tempText = "--°C"
        }
        let wtSize = 23 * fs
        let wtW = lyricEstimatedWidth(tempText, fontSize: wtSize)
        let wtX = dtX - 18 * fs - wtW
        drawLyricText(canvas, tempText, x: wtX, y: topY, size: wtSize, weight: .semibold, color: white, align: .left, glow: cyan.withAlpha(0.18))
        let iconSize = 24 * fs
        drawLyricWeatherCloud(canvas: canvas, cx: wtX - 8 * fs - iconSize * 0.5, cy: topY, size: iconSize)

        // 3. 黑胶唱片机 + 唱臂 + 功率
        drawLyricDesignGauge(canvas: canvas, W: W, H: H, fs: fs, snapshot: snapshot, state: state)

        // 4. 中央歌词舞台
        let stageX = W * 0.315
        let stageW = W * 0.62
        let stageCenterX = W * 0.64
        let stageCenterY = H * 0.40
        if state.lines.isEmpty {
            let message = state.statusText.isEmpty ? "在音乐页搜索并播放 QQ 音乐" : state.statusText
            let wrapped = lyricWrap(message, maxWidth: stageW * 0.90, fontSize: 34 * fs, maxLines: 3)
            let lineGap = 46 * fs
            let total = Double(max(1, wrapped.count) - 1) * lineGap
            canvas.save()
            canvas.setFontDesign(design: .lyricKai)
            for (idx, line) in wrapped.enumerated() {
                let y = stageCenterY - total * 0.5 + Double(idx) * lineGap
                drawLyricText(canvas, line, x: stageCenterX, y: y, size: 34 * fs, weight: .semibold, color: white.withAlpha(0.78), align: .center, glow: cyan.withAlpha(0.18))
            }
            if !state.trackTitle.isEmpty {
                drawLyricText(canvas, state.trackTitle, x: stageCenterX, y: stageCenterY + 108 * fs, size: 24 * fs, weight: .semibold, color: cyan.withAlpha(0.9), align: .center)
            }
            canvas.restore()
        } else {
            drawLyricDesignStage(canvas: canvas, W: W, H: H, fs: fs, state: state)
        }

        // 5. 左下歌曲信息
        let infoX = W * 0.038
        let badgeY = H * 0.735
        let qqIconSize = 30 * fs
        if state.trackTitle.isEmpty {
            drawLyricQQMusicIcon(canvas: canvas, x: infoX + qqIconSize * 0.1, y: badgeY, size: qqIconSize, alpha: 0.38)
            drawLyricText(canvas, "QQ 音乐未播放", x: infoX + qqIconSize * 0.85, y: badgeY, size: 25 * fs, weight: .bold, color: white.withAlpha(0.75), align: .left)
            drawLyricText(canvas, "在音乐页搜索歌曲并播放", x: infoX, y: H * 0.815, size: 17 * fs, weight: .medium, color: dimWhite, align: .left)
        } else {
            drawLyricQQMusicIcon(canvas: canvas, x: infoX + qqIconSize * 0.1, y: badgeY, size: qqIconSize, alpha: 1.0)
            drawLyricText(canvas, "QQ音乐", x: infoX + qqIconSize * 0.85, y: badgeY, size: 21 * fs, weight: .semibold, color: white, align: .left)
            if !state.isPlaying {
                let pauseX = infoX + qqIconSize * 0.85 + 78 * fs
                let pauseRect = DashRect(x: pauseX, y: badgeY - 12 * fs, width: 54 * fs, height: 24 * fs)
                canvas.drawPill(rect: pauseRect, fill: white.withAlpha(0.10), stroke: white.withAlpha(0.24), radius: 12 * fs)
                drawLyricText(canvas, "已暂停", x: pauseX + 27 * fs, y: badgeY, size: 11.5 * fs, weight: .semibold, color: softWhite, align: .center)
            }
            let title = lyricSingleLine(state.trackTitle, maxWidth: W * 0.32, fontSize: 34 * fs)
            drawLyricText(canvas, title, x: infoX, y: H * 0.805, size: 34 * fs, weight: .bold, color: white, align: .left, glow: cyan.withAlpha(0.24))
            let subtitleParts = [state.artist, state.album].filter { !$0.isEmpty }
            let subtitle = lyricSingleLine(subtitleParts.joined(separator: " · "), maxWidth: W * 0.32, fontSize: 17 * fs)
            drawLyricText(canvas, subtitle, x: infoX, y: H * 0.878, size: 17 * fs, weight: .medium, color: white.withAlpha(0.78), align: .left)
        }

        // 5.5 左下底栏：电量 + 分段电池格 + 续航 + 控温
        drawLyricLeftFooter(canvas: canvas, W: W, H: H, fs: fs, snapshot: snapshot)

        // 6. 右下：主速度 + 档位 + 极速 / 当次里程 / 行驶时长
        drawLyricRightCluster(canvas: canvas, W: W, H: H, fs: fs, snapshot: snapshot)

        canvas.restore()
    }

    // MARK: - Background

    private func drawLyricDesignBackground(canvas: DashCanvas, W: Double, H: Double, fs: Double, timeSec: Double) {
        // 静态渐变、几何线和轨道只栅格化一次；慢速星点/极光按 10FPS 量化并以 0.75 倍分辨率缓存。
        // 歌词、唱片、唱臂和底栏仍按原生分辨率绘制，避免为了性能牺牲文字清晰度。
        let backingPixelW = max(2, canvas.screen.backingPixelWidth)
        let backingPixelH = max(2, canvas.screen.backingPixelHeight)
        let logicalScaleX = Double(backingPixelW) / max(1.0, W)
        let logicalScaleY = Double(backingPixelH) / max(1.0, H)
        let sizeToken = "\(Int(W.rounded()))x\(Int(H.rounded()))-\(backingPixelW)x\(backingPixelH)"

        let staticKey = "lyric-bg-static-v1-\(sizeToken)"
        let staticCached = renderLyricGeneratedLayer(
            named: staticKey,
            screen: canvas.screen,
            pixelWidth: backingPixelW,
            pixelHeight: backingPixelH,
            scaleX: logicalScaleX,
            scaleY: logicalScaleY
        ) { layer in
            drawLyricStaticBackgroundContent(canvas: layer, W: W, H: H, fs: fs)
        } != nil

        if staticCached {
            canvas.drawImage(
                name: staticKey,
                cx: W * 0.5,
                cy: H * 0.5,
                width: W,
                height: H,
                anchorX: 0.5,
                anchorY: 0.5,
                rotationDeg: 0.0,
                scaleX: 1.0,
                scaleY: 1.0,
                alpha: 1.0,
                additive: false
            )
        } else {
            drawLyricStaticBackgroundContent(canvas: canvas, W: W, H: H, fs: fs)
        }

        let ambientRasterScale = 0.75
        let ambientPixelW = max(2, Int((Double(backingPixelW) * ambientRasterScale).rounded()))
        let ambientPixelH = max(2, Int((Double(backingPixelH) * ambientRasterScale).rounded()))
        let animationBucket = Int((timeSec * 10.0).rounded())
        let ambientKey = "lyric-bg-ambient-v2-\(Int(W.rounded()))x\(Int(H.rounded()))-\(ambientPixelW)x\(ambientPixelH)-\(animationBucket)"

        let ambientCached = renderLyricAmbientLayer(
            named: ambientKey,
            screen: canvas.screen,
            pixelWidth: ambientPixelW,
            pixelHeight: ambientPixelH,
            scaleX: logicalScaleX * ambientRasterScale,
            scaleY: logicalScaleY * ambientRasterScale
        ) { layer in
            drawLyricAnimatedBackgroundContent(canvas: layer, W: W, H: H, fs: fs, timeSec: timeSec)
        } != nil

        if ambientCached {
            canvas.drawImage(
                name: ambientKey,
                cx: W * 0.5,
                cy: H * 0.5,
                width: W,
                height: H,
                anchorX: 0.5,
                anchorY: 0.5,
                rotationDeg: 0.0,
                scaleX: 1.0,
                scaleY: 1.0,
                alpha: 1.0,
                additive: false
            )
        } else {
            drawLyricAnimatedBackgroundContent(canvas: canvas, W: W, H: H, fs: fs, timeSec: timeSec)
        }
    }

    private func drawLyricStaticBackgroundContent(canvas: DashCanvas, W: Double, H: Double, fs: Double) {
        canvas.fillLinearGradient(
            rect: DashRect(x: 0, y: 0, width: W, height: H),
            x1: 0, y1: 0, x2: W, y2: H,
            colors: [lc(2, 10, 30), lc(4, 22, 58), lc(2, 10, 32)],
            locations: [0.0, 0.46, 1.0]
        )
        canvas.drawRadialGlow(cx: W * 0.01, cy: H * 0.46, radius: H * 0.74, innerColor: lc(26, 108, 255, 0.48), outerColor: lc(26, 108, 255, 0))
        canvas.drawRadialGlow(cx: W * 0.18, cy: H * 0.40, radius: H * 0.56, innerColor: lc(42, 142, 255, 0.24), outerColor: lc(42, 142, 255, 0))
        canvas.drawRadialGlow(cx: W * 0.82, cy: H * 0.06, radius: H * 0.58, innerColor: lc(54, 186, 255, 0.22), outerColor: lc(54, 186, 255, 0))
        canvas.drawRadialGlow(cx: W * 0.55, cy: H * 0.90, radius: H * 0.54, innerColor: lc(32, 120, 255, 0.28), outerColor: lc(32, 120, 255, 0))
        canvas.drawRadialGlow(cx: W * 0.64, cy: H * 0.38, radius: H * 0.42, innerColor: lc(36, 118, 255, 0.12), outerColor: lc(36, 118, 255, 0))
        canvas.drawRadialGlow(cx: W * 0.93, cy: H * 0.42, radius: H * 0.52, innerColor: lc(28, 148, 220, 0.22), outerColor: lc(28, 148, 220, 0))
        canvas.drawRadialGlow(cx: W * 0.88, cy: H * 0.92, radius: H * 0.34, innerColor: lc(44, 180, 240, 0.26), outerColor: lc(44, 180, 240, 0))

        // 斜向星云柔光带
        canvas.save()
        canvas.translate(dx: W * 0.60, dy: H * 0.46)
        canvas.rotate(angle: -0.36)
        let bands: [(Double, Double, DashColor, DashColor)] = [
            (-H * 0.30, H * 0.26, lc(24, 100, 255, 0.075), lc(30, 146, 232, 0.060)),
            (-H * 0.02, H * 0.22, lc(28, 124, 255, 0.045), lc(40, 172, 236, 0.050)),
            (H * 0.24, H * 0.28, lc(26, 118, 255, 0.065), lc(34, 166, 232, 0.045))
        ]
        for band in bands {
            canvas.fillLinearGradient(
                rect: DashRect(x: -W * 0.72, y: band.0 - band.1, width: W * 1.44, height: band.1 * 2),
                x1: 0, y1: band.0 - band.1, x2: 0, y2: band.0 + band.1,
                colors: [band.2.withAlpha(0), band.2, band.3, band.3.withAlpha(0)],
                locations: [0.0, 0.34, 0.66, 1.0]
            )
        }
        canvas.restore()

        // 极淡的几何斜线与星轨
        for i in 0..<8 {
            let x0 = W * (-0.12 + Double(i) * 0.16)
            canvas.drawLine(x1: x0, y1: 0, x2: x0 + W * 0.55, y2: H, color: lc(105, 165, 255, 0.045), width: 1.0, cap: .butt)
        }
        for i in 0..<5 {
            let y0 = H * (0.08 + Double(i) * 0.20)
            canvas.drawLine(x1: 0, y1: y0, x2: W, y2: y0 + H * 0.18, color: lc(105, 165, 255, 0.032), width: 1.0, cap: .butt)
        }

        // 歌词后方的大椭圆轨道与环绕光弧
        canvas.save()
        canvas.translate(dx: W * 0.61, dy: H * 0.38)
        canvas.rotate(angle: -0.24)
        canvas.strokePath(path: ellipsePath(cx: 0, cy: 0, rx: W * 0.30, ry: H * 0.205), color: lc(82, 168, 255, 0.11), lineWidth: 1.4 * fs, cap: .butt, join: .miter, dash: nil)
        canvas.strokePath(path: ellipsePath(cx: W * 0.05, cy: H * 0.02, rx: W * 0.34, ry: H * 0.17), color: lc(82, 168, 255, 0.065), lineWidth: 1.0 * fs, cap: .butt, join: .miter, dash: nil)

        canvas.save()
        canvas.setShadow(blur: 14 * fs, color: lc(66, 184, 255, 0.9))
        let arc1 = ellipseArcPath(cx: 0, cy: 0, rx: W * 0.25, ry: H * 0.19, start: -1.05, end: 0.72, segments: 44)
        canvas.strokePath(path: arc1, color: lc(112, 206, 255, 0.62), lineWidth: 2.1 * fs, cap: .round, join: .round, dash: nil)
        let arc1Bright = ellipseArcPath(cx: 0, cy: 0, rx: W * 0.25, ry: H * 0.19, start: -0.48, end: 0.22, segments: 18)
        canvas.strokePath(path: arc1Bright, color: lc(205, 242, 255, 0.72), lineWidth: 2.1 * fs, cap: .round, join: .round, dash: nil)
        canvas.restore()
        let arc2 = ellipseArcPath(cx: 0, cy: 0, rx: W * 0.262, ry: H * 0.202, start: 2.30, end: 4.35, segments: 36)
        canvas.strokePath(path: arc2, color: lc(92, 196, 255, 0.27), lineWidth: 1.4 * fs, cap: .round, join: .round, dash: nil)
        canvas.restore()

    }

    private func drawLyricAnimatedBackgroundContent(canvas: DashCanvas, W: Double, H: Double, fs: Double, timeSec: Double) {
        // 星点
        for s in lyricDesignStars {
            let twinkle = 0.68 + 0.32 * sin(timeSec * s.speed + s.phase)
            let alpha = s.a * twinkle
            let sx = s.x * W
            let sy = s.y * H
            canvas.fillCircle(cx: sx, cy: sy, radius: s.r * fs, color: lc(168, 212, 255, alpha))
            if s.r > 1.35 && alpha > 0.28 {
                let len = (3.2 + s.r * 2.2) * fs
                let starColor = lc(190, 228, 255, alpha * 0.55)
                let w = max(0.6, s.r * 0.5 * fs)
                canvas.drawLine(x1: sx - len, y1: sy, x2: sx + len, y2: sy, color: starColor, width: w, cap: .round)
                canvas.drawLine(x1: sx, y1: sy - len, x2: sx, y2: sy + len, color: starColor, width: w, cap: .round)
            }
        }

        drawLyricAuroraBand(canvas: canvas, W: W, H: H, fs: fs, timeSec: timeSec)
        canvas.drawRadialGlow(cx: W * 0.12, cy: H * 0.92, radius: H * 0.26, innerColor: lc(28, 118, 255, 0.16), outerColor: lc(28, 118, 255, 0))
    }

    private func lyricWaveY(xn: Double, curve c: LyricAuroraCurve, H: Double, fs: Double, t: Double, offset: Double) -> Double {
        let clamped = min(1.05, max(-0.05, xn))
        let env = 0.35 + 0.65 * pow(sin(Double.pi * min(1.0, max(0.0, clamped))), 0.7)
        let main = H * c.amp * env * sin(clamped * Double.pi * 2.0 * c.freq + t * c.drift + c.phase)
        let second = H * c.amp * 0.28 * env * sin(clamped * Double.pi * 2.0 * c.freq * 1.85 - t * c.drift * 1.25 + c.phase * 1.4)
        let slope = H * c.slope * (clamped - 0.5)
        let rise = H * c.rise * pow(max(0.0, (clamped - 0.52) / 0.48), 1.8)
        return H * c.base + main + second + slope - rise + offset
    }

    private func lyricBandWidth(xn: Double, curve c: LyricAuroraCurve, fs: Double, t: Double, scale: Double) -> Double {
        c.thick * fs * scale * (0.35 + 0.65 * (0.5 + 0.5 * sin(xn * 6.1 - t * 0.32 + c.phase)))
    }

    private func lyricCurvePath(curve c: LyricAuroraCurve, offset: Double, W: Double, H: Double, fs: Double, t: Double, xStart: Double = -0.03, xEnd: Double = 1.03) -> DashPath {
        let steps = 48
        let path = DashPath()
        for i in 0...steps {
            let xn = xStart + (Double(i) / Double(steps)) * (xEnd - xStart)
            let off = offset + sin(xn * 6.5 + t * 0.6 + c.phase) * 0.8 * fs
            let y = lyricWaveY(xn: xn, curve: c, H: H, fs: fs, t: t, offset: off)
            if i == 0 { path.moveTo(xn * W, y) } else { path.lineTo(xn * W, y) }
        }
        return path
    }

    private func lyricBandPath(curve c: LyricAuroraCurve, scale: Double, W: Double, H: Double, fs: Double, t: Double) -> DashPath {
        let steps = 48
        let xStart = -0.03
        let xEnd = 1.03
        let path = DashPath()
        for i in 0...steps {
            let xn = xStart + (Double(i) / Double(steps)) * (xEnd - xStart)
            let off = lyricBandWidth(xn: xn, curve: c, fs: fs, t: t, scale: scale)
            let y = lyricWaveY(xn: xn, curve: c, H: H, fs: fs, t: t, offset: off)
            if i == 0 { path.moveTo(xn * W, y) } else { path.lineTo(xn * W, y) }
        }
        for i in stride(from: steps, through: 0, by: -1) {
            let xn = xStart + (Double(i) / Double(steps)) * (xEnd - xStart)
            let off = -lyricBandWidth(xn: xn, curve: c, fs: fs, t: t, scale: scale)
            let y = lyricWaveY(xn: xn, curve: c, H: H, fs: fs, t: t, offset: off)
            path.lineTo(xn * W, y)
        }
        path.close()
        return path
    }

    private func lyricRibbonGradientColors(hot: Double, strength: Double = 1.0) -> ([DashColor], [Double]) {
        let colors = [
            lc(22, 86, 255, 0),
            lc(26, 102, 255, min(1.0, 0.16 * strength)),
            lc(36, 132, 255, min(1.0, 0.48 * strength)),
            lc(214, 247, 255, min(1.0, 1.0 * strength)),
            lc(58, 170, 255, min(1.0, 0.50 * strength)),
            lc(28, 100, 255, min(1.0, 0.14 * strength)),
            lc(20, 72, 255, 0)
        ]
        let locs = [0.0, 0.09, max(0.18, hot - 0.24), hot, min(0.86, hot + 0.14), 0.92, 1.0]
        return (colors, locs)
    }

    private func drawLyricAuroraBand(canvas: DashCanvas, W: Double, H: Double, fs: Double, timeSec: Double) {
        canvas.save()
        canvas.setAdditiveBlend()

        let glowX = W * (0.58 + 0.03 * sin(timeSec * 0.30))
        let glowY = H * 0.90
        canvas.drawRadialGradient(
            cx: glowX, cy: glowY, radius: W * 0.42,
            colors: [lc(54, 158, 255, 0.34), lc(30, 112, 255, 0.15), lc(18, 72, 255, 0)],
            locations: [0.0, 0.42, 1.0]
        )

        let hotPulse = 0.82 + 0.18 * sin(timeSec * 0.8)
        canvas.drawRadialGlow(
            cx: W * 0.86, cy: H * 0.90,
            radius: H * (0.17 + 0.012 * sin(timeSec * 0.5)),
            innerColor: lc(164, 234, 255, 0.30 * hotPulse),
            outerColor: lc(70, 186, 255, 0)
        )

        let layers: [(Double, Double)] = [(2.8, 0.045), (2.0, 0.070), (1.35, 0.098), (0.88, 0.115)]
        for (ci, c) in lyricAuroraCurves.enumerated() {
            let hot = 0.56 + 0.10 * sin(timeSec * 0.32 + Double(ci) * 1.2)
            let (colors, locs) = lyricRibbonGradientColors(hot: hot)
            for layer in layers {
                let alphaScale = layer.1 * (ci == 0 ? 1.0 : 0.72)
                let scaledColors = colors.map { DashColor(r: $0.r, g: $0.g, b: $0.b, a: $0.a * alphaScale) }
                canvas.save()
                canvas.clipPath(path: lyricBandPath(curve: c, scale: layer.0, W: W, H: H, fs: fs, t: timeSec), evenOdd: false)
                canvas.fillLinearGradient(
                    rect: DashRect(x: 0, y: 0, width: W, height: H),
                    x1: 0, y1: 0, x2: W, y2: 0,
                    colors: scaledColors, locations: locs
                )
                canvas.restore()
            }
        }

        for (ci, c) in lyricAuroraCurves.enumerated() {
            let hot = 0.56 + 0.10 * sin(timeSec * 0.32 + Double(ci) * 1.2)
            let passes: [(Double, Double, Double)] = [(5.0 * c.width, 0.18, 0.0), (1.95 * c.width, 0.76, 8.0), (0.95 * c.width, 0.55, 0.0)]
            let coreColor = lc(118, 208, 255, 1.0)
            let path = lyricCurvePath(curve: c, offset: 0, W: W, H: H, fs: fs, t: timeSec)
            for pass in passes {
                canvas.save()
                if pass.2 > 0 {
                    canvas.setShadow(blur: pass.2 * fs, color: lc(60, 178, 255, 0.85))
                }
                canvas.strokePath(
                    path: path,
                    color: coreColor.withAlpha(pass.1),
                    lineWidth: pass.0 * fs,
                    cap: .round, join: .round, dash: nil
                )
                canvas.restore()
            }
            for k in -3...3 where k != 0 {
                let ak = abs(k)
                let alpha = 0.12 + 0.060 * Double(3 - ak)
                let lw: Double = ak == 1 ? 1.25 : (ak == 2 ? 1.0 : 0.82)
                let p = lyricCurvePath(curve: c, offset: Double(k) * 3.0 * fs, W: W, H: H, fs: fs, t: timeSec + Double(k) * 0.14)
                canvas.strokePath(path: p, color: coreColor.withAlpha(alpha * 0.92), lineWidth: lw * fs, cap: .round, join: .round, dash: nil)
            }
        }

        // 沿主丝带移动的高光脉冲
        if let mainCurve = lyricAuroraCurves.first {
            let pulseX = 0.58 + 0.15 * sin(timeSec * 0.40)
            let pulsePath = lyricCurvePath(
                curve: mainCurve, offset: 0, W: W, H: H, fs: fs, t: timeSec,
                xStart: max(-0.02, pulseX - 0.13), xEnd: min(1.02, pulseX + 0.13)
            )
            canvas.save()
            canvas.setShadow(blur: 16 * fs, color: lc(120, 220, 255, 0.95))
            canvas.strokePath(path: pulsePath, color: lc(210, 246, 255, 0.74), lineWidth: 2.2 * fs, cap: .round, join: .round, dash: nil)
            canvas.restore()
        }

        // 右侧向上扬起的细光弧
        canvas.save()
        canvas.setShadow(blur: 9 * fs, color: lc(80, 190, 255, 0.75))
        let sway = sin(timeSec * 0.5) * 4.0 * fs
        let arcPath = cubicPath(
            x0: W * 0.792, y0: H * 0.99,
            c1x: W * 0.818 + sway, c1y: H * 0.91,
            c2x: W * 0.80 - sway, c2y: H * 0.81,
            x1: W * 0.742, y1: H * 0.715,
            steps: 24
        )
        canvas.strokePath(path: arcPath, color: lc(112, 205, 255, 0.30 * 0.62), lineWidth: 1.1 * fs, cap: .round, join: .round, dash: nil)
        canvas.restore()

        // 沿丝带流动的星屑
        for p in lyricAuroraParticles {
            let xn = ((p.x0 + timeSec * p.speed).truncatingRemainder(dividingBy: 1.08)) - 0.02
            if xn < 0 || xn > 1 { continue }
            let c = lyricAuroraCurves[p.curve % lyricAuroraCurves.count]
            let baseY = lyricWaveY(xn: xn, curve: c, H: H, fs: fs, t: timeSec, offset: p.offset * fs)
            let y = baseY + sin(timeSec * 1.6 + p.phase) * 1.5 * fs
            let twinkle = 0.55 + 0.45 * sin(timeSec * p.twinkle + p.phase)
            let color = lc(190, 236, 255, p.alpha * twinkle)
            drawLyricGlowDot(canvas: canvas, x: xn * W, y: y, radius: max(0.75, p.r * fs), color: color, glow: 0.65)
        }
        canvas.restore()
    }

    // MARK: - Top bar weather icon

    private func drawLyricWeatherCloud(canvas: DashCanvas, cx: Double, cy: Double, size: Double) {
        let s = size / 24.0
        let path = DashPath()
        let startP = (cx + (-9.0) * s, cy + 5.2 * s)
        path.moveTo(startP.0, startP.1)
        let segments: [(Double, Double, Double, Double, Double, Double)] = [
            (-14.2, 5.2, -14.4, -1.8, -8.8, -2.2),
            (-8.2, -8.0, 0.2, -9.6, 2.4, -4.2),
            (6.8, -5.8, 10.8, -2.1, 9.8, 1.1),
            (14.2, 1.5, 14.0, 5.2, 9.0, 5.2)
        ]
        var fromX = startP.0
        var fromY = startP.1
        for seg in segments {
            let c1 = (cx + seg.0 * s, cy + seg.1 * s)
            let c2 = (cx + seg.2 * s, cy + seg.3 * s)
            let to = (cx + seg.4 * s, cy + seg.5 * s)
            let steps = 10
            for i in 1...steps {
                let t = Double(i) / Double(steps)
                let mt = 1.0 - t
                let x = mt * mt * mt * fromX + 3 * mt * mt * t * c1.0 + 3 * mt * t * t * c2.0 + t * t * t * to.0
                let y = mt * mt * mt * fromY + 3 * mt * mt * t * c1.1 + 3 * mt * t * t * c2.1 + t * t * t * to.1
                path.lineTo(x, y)
            }
            fromX = to.0
            fromY = to.1
        }
        path.close()
        canvas.fillPath(path: path, color: lc(255, 255, 255, 0.10))
        canvas.save()
        canvas.setShadow(blur: 5 * s, color: lc(54, 174, 255, 0.35))
        canvas.strokePath(path: path, color: lc(255, 255, 255, 0.94), lineWidth: 2.0 * s, cap: .round, join: .round, dash: nil)
        canvas.restore()
    }

    // MARK: - Vinyl gauge

    private func lyricVinylHash(_ text: String) -> UInt32 {
        var h: UInt32 = 2166136261
        for unit in text.utf16 {
            h ^= UInt32(unit)
            h = h &* 16777619
        }
        return h
    }

    private func lyricVinylPalettes() -> [LyricPalette] {
        [
            LyricPalette(c0: lc(226, 85, 54), c1: lc(255, 182, 94), c2: lc(54, 16, 30), c3: lc(255, 227, 180)),
            LyricPalette(c0: lc(104, 56, 224), c1: lc(224, 107, 240), c2: lc(22, 8, 48), c3: lc(244, 200, 255)),
            LyricPalette(c0: lc(14, 154, 120), c1: lc(124, 240, 200), c2: lc(4, 37, 28), c3: lc(210, 255, 240)),
            LyricPalette(c0: lc(211, 149, 40), c1: lc(255, 224, 154), c2: lc(42, 21, 8), c3: lc(255, 244, 214)),
            LyricPalette(c0: lc(212, 60, 118), c1: lc(255, 157, 184), c2: lc(44, 7, 24), c3: lc(255, 224, 233)),
            LyricPalette(c0: lc(12, 47, 158), c1: lc(31, 141, 242), c2: lc(3, 16, 52), c3: lc(168, 235, 255))
        ]
    }

    private func drawLyricDesignGauge(
        canvas: DashCanvas,
        W: Double, H: Double, fs: Double,
        snapshot: TelemetrySnapshot,
        state: LyricDashboardState
    ) {
        let cyan = lc(54, 174, 255)
        let gx = W * 0.068
        let gy = H * 0.285
        let R = H * 0.36
        let RD = R * 0.90
        let title = state.trackTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let artist = state.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let hash = Int(lyricVinylHash(title + "|" + artist))
        let palettes = lyricVinylPalettes()
        let pal = (title.isEmpty || title == "零距离的思念") ? palettes[5] : palettes[hash % palettes.count]
        let vinylAngle = state.isPlaying ? Date().timeIntervalSinceReferenceDate * 1.15 : 0.85
        let artworkURL = state.artworkURL?.trimmingCharacters(in: .whitespacesAndNewlines)
        let artwork = lyricArtworkImage(for: artworkURL)
        let artworkName = (artwork != nil && artworkURL?.isEmpty == false)
            ? DashboardRenderer.lyricArtworkDrawPrefix + artworkURL!
            : nil
        let artworkHash = lyricVinylHash(artworkURL ?? "")
        let artworkToken: String
        if let artwork {
            artworkToken = "cover-\(artworkHash)-\(artwork.width)x\(artwork.height)"
        } else if artworkURL?.isEmpty == false {
            artworkToken = "cover-loading-\(artworkHash)"
        } else {
            artworkToken = "planet"
        }
        let pivotX = gx + RD * 0.94
        let pivotY = gy + RD * 0.97

        canvas.drawRadialGlow(cx: gx, cy: gy, radius: R * 1.62, innerColor: lc(26, 110, 245, 0.36), outerColor: lc(26, 110, 245, 0))
        canvas.drawRadialGlow(cx: gx, cy: gy, radius: RD * 1.22, innerColor: lc(40, 146, 255, 0.20), outerColor: lc(40, 146, 255, 0))

        canvas.save()
        canvas.setShadow(blur: 12 * fs, color: lc(52, 152, 255, 0.85))
        canvas.strokePath(path: circlePath(cx: gx, cy: gy, radius: RD + 9.5 * fs), color: lc(52, 142, 255, 0.62), lineWidth: 2.2 * fs, cap: .butt, join: .miter, dash: nil)
        canvas.restore()

        canvas.save()
        canvas.setShadow(blur: 16 * fs, color: lc(20, 80, 200, 0.45))
        canvas.fillCircle(cx: gx, cy: gy, radius: RD + 5 * fs, color: lc(1, 6, 20, 0.92))
        canvas.restore()

        // 黑胶盘体（沟槽、星球封面和斑块变化很少，按尺寸/歌曲缓存为位图后只做旋转合成）
        let lyricScaleX = Double(canvas.screen.backingPixelWidth) / max(1.0, W)
        let lyricScaleY = Double(canvas.screen.backingPixelHeight) / max(1.0, H)
        let discD = RD * 2.0
        let discPixelW = max(2, Int((discD * lyricScaleX).rounded()))
        let discPixelH = max(2, Int((discD * lyricScaleY).rounded()))
        let discKey = "lyric-disc-rot-v3-\(Int(W.rounded()))x\(Int(H.rounded()))-\(discPixelW)x\(discPixelH)-\(hash)-\(title.isEmpty ? 1 : 0)-\(artworkToken)"
        let discCached = renderLyricGeneratedLayer(
            named: discKey,
            screen: canvas.screen,
            pixelWidth: discPixelW,
            pixelHeight: discPixelH,
            scaleX: lyricScaleX,
            scaleY: lyricScaleY
        ) { layer in
            drawLyricDiscBody(
                canvas: layer,
                cx: RD,
                cy: RD,
                RD: RD,
                fs: fs,
                hash: hash,
                pal: pal,
                angle: 0.0,
                includesBase: false,
                artworkName: artworkName,
                artworkPixelW: artwork?.width,
                artworkPixelH: artwork?.height
            )
        } != nil
        if discCached {
            drawLyricDiscBase(canvas: canvas, cx: gx, cy: gy, RD: RD, pal: pal)
            canvas.drawImage(
                name: discKey,
                cx: gx,
                cy: gy,
                width: discD,
                height: discD,
                anchorX: 0.5,
                anchorY: 0.5,
                rotationDeg: vinylAngle * 180.0 / Double.pi,
                scaleX: 1.0,
                scaleY: 1.0,
                alpha: 1.0,
                additive: false
            )
        } else {
            drawLyricDiscBody(
                canvas: canvas,
                cx: gx,
                cy: gy,
                RD: RD,
                fs: fs,
                hash: hash,
                pal: pal,
                angle: vinylAngle,
                includesBase: true,
                artworkName: artworkName,
                artworkPixelW: artwork?.width,
                artworkPixelH: artwork?.height
            )
        }

        // 转盘外环、螺钉、唱臂和枢轴同样是静态矢量，缓存后避免每帧重复阴影合成。
        let frontPixelW = max(2, canvas.screen.backingPixelWidth)
        let frontPixelH = max(2, canvas.screen.backingPixelHeight)
        let frontKey = "lyric-arm-v1-\(Int(W.rounded()))x\(Int(H.rounded()))-\(frontPixelW)x\(frontPixelH)"
        let frontCached = renderLyricGeneratedLayer(
            named: frontKey,
            screen: canvas.screen,
            pixelWidth: frontPixelW,
            pixelHeight: frontPixelH,
            scaleX: lyricScaleX,
            scaleY: lyricScaleY
        ) { layer in
            drawLyricGaugeFront(canvas: layer, W: W, H: H, fs: fs, gx: W * 0.068, gy: H * 0.285, RD: H * 0.36 * 0.90)
        } != nil
        if frontCached {
            canvas.drawImage(
                name: frontKey,
                cx: W * 0.5,
                cy: H * 0.5,
                width: W,
                height: H,
                anchorX: 0.5,
                anchorY: 0.5,
                rotationDeg: 0.0,
                scaleX: 1.0,
                scaleY: 1.0,
                alpha: 1.0,
                additive: false
            )
        } else {
            drawLyricGaugeFront(canvas: canvas, W: W, H: H, fs: fs, gx: gx, gy: gy, RD: RD)
        }

        // 功率读数：紧跟在唱臂枢轴正后方同一水平线，负值保留负号（动能回收）
        let darkGlow = lc(2, 10, 30, 0.78)
        let rawKw = (snapshot.vehiclePowerWatts ?? 0.0) / 1000.0
        let kwValue = max(-9.9, min(9.9, rawKw))
        let kwText = String(format: "%.1f", kwValue)
        let kwSize = 40 * fs
        let kwUnitSize = 18 * fs
        let kwX = pivotX + 22 * fs
        let kwY = pivotY
        let kwW = lyricEstimatedWidth(kwText, fontSize: kwSize)
        drawLyricText(canvas, kwText, x: kwX, y: kwY, size: kwSize, weight: .bold, color: lc(255, 255, 255), align: .left, glow: darkGlow)
        drawLyricText(canvas, "kW", x: kwX + kwW + 5 * fs, y: kwY + 8 * fs, size: kwUnitSize, weight: .semibold, color: lc(255, 255, 255), align: .left, glow: darkGlow)
    }

    private func drawLyricDiscBase(canvas: DashCanvas, cx: Double, cy: Double, RD: Double, pal: LyricPalette) {
        let discPath = circlePath(cx: cx, cy: cy, radius: RD)
        canvas.save()
        canvas.clipPath(path: discPath, evenOdd: false)
        canvas.fillRect(rect: DashRect(x: cx - RD, y: cy - RD, width: RD * 2, height: RD * 2), color: lc(2, 9, 24))
        canvas.drawRadialGradient(
            cx: cx - RD * 0.28, cy: cy - RD * 0.30, radius: RD * 1.02,
            colors: [lc(10, 29, 66), lc(4, 16, 42), lc(2, 9, 24), lc(2, 8, 22), lc(10, 42, 96)],
            locations: [0.0, 0.38, 0.78, 0.95, 1.0]
        )
        canvas.restore()
    }

    private func drawLyricDiscBody(
        canvas: DashCanvas,
        cx: Double,
        cy: Double,
        RD: Double,
        fs: Double,
        hash: Int,
        pal: LyricPalette,
        angle: Double,
        includesBase: Bool,
        artworkName: String?,
        artworkPixelW: Int?,
        artworkPixelH: Int?
    ) {
        if includesBase {
            drawLyricDiscBase(canvas: canvas, cx: cx, cy: cy, RD: RD, pal: pal)
        }

        // 旋转层仍需裁切到唱片圆形。
        let discPath = circlePath(cx: cx, cy: cy, radius: RD)
        canvas.save()
        canvas.clipPath(path: discPath, evenOdd: false)

        // 随唱片旋转的沟槽、高光、反光
        canvas.save()
        canvas.translate(dx: cx, dy: cy)
        canvas.rotate(angle: angle)
        let RC_RATIO = 0.66
        let grooveCount = 38
        for i in 0..<grooveCount {
            let rr = RD * (RC_RATIO + 0.025 + (Double(i) / Double(grooveCount - 1)) * (0.965 - RC_RATIO - 0.025))
            let strong = i % 6 == 0
            let mid = i % 3 == 1
            let color = strong ? lc(108, 190, 255, 0.62) : (mid ? lc(68, 150, 255, 0.40) : lc(46, 118, 238, 0.24))
            let lw = (strong ? 1.55 : (mid ? 1.0 : 0.72)) * fs
            canvas.drawArc(cx: 0, cy: 0, radius: rr, startDeg: 0, endDeg: 360, color: color, lineWidth: lw, cap: .butt)
        }
        canvas.save()
        canvas.setShadow(blur: 8 * fs, color: lc(70, 170, 255, 0.9))
        canvas.drawArc(cx: 0, cy: 0, radius: RD * 0.978, startDeg: 0, endDeg: 360, color: lc(132, 208, 255, 0.72), lineWidth: 2.6 * fs, cap: .butt)
        canvas.restore()
        canvas.drawArc(cx: 0, cy: 0, radius: RD * 0.925, startDeg: 0, endDeg: 360, color: lc(92, 172, 255, 0.55), lineWidth: 1.6 * fs, cap: .butt)

        let glintBands: [(Double, Double, Double, Double)] = [
            (0.705, 0.20, 0.55, 0.34),
            (0.765, 1.25, 0.42, 0.26),
            (0.825, 2.10, 0.62, 0.32),
            (0.885, 0.75, 0.50, 0.28),
            (0.930, 1.90, 0.38, 0.24)
        ]
        for g in glintBands {
            let a0 = g.1 * 180.0 / Double.pi
            let a1 = (g.1 + g.2) * 180.0 / Double.pi
            canvas.drawArc(cx: 0, cy: 0, radius: RD * g.0, startDeg: a0, endDeg: a1, color: lc(184, 232, 255, g.3), lineWidth: 1.45 * fs, cap: .round)
        }
        for a in [0.52, 2.02, 3.55, 5.08] {
            canvas.save()
            canvas.rotate(angle: a)
            let wedge = sectorPath(innerRadius: RD * 0.64, outerRadius: RD, startAngle: -0.16, endAngle: 0.16, segments: 10)
            canvas.fillPath(path: wedge, color: lc(170, 218, 255, 0.085))
            canvas.restore()
        }
        canvas.restore()

        // 中心大号圆形歌曲封面
        let RC = RD * RC_RATIO
        canvas.save()
        canvas.translate(dx: cx, dy: cy)
        canvas.rotate(angle: angle)
        canvas.strokePath(path: circlePath(cx: 0, cy: 0, radius: RC + 3.2 * fs), color: lc(2, 12, 34, 0.88), lineWidth: 5.2 * fs, cap: .butt, join: .miter, dash: nil)
        canvas.save()
        canvas.setShadow(blur: 16 * fs, color: lc(0, 4, 16, 0.72))
        canvas.fillCircle(cx: 0, cy: 0, radius: RC, color: pal.c2)
        canvas.restore()

        canvas.save()
        canvas.clipPath(path: circlePath(cx: 0, cy: 0, radius: RC), evenOdd: false)
        canvas.fillLinearGradient(
            rect: DashRect(x: -RC, y: -RC, width: RC * 2, height: RC * 2),
            x1: -RC, y1: -RC, x2: RC, y2: RC,
            colors: [lc(1, 6, 22), pal.c2, lc(5, 20, 47)],
            locations: [0.0, 0.5, 1.0]
        )

        if let artworkName,
           let artworkPixelW, let artworkPixelH,
           artworkPixelW > 0, artworkPixelH > 0 {
            // 专辑图按 AspectFill 填满圆形封面；外层已经完成圆形裁切和唱片旋转。
            let coverScale = max(RC * 2.0 / Double(artworkPixelW), RC * 2.0 / Double(artworkPixelH))
            let drawW = Double(artworkPixelW) * coverScale
            let drawH = Double(artworkPixelH) * coverScale
            canvas.drawImage(
                name: artworkName,
                cx: 0,
                cy: 0,
                width: drawW,
                height: drawH,
                anchorX: 0.5,
                anchorY: 0.5,
                rotationDeg: 0.0,
                scaleX: 1.0,
                scaleY: 1.0,
                alpha: 1.0,
                additive: false
            )
            canvas.drawRadialGradient(
                cx: 0, cy: 0, radius: RC,
                colors: [lc(0, 0, 0, 0), lc(0, 0, 0, 0), lc(0, 4, 18, 0.10), lc(0, 4, 20, 0.34)],
                locations: [0.0, 0.58, 0.84, 1.0]
            )
            canvas.restore() // 封面圆形裁切
            canvas.restore() // 封面旋转/位移
            canvas.restore() // 黑胶旋转层裁切
            return
        }

        var rng = LyricLCG(state: UInt32(truncatingIfNeeded: hash ^ 0x51ed270b))
        for _ in 0..<28 {
            let sa = rng.next() * Double.pi * 2.0
            let sr = sqrt(rng.next()) * RC * 0.94
            let sx = cos(sa) * sr
            let sy = sin(sa) * sr - RC * 0.12
            let srad = (0.55 + rng.next() * 1.05) * fs
            let alpha = 0.18 + rng.next() * 0.55
            canvas.fillCircle(cx: sx, cy: sy, radius: srad, color: lc(228, 244, 255, alpha))
        }

        let px = RC * 0.02
        let py = RC * 0.20
        let pr = RC * 0.95

        canvas.drawRadialGradient(
            cx: px, cy: py, radius: pr * 1.12,
            colors: [pal.c3.withAlpha(0), pal.c1.withAlpha(0.40), pal.c3.withAlpha(0.33), pal.c1.withAlpha(0)],
            locations: [0.0, 0.55, 0.76, 1.0]
        )

        canvas.save()
        canvas.clipPath(path: circlePath(cx: px, cy: py, radius: pr), evenOdd: false)
        canvas.fillRect(rect: DashRect(x: px - pr, y: py - pr, width: pr * 2, height: pr * 2), color: pal.c2)
        canvas.drawRadialGradient(
            cx: px - pr * 0.34, cy: py + pr * 0.36, radius: pr * 1.05,
            colors: [pal.c3, pal.c1, pal.c0, lc(4, 18, 56), lc(1, 6, 22)],
            locations: [0.0, 0.28, 0.62, 0.88, 1.0]
        )

        for i in 0..<34 {
            let ta = rng.next() * Double.pi * 2.0
            let tr = sqrt(rng.next()) * pr * 0.92
            let bx = px + cos(ta) * tr
            let by = py + sin(ta) * tr
            let bw = pr * (0.07 + rng.next() * 0.17)
            let bh = bw * (0.35 + rng.next() * 0.45)
            let rot = rng.next() * Double.pi
            let pick = i % 3
            let color = pick == 0 ? pal.c0.withAlpha(0.533) : (pick == 1 ? pal.c3.withAlpha(0.227) : pal.c1.withAlpha(0.333))
            let blob = ellipsePath(cx: bx, cy: by, rx: bw, ry: bh, rotation: rot)
            canvas.fillPath(path: blob, color: color)
        }

        for i in 0..<6 {
            let cr = pr * (0.34 + Double(i) * 0.10)
            let ca0 = -2.65 + Double(i) * 0.24
            let ca1 = ca0 + 1.05 + Double(i % 3) * 0.28
            let color = pal.c3.withAlpha(i % 2 == 1 ? 0.227 : 0.133)
            let lw = (2.0 + Double(i % 3) * 1.1) * fs
            canvas.drawArc(cx: px, cy: py, radius: cr, startDeg: ca0 * 180.0 / Double.pi, endDeg: ca1 * 180.0 / Double.pi, color: color, lineWidth: lw, cap: .round)
        }

        canvas.fillLinearGradient(
            rect: DashRect(x: px - pr, y: py - pr, width: pr * 2, height: pr * 2),
            x1: px + pr * 0.55, y1: py - pr * 0.75,
            x2: px - pr * 0.38, y2: py + pr * 0.38,
            colors: [lc(0, 2, 14, 0.84), lc(0, 2, 14, 0.24), lc(0, 0, 0, 0)],
            locations: [0.0, 0.52, 1.0]
        )

        canvas.save()
        canvas.setShadow(blur: 14 * fs, color: pal.c3)
        canvas.drawArc(cx: px, cy: py, radius: pr * 0.962, startDeg: 0.42 * 180.0 / Double.pi, endDeg: 2.32 * 180.0 / Double.pi, color: pal.c3.withAlpha(0.949), lineWidth: 4.4 * fs, cap: .round)
        canvas.restore()
        canvas.restore()

        // 封面暗角
        canvas.drawRadialGradient(
            cx: 0, cy: 0, radius: RC,
            colors: [lc(0, 0, 0, 0), lc(0, 0, 0, 0), lc(0, 4, 18, 0.18), lc(0, 4, 20, 0.66)],
            locations: [0.0, 0.55, 0.84, 1.0]
        )
        canvas.restore()

        // 结束黑胶盘体、封面裁切
        canvas.restore()
        canvas.restore()


    }

    private func drawLyricGaugeFront(
        canvas: DashCanvas,
        W: Double,
        H: Double,
        fs: Double,
        gx: Double,
        gy: Double,
        RD: Double
    ) {
        let cx = gx
        let cy = gy

        // 转盘亮环与螺钉
        canvas.save()
        canvas.setShadow(blur: 12 * fs, color: lc(60, 170, 255, 0.85))
        canvas.strokePath(path: circlePath(cx: cx, cy: cy, radius: RD + 11.5 * fs), color: lc(96, 190, 255, 0.32), lineWidth: 2.0 * fs, cap: .butt, join: .miter, dash: nil)
        canvas.restore()
        for i in 0..<6 {
            let a = (Double(i) / 6.0) * Double.pi * 2.0 + 0.4
            let rx = cx + cos(a) * (RD + 16.5 * fs)
            let ry = cy + sin(a) * (RD + 16.5 * fs)
            canvas.fillCircle(cx: rx, cy: ry, radius: 1.5 * fs, color: lc(150, 214, 255, 0.52))
        }

        // 唱臂：枢轴（右下）→ 细金属臂管 → 银色唱头 → 唱针
        let pivotX = cx + RD * 0.94
        let pivotY = cy + RD * 0.97
        let stylusX = cx - RD * 0.14
        let stylusY = cy + RD * 0.74
        let armAng = atan2(stylusY - pivotY, stylusX - pivotX)
        let armLen = hypot(stylusX - pivotX, stylusY - pivotY)

        canvas.save()
        canvas.translate(dx: pivotX, dy: pivotY)
        canvas.rotate(angle: armAng)

        canvas.save()
        canvas.setShadow(blur: 8 * fs, color: lc(0, 2, 12, 0.72))
        canvas.drawLine(x1: 0, y1: 1.5 * fs, x2: armLen - 22 * fs, y2: 1.5 * fs, color: lc(4, 14, 34, 0.85), width: 4.4 * fs, cap: .butt)
        canvas.restore()

        let tubePath = DashPath()
        tubePath.addRoundedRect(DashRect(x: 0, y: -2.15 * fs, width: armLen - 22 * fs, height: 4.3 * fs), 2.15 * fs)
        canvas.save()
        canvas.clipPath(path: tubePath, evenOdd: false)
        canvas.fillLinearGradient(
            rect: DashRect(x: 0, y: -2.2 * fs, width: armLen - 22 * fs, height: 4.4 * fs),
            x1: 0, y1: -2.2 * fs, x2: 0, y2: 2.2 * fs,
            colors: [lc(255, 255, 255), lc(226, 242, 255), lc(143, 182, 220), lc(238, 248, 255)],
            locations: [0.0, 0.36, 0.72, 1.0]
        )
        canvas.restore()
        canvas.drawLine(x1: 3 * fs, y1: -0.75 * fs, x2: armLen - 26 * fs, y2: -0.75 * fs, color: lc(255, 255, 255, 0.88), width: 0.9 * fs, cap: .butt)

        let headPath = DashPath()
        headPath.addRoundedRect(DashRect(x: armLen - 36 * fs, y: -2.6 * fs, width: 38 * fs, height: 11.5 * fs), 3.2 * fs)
        canvas.save()
        canvas.setShadow(blur: 9 * fs, color: lc(0, 0, 0, 0.65))
        canvas.fillPath(path: headPath, color: lc(228, 241, 255, 0.98))
        canvas.restore()
        canvas.save()
        canvas.clipPath(path: headPath, evenOdd: false)
        canvas.fillLinearGradient(
            rect: DashRect(x: armLen - 36 * fs, y: -2.6 * fs, width: 38 * fs, height: 11.5 * fs),
            x1: 0, y1: -2 * fs, x2: 0, y2: 12 * fs,
            colors: [lc(255, 255, 255), lc(228, 241, 255), lc(157, 184, 212), lc(243, 250, 255)],
            locations: [0.0, 0.32, 0.62, 1.0]
        )
        canvas.restore()

        canvas.drawLine(x1: armLen - 31 * fs, y1: 3.0 * fs, x2: armLen - 12 * fs, y2: 3.0 * fs, color: lc(42, 66, 96, 0.55), width: 1.4 * fs, cap: .butt)

        let seat = DashPath()
        seat.addRoundedRect(DashRect(x: armLen - 19 * fs, y: 7.5 * fs, width: 12 * fs, height: 4.4 * fs), 1.8 * fs)
        canvas.fillPath(path: seat, color: lc(21, 32, 51))

        canvas.save()
        canvas.setShadow(blur: 8 * fs, color: lc(112, 214, 255, 1.0))
        canvas.fillCircle(cx: armLen - 9 * fs, cy: 10.2 * fs, radius: 1.45 * fs, color: lc(255, 255, 255))
        canvas.restore()
        canvas.restore()

        // 枢轴：黑色圆盘 + 白色亮环 + 中心光点
        canvas.save()
        canvas.translate(dx: pivotX, dy: pivotY)
        canvas.save()
        canvas.setShadow(blur: 12 * fs, color: lc(0, 2, 10, 0.8))
        canvas.fillCircle(cx: 0, cy: 0, radius: 13.5 * fs, color: lc(2, 7, 17))
        canvas.restore()
        canvas.save()
        canvas.setShadow(blur: 8 * fs, color: lc(88, 182, 255, 0.85))
        canvas.strokePath(path: circlePath(cx: 0, cy: 0, radius: 12.2 * fs), color: lc(232, 245, 255, 0.96), lineWidth: 2.5 * fs, cap: .butt, join: .miter, dash: nil)
        canvas.restore()
        canvas.strokePath(path: circlePath(cx: 0, cy: 0, radius: 8.2 * fs), color: lc(88, 152, 226, 0.55), lineWidth: 1.2 * fs, cap: .butt, join: .miter, dash: nil)
        canvas.save()
        canvas.setShadow(blur: 9 * fs, color: lc(110, 210, 255, 0.95))
        canvas.fillCircle(cx: 0, cy: 0, radius: 3.6 * fs, color: lc(143, 220, 255))
        canvas.restore()
        canvas.fillCircle(cx: 0, cy: 0, radius: 1.5 * fs, color: lc(255, 255, 255))
        canvas.restore()


    }

    // MARK: - Lyric stage

    private func drawLyricDesignStage(canvas: DashCanvas, W: Double, H: Double, fs: Double, state: LyricDashboardState) {
        let white = lc(255, 255, 255)
        let cyan = lc(54, 174, 255)
        let strength = 1.0
        let centerX = W * 0.64
        let maxW = W * 0.64
        let activeFont = 72 * fs
        let lineH = 80 * fs
        let blockCenterY = H * 0.405
        let prevY = H * 0.192
        let nextY = H * 0.600

        let safeIndex: Int
        let progress: Double
        if let liveTime = state.resolvedPlaybackTime(), !state.lines.isEmpty {
            let resolvedIndex = state.activeLine(at: liveTime)
            safeIndex = max(0, min(resolvedIndex, state.lines.count - 1))
            let lineStart = state.lines[safeIndex].time
            let nextStart = safeIndex + 1 < state.lines.count
                ? state.lines[safeIndex + 1].time
                : lineStart + 5.0
            let lineDuration = max(nextStart - lineStart, 0.5)
            progress = min(max((liveTime - lineStart) / lineDuration, 0.0), 1.0)
        } else {
            safeIndex = max(0, min(state.activeLineIndex, state.lines.count - 1))
            progress = min(max(state.activeLineProgress, 0.0), 1.0)
        }
        let currentLine = state.lines[safeIndex]
        let nextLine = safeIndex + 1 < state.lines.count ? state.lines[safeIndex + 1] : nil
        let nextTime = nextLine?.time ?? (currentLine.time + 5.0)
        let duration = max(nextTime - currentLine.time, 0.5)
        let elapsed = progress * duration

        canvas.save()
        canvas.setFontDesign(design: .lyricKai)
        canvas.clipRect(rect: DashRect(x: W * 0.315, y: H * 0.105, width: W * 0.66, height: H * 0.62))

        let layout = layoutLyricDynamicLine(currentLine.text, fontSize: activeFont, maxWidth: maxW, maxLines: 2, balanced: true)
        let flatTokens = layout.rows.flatMap { $0 }.filter { !$0.space }
        let totalTokens = max(1, flatTokens.count)

        // 当前正在演唱的词（大号深蓝背景残影）
        let gSpan = 0.88
        let gRaw = ((progress - 0.03) / gSpan) * Double(totalTokens)
        let gIdx = max(0, min(totalTokens - 1, Int(floor(gRaw))))
        let gFrac = min(max(gRaw - Double(gIdx), 0.0), 1.0)
        let ghostText = flatTokens[gIdx].text.filter { !"，。！？、,.!?;:：…%".contains($0) }
        if !ghostText.isEmpty {
            let isLatin = ghostText.allSatisfy { ch -> Bool in
                guard let scalar = ch.unicodeScalars.first else { return false }
                let v = scalar.value
                return (v >= 65 && v <= 90) || (v >= 97 && v <= 122) || (v >= 48 && v <= 57) || ch == "'" || ch == "’" || ch == "-" || ch == " "
            }
            let baseGhostSize = isLatin ? 136 * fs : 188 * fs
            let gw = lyricEstimatedWidth(ghostText, fontSize: baseGhostSize)
            let maxGhostW = W * 0.46
            let ghostSize = gw > maxGhostW ? baseGhostSize * maxGhostW / gw : baseGhostSize
            let slide = 1.0 - lyricEaseOut(min(1.0, elapsed / 0.55))
            let pulseIn = lyricEaseOut(min(1.0, gFrac / 0.28 + 0.12))
            let gScale = 1.10 - 0.10 * pulseIn + slide * 0.05
            let driftX = (1.0 - progress) * W * 0.018 - W * 0.006
            let driftY = progress * H * 0.012
            let ghostBase = 0.80 * min(1.0, 0.60 + strength * 0.40)
            canvas.save()
            canvas.translate(dx: centerX + W * 0.102 + driftX, dy: blockCenterY + H * 0.025 + driftY + slide * 10 * fs)
            canvas.rotate(angle: -0.018)
            canvas.scale(sx: gScale, sy: gScale)
            drawLyricText(canvas, ghostText, x: 0, y: 0, size: ghostSize, weight: .bold, color: lc(1, 7, 26, ghostBase * (0.80 + 0.20 * pulseIn)), align: .center)
            canvas.restore()
        }

        let slide = (1.0 - lyricEaseOut(min(1.0, elapsed / 0.55))) * strength

        // 上一句
        if safeIndex > 0 {
            let prevAlpha = 0.58 + 0.24 * lyricSmooth(0.0, 0.35, progress)
            let prevText = lyricSingleLine(state.lines[safeIndex - 1].text, maxWidth: maxW * 0.86, fontSize: 28 * fs)
            drawLyricText(canvas, prevText, x: centerX, y: prevY + slide * 22 * fs, size: 28 * fs, weight: .medium, color: lc(188, 218, 255, prevAlpha), align: .center, kern: 1.8 * fs, glow: cyan.withAlpha(0.20))
        }

        // 当前句：逐词唱出
        let rowCount = layout.rows.count
        for (rowIdx, row) in layout.rows.enumerated() {
            let rowW = row.reduce(0.0) { $0 + $1.width }
            let startX = centerX - rowW / 2.0
            let rowY = blockCenterY + (Double(rowIdx) - Double(rowCount - 1) * 0.5) * lineH + slide * 12 * fs
            var cursor = 0.0
            for tok in row {
                let tx = startX + cursor
                cursor += tok.width
                if tok.space { continue }
                let threshold = 0.03 + (Double(tok.idx) / Double(totalTokens)) * 0.86
                let appear = lyricSmooth(threshold - 0.015, threshold + 0.060, progress)
                if appear <= 0.001 { continue }
                let eased = lyricEaseOut(appear)
                let fresh = appear < 0.999
                let pulse = exp(-pow((progress - threshold - 0.015) / 0.055, 2.0))
                let activePulse = pulse * min(1.25, strength)
                let scale = 0.94 + 0.06 * eased + activePulse * 0.024
                let dy = (1.0 - eased) * 7.0 * fs * strength - activePulse * 1.6 * fs
                let alpha = min(1.0, appear * 1.25)
                let baseColor = fresh ? lc(224, 244, 255, alpha) : lc(255, 255, 255, alpha)
                let glowColor = cyan.withAlpha((fresh ? 0.50 : 0.44) * alpha + 0.22 * activePulse)
                let strokeColor = lc(178, 226, 255, (0.36 + 0.18 * (fresh ? 1.0 : 0.0)) * alpha)
                canvas.save()
                canvas.translate(dx: tx + tok.width / 2.0, dy: rowY + dy)
                canvas.scale(sx: scale, sy: scale)
                drawLyricText(canvas, tok.text, x: -tok.width / 2.0, y: 0, size: activeFont, weight: .bold, color: baseColor, align: .left, glow: glowColor, stroke: strokeColor, strokeWidth: 2.2)
                canvas.restore()
            }
        }
        if layout.overflow, let lastRow = layout.rows.last {
            let rowW = lastRow.reduce(0.0) { $0 + $1.width }
            drawLyricText(canvas, "…", x: centerX + rowW / 2.0, y: blockCenterY + Double(rowCount - 1) * 0.5 * lineH + slide * 12 * fs, size: activeFont, weight: .bold, color: white, align: .left)
        }

        // 下一句预览
        if let nextLine {
            let pre = lyricSmooth(0.80, 1.0, progress)
            let nextText = lyricSingleLine(nextLine.text, maxWidth: maxW * 0.86, fontSize: 27.5 * fs)
            let nextBaseY = rowCount == 1 ? H * 0.588 : nextY
            let alpha = 0.66 + 0.24 * pre + 0.08 * (1.0 - slide)
            drawLyricText(canvas, nextText, x: centerX, y: nextBaseY - pre * 6 * fs - slide * 8 * fs, size: 27.5 * fs, weight: .medium, color: lc(172, 214, 255, alpha), align: .center, kern: 1.4 * fs, glow: cyan.withAlpha(0.14 + 0.18 * pre))
        }
        canvas.restore()
    }

    // MARK: - Footers & speed

    private func drawLyricLeftFooter(canvas: DashCanvas, W: Double, H: Double, fs: Double, snapshot: TelemetrySnapshot) {
        let footerY = H * 0.951
        let labelSize = 17 * fs
        let valueSize = 25 * fs
        let unitSize = 15.5 * fs
        let darkGlow = lc(2, 10, 30, 0.80)
        let labelColor = lc(216, 232, 255, 0.84)
        let white = lc(255, 255, 255)
        var fx = W * 0.038

        drawLyricText(canvas, "电量", x: fx, y: footerY, size: labelSize, weight: .semibold, color: labelColor, align: .left, glow: darkGlow)
        fx += lyricEstimatedWidth("电量", fontSize: labelSize) + 5.5 * fs

        let batteryPct = Double(snapshot.vehicleBatteryPercent ?? (snapshot.batteryLevel >= 0 ? Int((snapshot.batteryLevel * 100.0).rounded()) : 0))
        let batteryValue = String(Int(batteryPct.rounded()))
        drawLyricText(canvas, batteryValue, x: fx, y: footerY - 1.0 * fs, size: valueSize, weight: .heavy, color: white, align: .left, glow: darkGlow)
        fx += lyricEstimatedWidth(batteryValue, fontSize: valueSize) + 1.5 * fs

        drawLyricText(canvas, "%", x: fx, y: footerY + 3.5 * fs, size: unitSize, weight: .semibold, color: labelColor, align: .left, glow: darkGlow)
        fx += lyricEstimatedWidth("%", fontSize: unitSize) + 9 * fs

        let segW = 7.0 * fs
        let segH = 17.5 * fs
        let segGap = 3.2 * fs
        let batteryPctClamped = max(0.0, min(100.0, batteryPct))
        let filledSegs = max(0, min(10, Int((batteryPctClamped / 10.0).rounded())))
        let lowBattery = batteryPctClamped <= 20
        for i in 0..<10 {
            let sx = fx + Double(i) * (segW + segGap)
            let sy = footerY - segH / 2.0
            let segRect = DashRect(x: sx, y: sy, width: segW, height: segH)
            if i < filledSegs {
                let path = DashPath()
                path.addRoundedRect(segRect, 2.0 * fs)
                canvas.save()
                canvas.clipPath(path: path, evenOdd: false)
                if lowBattery {
                    canvas.drawRadialGlow(cx: sx + segW * 0.5, cy: sy + segH * 0.5, radius: segH, innerColor: lc(255, 120, 70, 0.25), outerColor: lc(255, 120, 70, 0))
                    canvas.fillLinearGradient(rect: segRect, x1: 0, y1: sy, x2: 0, y2: sy + segH, colors: [lc(255, 179, 107), lc(240, 86, 60)], locations: nil)
                } else {
                    canvas.drawRadialGlow(cx: sx + segW * 0.5, cy: sy + segH * 0.5, radius: segH, innerColor: lc(48, 232, 142, 0.22), outerColor: lc(48, 232, 142, 0))
                    canvas.fillLinearGradient(rect: segRect, x1: 0, y1: sy, x2: 0, y2: sy + segH, colors: [lc(121, 247, 180), lc(23, 185, 108)], locations: nil)
                }
                canvas.restore()
                canvas.strokePath(path: path, color: lowBattery ? lc(255, 198, 160, 0.55) : lc(176, 255, 214, 0.50), lineWidth: 0.8 * fs, cap: .butt, join: .miter, dash: nil)
            } else {
                let path = DashPath()
                path.addRoundedRect(segRect, 2.0 * fs)
                canvas.fillPath(path: path, color: lc(32, 88, 178, 0.46))
                canvas.strokePath(path: path, color: lc(112, 172, 255, 0.30), lineWidth: 0.8 * fs, cap: .butt, join: .miter, dash: nil)
            }
        }
        fx += 10 * segW + 9 * segGap + 12 * fs

        drawLyricText(canvas, "续航", x: fx, y: footerY, size: labelSize, weight: .semibold, color: labelColor, align: .left, glow: darkGlow)
        fx += lyricEstimatedWidth("续航", fontSize: labelSize) + 5.5 * fs

        let rangeValue = String(Int((snapshot.vehicleRangeKm ?? 0.0).rounded()))
        drawLyricText(canvas, rangeValue, x: fx, y: footerY - 1.0 * fs, size: valueSize, weight: .heavy, color: white, align: .left, glow: darkGlow)
        fx += lyricEstimatedWidth(rangeValue, fontSize: valueSize) + 2.0 * fs

        drawLyricText(canvas, "km", x: fx, y: footerY + 3.5 * fs, size: unitSize, weight: .semibold, color: labelColor, align: .left, glow: darkGlow)
        fx += lyricEstimatedWidth("km", fontSize: unitSize)

        if let controllerTemp = snapshot.controllerTempC {
            fx += 12 * fs
            drawLyricText(canvas, "控温", x: fx, y: footerY, size: labelSize, weight: .semibold, color: labelColor, align: .left, glow: darkGlow)
            fx += lyricEstimatedWidth("控温", fontSize: labelSize) + 5.5 * fs
            let temp = controllerTemp
            let tempColor = temp >= 55 ? lc(255, 98, 96) : (temp >= 40 ? lc(255, 176, 64) : white)
            let tempUnitColor = temp >= 40 ? tempColor.withAlpha(0.95) : labelColor
            let tempValue = String(temp)
            drawLyricText(canvas, tempValue, x: fx, y: footerY - 1.0 * fs, size: valueSize, weight: .heavy, color: tempColor, align: .left, glow: darkGlow)
            fx += lyricEstimatedWidth(tempValue, fontSize: valueSize) + 1.5 * fs
            drawLyricText(canvas, "°C", x: fx, y: footerY + 3.5 * fs, size: unitSize, weight: .semibold, color: tempUnitColor, align: .left, glow: darkGlow)
        }
    }

    private func drawLyricRightCluster(canvas: DashCanvas, W: Double, H: Double, fs: Double, snapshot: TelemetrySnapshot) {
        let white = lc(255, 255, 255)
        let cyan = lc(54, 174, 255)
        let softWhite = lc(228, 238, 255, 0.72)
        let rightX = W * 0.965
        let speedText = dashboardSpeedText(snapshot)
        let base = snapshot.vehicleGear.label.uppercased()
        let gear = (base == "E" || base == "D" || base == "S") ? base : "D"
        let speedSize = 160 * fs
        let unitSize = 23 * fs
        let gearSize = 44 * fs

        let speedW = lyricSpeedWidth(speedText, fontSize: speedSize)
        let unitW = lyricSpeedWidth("km/h", fontSize: unitSize)
        let gearW = lyricSpeedWidth(gear, fontSize: gearSize)
        let gap1 = 10 * fs
        let sideW = max(unitW, gearW)
        let totalSpeedW = speedW + gap1 + sideW
        let speedStartX = rightX - totalSpeedW
        let sideX = speedStartX + speedW + gap1
        let speedY = H * 0.788

        canvas.save()
        canvas.setFontDesign(design: .speedCondensed)
        drawLyricText(canvas, speedText, x: speedStartX, y: speedY, size: speedSize, weight: .semibold, color: white, align: .left, glow: cyan.withAlpha(0.30))
        drawLyricText(canvas, gear, x: sideX, y: speedY - 42 * fs, size: gearSize, weight: .semibold, color: white, align: .left, glow: cyan.withAlpha(0.26))
        drawLyricText(canvas, "km/h", x: sideX, y: speedY + 54 * fs, size: unitSize, weight: .medium, color: white, align: .left)
        canvas.restore()

        drawLyricText(canvas, "极速 \(Int(snapshot.maxSpeedKmh.rounded())) km/h", x: rightX, y: H * 0.645, size: 17.5 * fs, weight: .semibold, color: softWhite.withAlpha(0.92), align: .right, glow: lc(2, 10, 30, 0.72))

        let footerY = H * 0.951
        let labelSize = 17 * fs
        let valueSize = 25 * fs
        let unitSize2 = 15.5 * fs
        let darkGlow = lc(2, 10, 30, 0.80)
        let labelColor = lc(216, 232, 255, 0.84)
        let tripValue = String(format: "%.1f", snapshot.displayedTripDistanceKm)
        let rideValue = formatLyricRideTime(snapshot.displayedTripDurationSec)

        let wTripLabel = lyricEstimatedWidth("当次里程", fontSize: labelSize)
        let wTripValue = lyricEstimatedWidth(tripValue, fontSize: valueSize)
        let wTripUnit = lyricEstimatedWidth("km", fontSize: unitSize2)
        let wRideLabel = lyricEstimatedWidth("行驶时长", fontSize: labelSize)
        let wRideValue = lyricEstimatedWidth(rideValue, fontSize: valueSize)
        let gapLabel = 5.5 * fs
        let gapUnit = 1.5 * fs
        let gapGroup = 16 * fs
        let totalW = wTripLabel + gapLabel + wTripValue + gapUnit + wTripUnit + gapGroup + wRideLabel + gapLabel + wRideValue
        var tx = rightX - totalW

        drawLyricText(canvas, "当次里程", x: tx, y: footerY, size: labelSize, weight: .semibold, color: labelColor, align: .left, glow: darkGlow)
        tx += wTripLabel + gapLabel
        drawLyricText(canvas, tripValue, x: tx, y: footerY - 1.0 * fs, size: valueSize, weight: .heavy, color: white, align: .left, glow: darkGlow)
        tx += wTripValue + gapUnit
        drawLyricText(canvas, "km", x: tx, y: footerY + 3.5 * fs, size: unitSize2, weight: .semibold, color: labelColor, align: .left, glow: darkGlow)
        tx += wTripUnit + gapGroup
        drawLyricText(canvas, "行驶时长", x: tx, y: footerY, size: labelSize, weight: .semibold, color: labelColor, align: .left, glow: darkGlow)
        tx += wRideLabel + gapLabel
        drawLyricText(canvas, rideValue, x: tx, y: footerY - 1.0 * fs, size: valueSize, weight: .heavy, color: white, align: .left, glow: darkGlow)
    }

    // MARK: - QQ Music icon

    private func drawLyricQQMusicIcon(canvas: DashCanvas, x: Double, y: Double, size: Double, alpha: Double) {
        let r = size * 0.28
        let rect = DashRect(x: x - size / 2.0, y: y - size / 2.0, width: size, height: size)
        let bg = DashPath()
        bg.addRoundedRect(rect, r)
        canvas.save()
        canvas.setShadow(blur: size * 0.55, color: lc(48, 224, 120, 0.65))
        canvas.fillPath(path: bg, color: lc(40, 213, 110, alpha))
        canvas.restore()
        canvas.save()
        canvas.clipPath(path: bg, evenOdd: false)
        canvas.fillLinearGradient(
            rect: rect,
            x1: x - size / 2.0, y1: y - size / 2.0,
            x2: x + size / 2.0, y2: y + size / 2.0,
            colors: [lc(69, 224, 128, alpha), lc(18, 182, 79, alpha)],
            locations: nil
        )
        canvas.restore()
        let noteColor = lc(255, 255, 255, alpha)
        let noteR = size * 0.14
        canvas.fillCircle(cx: x - size * 0.14, cy: y + size * 0.19, radius: noteR, color: noteColor)
        let stem = DashPath()
        stem.addRoundedRect(DashRect(x: x - size * 0.035, y: y - size * 0.20, width: size * 0.10, height: size * 0.40), size * 0.03)
        canvas.fillPath(path: stem, color: noteColor)
        let flag = DashPath()
        flag.moveTo(x + size * 0.06, y - size * 0.20)
        flag.quadTo(x + size * 0.28, y - size * 0.14, x + size * 0.22, y + size * 0.06)
        flag.quadTo(x + size * 0.20, y - size * 0.06, x + size * 0.06, y - size * 0.07)
        flag.close()
        canvas.fillPath(path: flag, color: noteColor)
    }

    // MARK: - Drawing helpers

    private func drawLyricText(
        _ canvas: DashCanvas,
        _ text: String,
        x: Double, y: Double,
        size: Double,
        weight: DashFontWeight = .semibold,
        color: DashColor,
        align: DashTextAlign = .left,
        kern: Double = 0,
        glow: DashColor? = nil,
        stroke: DashColor? = nil,
        strokeWidth: Double = 0
    ) {
        if let stroke, strokeWidth != 0 {
            if glow != nil {
                // 当前歌词逐字绘制时，把填充、描边和阴影合并到同一次 CTLine 绘制，
                // 避免每个字都执行“描边 + 带阴影填充”两遍文字排版/离屏合成。
                canvas.drawText(
                    text: text, x: x, y: y, size: size, weight: weight,
                    color: color, align: align, monoDigits: false, glowColor: glow,
                    skew: 0, kern: kern, strokeColor: stroke,
                    strokeWidthPercent: -abs(strokeWidth)
                )
                return
            }
            canvas.drawText(
                text: text, x: x, y: y, size: size, weight: weight,
                color: color, align: align, monoDigits: false, glowColor: nil,
                skew: 0, kern: kern, strokeColor: stroke, strokeWidthPercent: strokeWidth
            )
        }
        canvas.drawText(
            text: text, x: x, y: y, size: size, weight: weight,
            color: color, align: align, monoDigits: false, glowColor: glow,
            skew: 0, kern: kern, strokeColor: nil, strokeWidthPercent: 0
        )
    }

    private func drawLyricGlowDot(canvas: DashCanvas, x: Double, y: Double, radius: Double, color: DashColor, glow: Double) {
        // 星屑数量较多，使用两层实心圆模拟辉光，避免每颗粒子都触发一次 CoreGraphics 阴影离屏合成。
        canvas.fillCircle(cx: x, cy: y, radius: radius * (2.2 + glow), color: color.withAlpha(0.10))
        canvas.fillCircle(cx: x, cy: y, radius: radius, color: color)
    }

    private func circlePath(cx: Double, cy: Double, radius: Double) -> DashPath {
        ellipsePath(cx: cx, cy: cy, rx: radius, ry: radius, segments: 48)
    }

    private func ellipsePath(cx: Double, cy: Double, rx: Double, ry: Double, rotation: Double = 0.0, segments: Int = 48) -> DashPath {
        let path = DashPath()
        let c = cos(rotation)
        let s = sin(rotation)
        for i in 0..<segments {
            let a = Double(i) / Double(segments) * Double.pi * 2.0
            let ex = cos(a) * rx
            let ey = sin(a) * ry
            let x = cx + ex * c - ey * s
            let y = cy + ex * s + ey * c
            if i == 0 { path.moveTo(x, y) } else { path.lineTo(x, y) }
        }
        path.close()
        return path
    }

    private func ellipseArcPath(cx: Double, cy: Double, rx: Double, ry: Double, start: Double, end: Double, segments: Int) -> DashPath {
        let path = DashPath()
        for i in 0...segments {
            let t = start + (end - start) * Double(i) / Double(max(1, segments))
            let x = cx + cos(t) * rx
            let y = cy + sin(t) * ry
            if i == 0 { path.moveTo(x, y) } else { path.lineTo(x, y) }
        }
        return path
    }

    private func cubicPath(x0: Double, y0: Double, c1x: Double, c1y: Double, c2x: Double, c2y: Double, x1: Double, y1: Double, steps: Int) -> DashPath {
        let path = DashPath()
        path.moveTo(x0, y0)
        for i in 1...steps {
            let t = Double(i) / Double(steps)
            let mt = 1.0 - t
            let x = mt * mt * mt * x0 + 3 * mt * mt * t * c1x + 3 * mt * t * t * c2x + t * t * t * x1
            let y = mt * mt * mt * y0 + 3 * mt * mt * t * c1y + 3 * mt * t * t * c2y + t * t * t * y1
            path.lineTo(x, y)
        }
        return path
    }

    private func sectorPath(innerRadius: Double, outerRadius: Double, startAngle: Double, endAngle: Double, segments: Int) -> DashPath {
        let path = DashPath()
        for i in 0...segments {
            let t = startAngle + (endAngle - startAngle) * Double(i) / Double(max(1, segments))
            let x = cos(t) * outerRadius
            let y = sin(t) * outerRadius
            if i == 0 { path.moveTo(x, y) } else { path.lineTo(x, y) }
        }
        for i in stride(from: segments, through: 0, by: -1) {
            let t = startAngle + (endAngle - startAngle) * Double(i) / Double(max(1, segments))
            path.lineTo(cos(t) * innerRadius, sin(t) * innerRadius)
        }
        path.close()
        return path
    }

    private func lyricSpeedWidth(_ text: String, fontSize: Double) -> Double {
        var width = 0.0
        for ch in text {
            switch ch {
            case " ", ".", ",", "'", ":": width += fontSize * 0.24
            case "i", "l", "I", "1": width += fontSize * 0.27
            case "m", "w", "M", "W": width += fontSize * 0.75
            default:
                if let scalar = ch.unicodeScalars.first, scalar.value > 0x7F {
                    width += fontSize
                } else {
                    width += fontSize * 0.52
                }
            }
        }
        return width
    }

    private func formatLyricRideTime(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(floor(seconds)))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    private func lyricClamp01(_ value: Double) -> Double {
        min(1.0, max(0.0, value))
    }

    private func lyricSmooth(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = lyricClamp01((x - a) / max(1e-5, b - a))
        return t * t * (3.0 - 2.0 * t)
    }

    private func lyricEaseOut(_ t: Double) -> Double {
        let c = lyricClamp01(t)
        return 1.0 - pow(1.0 - c, 3.0)
    }

    // MARK: - Lyric tokenization / layout

    private func tokenizeLyricText(_ text: String) -> [(text: String, space: Bool, idx: Int)] {
        let normalized = text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        let chars = Array(normalized)
        var tokens: [(text: String, space: Bool, idx: Int)] = []
        var seq = 0
        func pushWord(_ word: String) {
            if word.isEmpty { return }
            tokens.append((text: word, space: false, idx: seq))
            seq += 1
        }
        func pushSpace() {
            if tokens.isEmpty { return }
            if tokens[tokens.count - 1].space { return }
            tokens.append((text: " ", space: true, idx: -1))
        }
        let punctSet: Set<Character> = ["，", "。", "！", "？", "、", ",", ".", "!", "?", ";", ":", "：", "…", "%"]
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch.isWhitespace {
                pushSpace()
                i += 1
                continue
            }
            if let firstScalar = ch.unicodeScalars.first, firstScalar.value <= 127,
               ch.isLetter || ch.isNumber {
                var word = ""
                while i < chars.count {
                    let c = chars[i]
                    if let cs = c.unicodeScalars.first,
                       cs.value <= 127 && (c.isLetter || c.isNumber || c == "'" || c == "’" || c == "-") {
                        word.append(c)
                        i += 1
                    } else {
                        break
                    }
                }
                pushWord(word)
                continue
            }
            if punctSet.contains(ch) {
                var punct = ""
                while i < chars.count && punctSet.contains(chars[i]) {
                    punct.append(chars[i])
                    i += 1
                }
                if !tokens.isEmpty && !tokens[tokens.count - 1].space {
                    tokens[tokens.count - 1].text += punct
                } else {
                    pushWord(punct)
                }
                continue
            }
            pushWord(String(ch))
            i += 1
        }
        while let last = tokens.last, last.space {
            tokens.removeLast()
        }
        return tokens
    }

    private func layoutLyricDynamicLine(_ text: String, fontSize: Double, maxWidth: Double, maxLines: Int, balanced: Bool) -> LyricLineLayout {
        let rawTokens = tokenizeLyricText(text)
        let measured = rawTokens.map { t in
            LyricToken(text: t.text, space: t.space, idx: t.idx, width: lyricEstimatedWidth(t.text, fontSize: fontSize))
        }
        let nonSpace = measured.filter { !$0.space }
        let cjkOnly = !nonSpace.isEmpty && nonSpace.allSatisfy { tok -> Bool in
            guard let scalar = tok.text.unicodeScalars.first else { return false }
            let v = scalar.value
            return (v >= 0x2E80 && v <= 0x9FFF) || (v >= 0xF900 && v <= 0xFAFF)
        }
        if balanced && cjkOnly && maxLines >= 2 {
            let charCap = max(1, Int(floor(maxWidth / fontSize)))
            if nonSpace.count > charCap {
                let splitAt = min(charCap, max(1, Int(floor(Double(nonSpace.count) * 0.45))))
                var firstTokens: [LyricToken] = []
                var secondTokens: [LyricToken] = []
                var seen = 0
                for tw in measured where !tw.space {
                    if seen < splitAt { firstTokens.append(tw) } else { secondTokens.append(tw) }
                    seen += 1
                }
                var rows: [[LyricToken]] = [firstTokens]
                var secondRow: [LyricToken] = []
                var secondW = 0.0
                var overflow = false
                for tw in secondTokens {
                    if secondW + tw.width > maxWidth && !secondRow.isEmpty {
                        overflow = true
                        break
                    }
                    secondRow.append(tw)
                    secondW += tw.width
                }
                if secondTokens.count > secondRow.count { overflow = true }
                if !secondRow.isEmpty { rows.append(secondRow) }
                return LyricLineLayout(rows: rows, total: max(1, nonSpace.count), overflow: overflow)
            }
        }

        var rows: [[LyricToken]] = []
        var row: [LyricToken] = []
        var rowW = 0.0
        var overflow = false
        for tw in measured {
            if tw.space {
                if !row.isEmpty {
                    row.append(tw)
                    rowW += tw.width
                }
                continue
            }
            if rowW + tw.width > maxWidth && row.contains(where: { !$0.space }) {
                while let last = row.last, last.space { row.removeLast() }
                rows.append(row)
                if rows.count >= maxLines {
                    overflow = true
                    break
                }
                row = []
                rowW = 0.0
            }
            row.append(tw)
            rowW += tw.width
        }
        if !overflow && !row.isEmpty {
            while let last = row.last, last.space { row.removeLast() }
            if !row.isEmpty { rows.append(row) }
        }
        return LyricLineLayout(rows: rows, total: max(1, measured.filter { !$0.space }.count), overflow: overflow)
    }

    // MARK: - Small utilities

    private func lc(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1.0) -> DashColor {
        // DashColor 的 RGB 采用 0...255 原始分量（渲染层再统一除以 255），透明度为 0...1。
        DashColor(r: r, g: g, b: b, a: a)
    }

    private func lyricCharWidth(_ scalar: Unicode.Scalar, fontSize: Double) -> Double {
        if scalar.value <= 0x7F {
            if scalar == " " { return fontSize * 0.30 }
            if scalar == "i" || scalar == "l" || scalar == "I" || scalar == "." || scalar == "," || scalar == "'" {
                return fontSize * 0.30
            }
            return fontSize * 0.56
        }
        return fontSize * 1.0
    }

    private func lyricEstimatedWidth(_ text: String, fontSize: Double) -> Double {
        var width = 0.0
        for scalar in text.unicodeScalars {
            width += lyricCharWidth(scalar, fontSize: fontSize)
        }
        return width
    }

    /// 按估算宽度对歌词做逐字折行，避免依赖 CoreText 以便跨平台。
    private func lyricWrap(_ text: String, maxWidth: Double, fontSize: Double, maxLines: Int) -> [String] {
        let normalized = text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return [] }
        if lyricEstimatedWidth(normalized, fontSize: fontSize) <= maxWidth || maxLines <= 1 {
            return [lyricSingleLine(normalized, maxWidth: maxWidth, fontSize: fontSize)]
        }
        var lines: [String] = []
        var current = ""
        var currentW = 0.0
        for ch in normalized {
            let scalar = ch.unicodeScalars.first ?? " "
            let cw = lyricCharWidth(scalar, fontSize: fontSize)
            if currentW + cw > maxWidth && !current.isEmpty {
                lines.append(current)
                if lines.count >= maxLines {
                    break
                }
                current = String(ch)
                currentW = cw
            } else {
                current.append(ch)
                currentW += cw
            }
        }
        if lines.count < maxLines && !current.isEmpty {
            lines.append(current)
        }
        if lines.count == maxLines {
            // 确认是否还有剩余文字，有则末行加省略号。
            let joinedLen = lines.reduce(0) { $0 + $1.count }
            if joinedLen < normalized.count, let last = lines.last {
                lines[lines.count - 1] = last + "…"
            }
        }
        return lines
    }

    private func lyricSingleLine(_ text: String, maxWidth: Double, fontSize: Double) -> String {
        let normalized = text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard lyricEstimatedWidth(normalized, fontSize: fontSize) > maxWidth else { return normalized }
        var result = ""
        var width = 0.0
        for ch in normalized {
            let scalar = ch.unicodeScalars.first ?? " "
            let cw = lyricCharWidth(scalar, fontSize: fontSize)
            if width + cw > maxWidth - fontSize * 0.8 { break }
            result.append(ch)
            width += cw
        }
        return result.isEmpty ? normalized : result + "…"
    }
}

private extension DashColor {
    func withAlpha(_ alpha: Double) -> DashColor {
        DashColor(r: r, g: g, b: b, a: self.a == 0 ? 0 : self.a * alpha)
    }
}
