// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

extension DashboardRenderer {
    /// 全屏歌词仪表：深蓝座舱 + 左侧圆形速度仪 + 中间滚动歌词 + 左下歌曲信息。
    /// 锁定开启时替代当前主题绘制，但车辆数据仍使用同一份实时 TelemetrySnapshot。
    func drawLyricDashboard(canvas: DashCanvas, snapshot: TelemetrySnapshot, state: LyricDashboardState) {
        let W = canvas.screen.width
        let H = canvas.screen.height
        let fs = max(0.72, H / 600.0)
        let white = lc(255, 255, 255)
        let cyan = lc(54, 174, 255)
        let deepBlue = lc(28, 108, 255)
        let softWhite = lc(228, 238, 255, 0.72)
        let dimWhite = lc(205, 222, 246, 0.42)
        let faintWhite = lc(190, 212, 240, 0.22)

        // 1. 背景：深海蓝渐变 + 左右柔光 + 低透明网格。
        canvas.fillLinearGradient(
            rect: DashRect(x: 0, y: 0, width: W, height: H),
            x1: 0, y1: 0, x2: W, y2: H,
            colors: [lc(4, 10, 24), lc(6, 20, 48), lc(2, 8, 22)],
            locations: [0.0, 0.55, 1.0]
        )
        canvas.drawRadialGlow(
            cx: W * 0.18, cy: H * 0.55, radius: H * 0.62,
            innerColor: deepBlue.withAlpha(0.32),
            outerColor: deepBlue.withAlpha(0.0)
        )
        canvas.drawRadialGlow(
            cx: W * 0.76, cy: H * 0.22, radius: H * 0.48,
            innerColor: cyan.withAlpha(0.11),
            outerColor: cyan.withAlpha(0.0)
        )
        for i in 0..<6 {
            let y = H * (0.18 + Double(i) * 0.145)
            canvas.drawLine(
                x1: W * 0.03, y1: y,
                x2: W * 0.97, y2: y - H * 0.06,
                color: white.withAlpha(0.035), width: 1.0
            )
        }
        canvas.drawLine(
            x1: W * 0.04, y1: H * 0.105,
            x2: W * 0.96, y2: H * 0.105,
            color: white.withAlpha(0.10), width: 1.0
        )

        // 2. 顶栏：时间、连接状态、电量与续航。
        let cal = Calendar.current
        let comps = cal.dateComponents([.hour, .minute], from: snapshot.timestamp)
        let timeText = String(format: "%02d:%02d", comps.hour ?? 0, comps.minute ?? 0)
        canvas.drawText(
            text: timeText, x: W * 0.045, y: H * 0.064,
            size: 27 * fs, weight: .bold, color: white,
            align: .left, monoDigits: true
        )
        let liveDotColor = snapshot.dashboardConnected ? lc(54, 232, 140) : lc(255, 178, 64)
        canvas.fillCircle(cx: W * 0.205, cy: H * 0.064, radius: 4.5 * fs, color: liveDotColor)
        canvas.drawText(
            text: snapshot.dashboardConnected ? "投屏中" : "离线预览",
            x: W * 0.225, y: H * 0.064,
            size: 13 * fs, weight: .semibold,
            color: softWhite, align: .left
        )
        if let temp = snapshot.controllerTempC {
            let tempColor = temp >= 55 ? lc(255, 86, 86) : (temp >= 40 ? lc(255, 170, 54) : softWhite)
            canvas.drawText(
                text: "控温 \(temp)°C",
                x: W * 0.64, y: H * 0.064,
                size: 15 * fs, weight: .semibold,
                color: tempColor, align: .right
            )
        }
        let batteryPercent = snapshot.vehicleBatteryPercent ?? (snapshot.batteryLevel >= 0 ? Int((snapshot.batteryLevel * 100.0).rounded()) : nil)
        if let percent = batteryPercent {
            let batteryText = snapshot.vehicleRangeKm.map { String(format: "%d%% · %.0f km", percent, $0) } ?? "\(percent)%"
            canvas.drawText(
                text: batteryText,
                x: W * 0.955, y: H * 0.064,
                size: 19 * fs, weight: .bold,
                color: white, align: .right, monoDigits: true
            )
        }

        // 3. 左侧圆形速度仪表。
        let gx = W * 0.185
        let gy = H * 0.56
        let gr = max(58.0, min(W, H) * 0.205)
        let startDeg = -212.0
        let sweepDeg = 244.0
        canvas.fillCircle(cx: gx, cy: gy, radius: gr + 15 * fs, color: lc(8, 24, 58, 0.68))
        canvas.drawRadialGradient(
            cx: gx, cy: gy, radius: gr,
            colors: [lc(22, 96, 210, 0.28), lc(5, 18, 46, 0.65), lc(3, 10, 26, 0.9)],
            locations: [0.0, 0.68, 1.0]
        )
        canvas.drawArc(
            cx: gx, cy: gy, radius: gr + 7 * fs,
            startDeg: startDeg, endDeg: startDeg + sweepDeg,
            color: white.withAlpha(0.10), lineWidth: 9 * fs, cap: .round
        )
        canvas.drawArc(
            cx: gx, cy: gy, radius: gr - 2 * fs,
            startDeg: startDeg, endDeg: startDeg + sweepDeg,
            color: cyan.withAlpha(0.14), lineWidth: 4 * fs, cap: .round
        )
        let maxScale = max(snapshot.maxScaleKmh, 1.0)
        let speedFrac = min(max(snapshot.speedKmh / maxScale, 0.0), 1.0)
        if speedFrac > 0.004 {
            let activeEnd = startDeg + sweepDeg * speedFrac
            canvas.drawArc(
                cx: gx, cy: gy, radius: gr + 7 * fs,
                startDeg: startDeg, endDeg: activeEnd,
                color: deepBlue.withAlpha(0.42), lineWidth: 16 * fs, cap: .round
            )
            canvas.drawArc(
                cx: gx, cy: gy, radius: gr + 7 * fs,
                startDeg: startDeg, endDeg: activeEnd,
                color: cyan.withAlpha(0.96), lineWidth: 7 * fs, cap: .round
            )
        }
        // 仪表刻度点。
        for index in 0..<13 {
            let deg = (startDeg + sweepDeg * Double(index) / 12.0) * DASH_PI / 180.0
            let r0 = gr + 15 * fs
            let r1 = gr + (index % 3 == 0 ? 22.0 : 19.0) * fs
            let x0 = gx + cos(deg) * r0
            let y0 = gy + sin(deg) * r0
            let x1 = gx + cos(deg) * r1
            let y1 = gy + sin(deg) * r1
            canvas.drawLine(
                x1: x0, y1: y0, x2: x1, y2: y1,
                color: white.withAlpha(index % 3 == 0 ? 0.35 : 0.16),
                width: index % 3 == 0 ? 1.8 : 1.2
            )
        }
        let speedText = dashboardSpeedText(snapshot)
        canvas.drawText(
            text: speedText, x: gx, y: gy - 8 * fs,
            size: gr * 0.86, weight: .heavy, color: white,
            align: .center, monoDigits: true, glowColor: cyan.withAlpha(0.28)
        )
        canvas.drawText(
            text: "km/h", x: gx, y: gy + gr * 0.42,
            size: 14 * fs, weight: .semibold, color: softWhite,
            align: .center, kern: 1.0
        )
        let gear = snapshot.vehicleGear.displayLabel.isEmpty ? "--" : snapshot.vehicleGear.displayLabel
        let gearPill = DashRect(x: gx - 31 * fs, y: gy + gr * 0.62, width: 62 * fs, height: 26 * fs)
        canvas.drawPill(rect: gearPill, fill: deepBlue.withAlpha(0.35), stroke: cyan.withAlpha(0.55), radius: 13 * fs)
        canvas.drawText(
            text: gear, x: gx, y: gearPill.midY,
            size: 15 * fs, weight: .heavy, color: white, align: .center
        )

        // 4. 中央歌词舞台。
        let stageX = W * 0.315
        let stageW = W * 0.62
        let stageCenterX = stageX + stageW * 0.5
        let stageCenterY = H * 0.47
        let stageRect = DashRect(x: stageX, y: H * 0.13, width: stageW, height: H * 0.70)

        if state.lines.isEmpty {
            let message = state.statusText.isEmpty
                ? "在音乐页搜索并播放 QQ 音乐"
                : state.statusText
            let wrapped = lyricWrap(message, maxWidth: stageW * 0.90, fontSize: 28 * fs, maxLines: 3)
            let lineGap = 42 * fs
            let total = Double(max(1, wrapped.count) - 1) * lineGap
            for (idx, line) in wrapped.enumerated() {
                let y = stageCenterY - total * 0.5 + Double(idx) * lineGap
                canvas.drawText(
                    text: line, x: stageCenterX, y: y,
                    size: 28 * fs, weight: .semibold,
                    color: white.withAlpha(0.72), align: .center,
                    glowColor: cyan.withAlpha(0.10)
                )
            }
            if !state.trackTitle.isEmpty {
                canvas.drawText(
                    text: state.trackTitle,
                    x: stageCenterX, y: stageCenterY + 102 * fs,
                    size: 22 * fs, weight: .bold, color: cyan.withAlpha(0.9), align: .center
                )
            }
        } else {
            let safeIndex = max(0, min(state.activeLineIndex, state.lines.count - 1))
            let activeText = state.lines[safeIndex].text
            let activeFont = 40 * fs
            let activeLines = lyricWrap(activeText, maxWidth: stageW * 0.96, fontSize: activeFont, maxLines: 2)
            let activeLineGap = 51 * fs
            let activeH = Double(activeLines.count) * activeLineGap

            canvas.save()
            canvas.clipRect(rect: stageRect)

            // 上方更早的歌词（越远越淡）。
            for offset in [2, 1] {
                let idx = safeIndex - offset
                guard idx >= 0 else { continue }
                let text = lyricSingleLine(state.lines[idx].text, maxWidth: stageW * 0.90, fontSize: 23 * fs)
                let y = stageCenterY - activeH * 0.5 - Double(offset) * 36 * fs
                let alpha = offset == 1 ? 0.30 : 0.16
                canvas.drawText(
                    text: text, x: stageCenterX, y: y,
                    size: offset == 1 ? 24 * fs : 21 * fs,
                    weight: .semibold, color: white.withAlpha(alpha), align: .center
                )
            }

            // 当前句高亮显示（最多两行）。
            for (idx, line) in activeLines.enumerated() {
                let y = stageCenterY + (Double(idx) - Double(activeLines.count - 1) * 0.5) * activeLineGap
                canvas.drawText(
                    text: line, x: stageCenterX, y: y,
                    size: activeFont, weight: .heavy,
                    color: white, align: .center,
                    glowColor: cyan.withAlpha(0.44),
                    strokeColor: cyan.withAlpha(0.55),
                    strokeWidthPercent: 2.0
                )
            }

            // 下一句 / 下下句。
            for offset in [1, 2] {
                let idx = safeIndex + offset
                guard idx < state.lines.count else { continue }
                let text = lyricSingleLine(state.lines[idx].text, maxWidth: stageW * 0.90, fontSize: 23 * fs)
                let y = stageCenterY + activeH * 0.5 + Double(offset) * 36 * fs
                let alpha = offset == 1 ? 0.44 : 0.20
                canvas.drawText(
                    text: text, x: stageCenterX, y: y,
                    size: offset == 1 ? 24 * fs : 21 * fs,
                    weight: .semibold, color: white.withAlpha(alpha), align: .center
                )
            }
            canvas.restore()

            // 当前句进度细条（按 LRC 时间轴推进）。
            let progressW = min(stageW * 0.34, 240 * fs)
            let barY = stageCenterY + activeH * 0.5 + 79 * fs
            let barRect = DashRect(x: stageCenterX - progressW * 0.5, y: barY, width: progressW, height: 4 * fs)
            canvas.drawPill(rect: barRect, fill: white.withAlpha(0.10), stroke: white.withAlpha(0.0), radius: 2 * fs)
            let p = min(max(state.activeLineProgress, 0.0), 1.0)
            if p > 0.005 {
                canvas.drawPill(
                    rect: DashRect(x: barRect.x, y: barRect.y, width: progressW * p, height: barRect.height),
                    fill: cyan.withAlpha(0.95), stroke: cyan.withAlpha(0.0), radius: 2 * fs
                )
            }
        }

        // 5. 左下歌曲信息 + 底部状态。
        let infoX = W * 0.045
        let infoTitleY = H * 0.855
        if state.trackTitle.isEmpty {
            canvas.drawText(
                text: "QQ 音乐未播放", x: infoX, y: infoTitleY,
                size: 22 * fs, weight: .bold, color: softWhite, align: .left
            )
            canvas.drawText(
                text: "在音乐页搜索歌曲并播放",
                x: infoX, y: H * 0.92,
                size: 13 * fs, weight: .medium, color: dimWhite, align: .left
            )
        } else {
            let title = lyricSingleLine(state.trackTitle, maxWidth: W * 0.54, fontSize: 23 * fs)
            canvas.drawText(
                text: title, x: infoX, y: infoTitleY,
                size: 23 * fs, weight: .bold, color: white, align: .left
            )
            let subtitleParts = [state.artist, state.album].filter { !$0.isEmpty }
            let subtitle = lyricSingleLine(subtitleParts.joined(separator: " · "), maxWidth: W * 0.54, fontSize: 14 * fs)
            canvas.drawText(
                text: subtitle, x: infoX, y: H * 0.92,
                size: 14 * fs, weight: .medium, color: softWhite, align: .left
            )

            // 音源小徽标 + 播放状态。
            let badgeRect = DashRect(x: W * 0.045, y: H * 0.74, width: 66 * fs, height: 24 * fs)
            canvas.drawPill(rect: badgeRect, fill: lc(30, 198, 120, 0.18), stroke: lc(30, 220, 130, 0.55), radius: 12 * fs)
            canvas.drawText(
                text: "QQ音乐", x: badgeRect.midX, y: badgeRect.midY,
                size: 11.5 * fs, weight: .bold, color: lc(120, 236, 176), align: .center
            )
            if !state.isPlaying {
                let pauseRect = DashRect(x: W * 0.045 + 74 * fs, y: H * 0.74, width: 62 * fs, height: 24 * fs)
                canvas.drawPill(rect: pauseRect, fill: white.withAlpha(0.10), stroke: white.withAlpha(0.22), radius: 12 * fs)
                canvas.drawText(
                    text: "已暂停", x: pauseRect.midX, y: pauseRect.midY,
                    size: 11.5 * fs, weight: .semibold, color: softWhite, align: .center
                )
            }
        }

        // 右下角：小计里程与增程/极速。
        let tripKm = snapshot.vehicleTripDistanceKm ?? snapshot.tripDistanceKm
        let rightX = W * 0.955
        canvas.drawText(
            text: String(format: "%.1f km", tripKm),
            x: rightX, y: H * 0.855,
            size: 24 * fs, weight: .bold, color: white, align: .right, monoDigits: true
        )
        canvas.drawText(
            text: "当次里程",
            x: rightX, y: H * 0.92,
            size: 12 * fs, weight: .medium, color: dimWhite, align: .right
        )
        let maxSpd = String(format: "极速 %.0f km/h", snapshot.maxSpeedKmh)
        canvas.drawText(
            text: maxSpd, x: rightX, y: H * 0.755,
            size: 13 * fs, weight: .semibold, color: softWhite, align: .right
        )
    }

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
