//
// 粉虹虫洞.Theme.swift
//  NinebotDash
//
// Copyright (c) 2026 ppww0716 <https://github.com/ppww0716>
// SPDX-License-Identifier: GPL-3.0-only
//
// @ninebot-theme
// id: pinkwormhole
// swiftCase: pinkWormhole
// kotlinCase: PINK_WORMHOLE
// tier: community
// order: 1110
// name: 粉虹虫洞
// shortTag: 粉色六边形虫洞动态主题
// subtitle: 六边形虫洞隧道｜粉虹粒子流｜奇点脉冲｜四角流光框｜扰动指数指示器
// description: 社区投稿矢量动态主题。多层向内收缩六边形虫洞，内置粉色飘散粒子流；色彩随车速：低速柔粉→中速玫粉→高速艳红，满速四角边框红紫流光爆闪，中心奇点剧烈脉冲；新增虫洞扰动指数独立组件；完整兼容导航、TPMS胎压、全屏幕适配，无外部贴图。
// author: ppww0716
// authorUrl: https://github.com/ppww0716
// appearance: dark
// brands: all
// screens: all
// tags: scifi
// entry: drawPinkWormholeTheme
// reactive: true
// navigation: true
// mapBackdrop: true
// continuousDynamic: true
import Foundation
// MARK: 动画状态结构体（粒子相位、四角流光相位、扰动强度）
public final class PinkWormholeFXState {
    public var lastStamp: Double = -1.0
    public var tunnelPhase: Double = 0.0
    public var particlePhase: Double = 0.0
    public var cornerFlowPhase: Double = 0.0
    public var pulsePhase: Double = 0.0
    public var speedFrac: Double = 0.0
    public var redlineGlow: Double = 0.0
    public var powerOutFill: Double = 0.0
    public var powerRegFill: Double = 0.0
    public var disturbanceIndex: Double = 0.0
    public init() {}
}
/// 跨帧持久化主题动画状态，切换主题置空防止状态残留
private var _pinkWormholeFXShared: PinkWormholeFXState?
private func pinkWormholeFXInstance() -> PinkWormholeFXState {
    if let existing = _pinkWormholeFXShared {
        return existing
    }
    let fresh = PinkWormholeFXState()
    _pinkWormholeFXShared = fresh
    return fresh
}
/// 主题卸载清理静态状态
public func resetPinkWormholeFX() {
    _pinkWormholeFXShared = nil
}
// MARK: 调色板
public struct PinkWormholePalette: Equatable, Sendable {
    public let softPink: DashColor
    public let rosePink: DashColor
    public let hotRed: DashColor
    public let magentaPurple: DashColor
    public let starPale: DashColor
    public let particleGlow: DashColor
}
private func makePinkWormholePalette() -> PinkWormholePalette {
    return PinkWormholePalette(
        softPink: rgba(255.0, 200.0, 216.0),
        rosePink: rgba(255.0, 122.0, 160.0),
        hotRed: rgba(255.0, 21.0, 56.0),
        magentaPurple: rgba(204.0, 0.0, 255.0),
        starPale: rgba(255.0, 230.0, 238.0),
        particleGlow: rgba(255.0, 170.0, 200.0)
    )
}
private func makePinkWormholeThemePalette(wp: PinkWormholePalette) -> DashThemePalette {
    return DashThemePalette(
        isDark: true,
        bgPrimary: rgba(26.0, 11.0, 20.0),
        surfaceFill: rgba(32.0, 12.0, 24.0, 0.86),
        surfaceStroke: withAlpha(wp.softPink, 0.42),
        trackFill: rgba(255.0, 255.0, 255.0, 0.09),
        textPrimary: wp.starPale,
        textSecondary: rgba(255.0, 208.0, 224.0),
        textMuted: rgba(220.0, 160.0, 185.0),
        accentPrimary: wp.softPink,
        accentSecondary: wp.rosePink,
        accentWarn: wp.hotRed,
        accentDanger: wp.magentaPurple,
        accentRegen: rgba(120.0, 240.0, 180.0)
    )
}
/// 根据速度系数获取粉‑玫‑红‑紫热变色
private func wormholeHeatColor(_ t: Double, pal: PinkWormholePalette, alpha: Double = 1.0) -> DashColor {
    let x = dClamp(t, 0.0, 1.0)
    let c: DashColor
    if x < 0.33 {
        c = mixColor(pal.softPink, pal.rosePink, x / 0.33)
    } else if x < 0.66 {
        c = mixColor(pal.rosePink, pal.hotRed, (x - 0.33) / 0.33)
    } else {
        c = mixColor(pal.hotRed, pal.magentaPurple, (x - 0.66) / 0.34)
    }
    return withAlpha(c, alpha)
}
/// 绘制正六边形路径（区别原版八角闸门）
private func buildHexagonGatePath(cx: Double, cy: Double, radius: Double) -> DashPath {
    let path = DashPath()
    for i in 0..<6 {
        let ang = toDouble(i) * 2.0 * DASH_PI / 6.0 - DASH_PI * 0.5
        let px = cx + radius * dCos(ang)
        let py = cy + radius * dSin(ang)
        if i == 0 {
            path.moveTo(px,py)
        } else {
            path.lineTo(px, py)
        }
    }
    path.close()
    return path
}
/// 更新虫洞动画状态
public func updatePinkWormholeFX(
    fx: PinkWormholeFXState,
    s: TelemetrySnapshot,
    outputFrac: Double,
    regenFrac: Double
) {
    let now = snapshotClockSec(s)
    let dt = (fx.lastStamp > 0.0 && now > fx.lastStamp) ? (now - fx.lastStamp) : -1.0
    let snap = (dt <= 0.0 || dt > 2.0)
    let maxScale = dMax(40.0, s.maxScaleKmh)
    let speed = dMax(0.0, s.speedKmh)
    let targetSpeedFrac = dClamp(speed / maxScale, 0.0, 1.0)
    let targetOut = outputFrac
    let targetReg = regenFrac
    let speedHeat = dClamp((targetSpeedFrac - 0.75) / 0.25, 0.0, 1.0)
    let targetRedline = speedHeat
    // 扰动指数 = 速度占比 + 功率输出
    let targetDisturb = dClamp(targetSpeedFrac * 0.65 + targetOut * 0.45, 0.0, 1.0)
    if snap {
        fx.speedFrac = targetSpeedFrac
        fx.redlineGlow = targetRedline
        fx.powerOutFill = targetOut
        fx.powerRegFill = targetReg
        fx.disturbanceIndex = targetDisturb
        let seed = dAbs(now)
        fx.tunnelPhase = dRem(seed * 0.35, 1.0)
        fx.particlePhase = dRem(seed * 0.44 + 0.27, 1.0)
        fx.cornerFlowPhase = dRem(seed * 0.30 + 0.51, 1.0)
        fx.pulsePhase = dRem(seed * 0.55, 1.0)
    } else {
        let aSp = 1.0 - dExp(-dt / 0.06)
        fx.speedFrac += (targetSpeedFrac - fx.speedFrac) * aSp
        fx.redlineGlow += (targetRedline - fx.redlineGlow) * (1.0 - dExp(-dt / 0.1))
        fx.powerOutFill += (targetOut - fx.powerOutFill) * (1.0 - dExp(-dt / 0.05))
        fx.powerRegFill += (targetReg - fx.powerRegFill) * (1.0 - dExp(-dt / 0.06))
        fx.disturbanceIndex += (targetDisturb - fx.disturbanceIndex) * (1.0 - dExp(-dt / 0.09))
        let flowRate = 0.22 + 1.45 * fx.speedFrac + 0.75 * fx.powerOutFill
        fx.tunnelPhase = dRem(fx.tunnelPhase + flowRate * dt, 1.0)
        fx.particlePhase = dRem(fx.particlePhase + flowRate * 1.25 * dt, 1.0)
        fx.cornerFlowPhase = dRem(fx.cornerFlowPhase + flowRate * 0.85 * dt, 1.0)
        fx.pulsePhase = dRem(fx.pulsePhase + 1.1 * dt, 1.0)
    }
    fx.lastStamp = now
}
/// 绘制虫洞场景：六边形闸门 + 粉色向内粒子 + 四角流光边框
private func drawPinkWormholeScene(
    canvas: DashCanvas,
    coreCx: Double,
    coreCy: Double,
    stage: ResponsiveStage,
    ctx: DashThemeContext,
    wp: PinkWormholePalette,
    fx: PinkWormholeFXState,
    idleBreath: Double
) {
    let m = ctx.metrics
    let sp = ctx.screen
    let fullRect = DashRect(x: 0, y: 0, width: sp.width, height: sp.height)
    canvas.fillRect(rect: fullRect, color: rgba(22.0, 8.0, 17.0))
    let baseAccent = wormholeHeatColor(fx.speedFrac, pal: wp)
    let nebA = 0.20 + 0.32 * fx.disturbanceIndex + 0.06 * idleBreath
    canvas.drawRadialGradient(
        cx: coreCx, cy: coreCy, radius: sp.width * 0.52,
        colors: [withAlpha(baseAccent, nebA), withAlpha(wp.magentaPurple, nebA * 0.35), rgba(12.0, 4.0, 10.0, 0.0)],
        locations: [0.0, 0.45, 1.0]
    )
    let gateCount = 10
    let baseGateR = dMin(sp.width, sp.height) * 0.44
    for g in 0..<gateCount {
        let u = dRem(toDouble(g) / toDouble(gateCount) + fx.tunnelPhase, 1.0)
        let sc = 0.135 * dExp(u * 2.2)
        let r = baseGateR * sc
        let vis = dClamp(u / 0.18, 0, 1) * dClamp((1 - u) / 0.12, 0, 1)
        if vis > 0.01 {
            let path = buildHexagonGatePath(cx: coreCx, cy: coreCy, radius: r)
            let col = wormholeHeatColor(u * 0.72 + fx.speedFrac * 0.28, pal: wp)
            let alpha = vis * (0.30 + 0.48 * u) * (0.70 + 0.30 * fx.disturbanceIndex)
            let lw = mLine(m, 1.4 + 1.8 * u)
            canvas.strokePath(path: path, color: withAlpha(col, dMin(0.95, alpha)), lineWidth: lw, cap: DashLineCap.butt, join: DashLineJoin.miter, dash: nil)
        }
    }
    // 向内飘散粉色粒子
    for i in 0..<36 {
        let theta = hashUnit(i, 19) * 2.0 * DASH_PI
        let laneSpd = 0.55 + 0.50 * hashUnit(i, 31)
        let u = dRem(hashUnit(i, 41) + fx.particlePhase * laneSpd, 1.0)
        let r0 = mPx(m, 32.0) * dExp(u * 2.40)
        let particleLen = mPx(m, 4.0 + 22.0 * u + 65.0 * u * fx.disturbanceIndex)
        let pAlpha = dClamp((u - 0.07) / 0.20, 0, 1) * dClamp((1.0 - u) / 0.09, 0, 1) * (0.30 + 0.55 * u)
        if pAlpha > 0.02 {
            let x1 = coreCx + dCos(theta) * r0
            let y1 = coreCy + dSin(theta) * r0
            let x2 = coreCx + dCos(theta) * (r0 + particleLen)
            let y2 = coreCy + dSin(theta) * (r0 + particleLen)
            canvas.drawLine(x1: x1, y1: y1, x2: x2, y2: y2,
                            color: withAlpha(wp.particleGlow, pAlpha),
                            width: mLine(m, 1.2 + 1.1 * u), cap: DashLineCap.round)
        }
    }
    // 奇点呼吸脉冲光晕
    let pulseFx = 0.5 + 0.5 * dSin(fx.pulsePhase * 2.0 * DASH_PI)
    let pulseBlend = dLerp(idleBreath, pulseFx, 0.85)
    let pulseScale = 0.75 + 0.25 * pulseBlend
    let singularityR = mPx(m, 22.0) * pulseScale * (0.6 + 0.4 * fx.disturbanceIndex)
    canvas.drawRadialGradient(cx: coreCx, cy: coreCy, radius: singularityR,
        colors: [withAlpha(wp.magentaPurple, 0.72), withAlpha(baseAccent, 0.22), rgba(0, 0, 0, 0)],
        locations: [0.0, 0.35, 1.0])
    // 四角流光框，高速才显现
    if fx.redlineGlow > 0.15 {
        let cornerSize = mWx(m, 80.0)
        let flowOff = fx.cornerFlowPhase * cornerSize
        let cornerCol = wormholeHeatColor(fx.redlineGlow, pal: wp, alpha: 0.65)
        // 左上
        canvas.drawLine(x1: fullRect.minX, y1: fullRect.minY + flowOff, x2: fullRect.minX, y2: fullRect.minY + cornerSize, color: cornerCol, width: mLine(m, 2.2), cap: DashLineCap.round)
        canvas.drawLine(x1: fullRect.minX, y1: fullRect.minY, x2: fullRect.minX + cornerSize, y2: fullRect.minY, color: cornerCol, width: mLine(m, 2.2), cap: DashLineCap.round)
        // 右上
        canvas.drawLine(x1: fullRect.maxX, y1: fullRect.minY + flowOff, x2: fullRect.maxX, y2: fullRect.minY + cornerSize, color: cornerCol, width: mLine(m, 2.2), cap: DashLineCap.round)
        canvas.drawLine(x1: fullRect.maxX - cornerSize, y1: fullRect.minY, x2: fullRect.maxX, y2: fullRect.minY, color: cornerCol, width: mLine(m, 2.2), cap: DashLineCap.round)
        // 左下
        canvas.drawLine(x1: fullRect.minX, y1: fullRect.maxY - flowOff, x2: fullRect.minX, y2: fullRect.maxY - cornerSize, color: cornerCol, width: mLine(m, 2.2), cap: DashLineCap.round)
        canvas.drawLine(x1: fullRect.minX, y1: fullRect.maxY, x2: fullRect.minX + cornerSize, y2: fullRect.maxY, color: cornerCol, width: mLine(m, 2.2), cap: DashLineCap.round)
        // 右下
        canvas.drawLine(x1: fullRect.maxX, y1: fullRect.maxY - flowOff, x2: fullRect.maxX, y2: fullRect.maxY - cornerSize, color: cornerCol, width: mLine(m, 2.2), cap: DashLineCap.round)
        canvas.drawLine(x1: fullRect.maxX - cornerSize, y1: fullRect.maxY, x2: fullRect.maxX, y2: fullRect.maxY, color: cornerCol, width: mLine(m, 2.2), cap: DashLineCap.round)
    }
    // 底部半透明遮罩，保证文字可读
    let veilTop = stage.midLoadSlot.rect.minY - mHy(m, 8.0)
    canvas.fillLinearGradient(
        rect: DashRect(x: 0, y: veilTop, width: sp.width, height: dMax(20.0, stage.workRect.maxY - veilTop)),
        x1: fullRect.midX, y1: veilTop, x2: fullRect.midX, y2: stage.workRect.maxY,
        colors: [rgba(10.0, 4.0, 8.0, 0.0), rgba(14.0, 5.0, 11.0, 0.70), rgba(8.0, 3.0, 6.0, 0.85)],
        locations: [0.0, 0.40, 1.0]
    )
}
/// 中心速度UI + 新增右上角虫洞扰动指数指示器
private func drawPinkWormholeSpeedCore(
    canvas: DashCanvas,
    cx: Double,
    cy: Double,
    arcR: Double,
    stage: ResponsiveStage,
    ctx: DashThemeContext,
    wp: PinkWormholePalette,
    pal: DashThemePalette,
    fx: PinkWormholeFXState,
    s: TelemetrySnapshot
) {
    let m = ctx.metrics
    let accent = wormholeHeatColor(fx.speedFrac, pal: wp)
    let rs = arcR / 136.0
    canvas.drawRadialGradient(
        cx: cx, cy: cy, radius: arcR * 0.96,
        colors: [rgba(18.0, 7.0, 14.0, 0.85), rgba(18.0, 7.0, 14.0, 0.60), rgba(18.0, 7.0, 14.0, 0.0)],
        locations: [0.0, 0.60, 0.0])
    // 顶部时间
    let crownY = stage.workRect.minY + mHy(m, 24.0)
    let wingOut = mWx(m, 64.0)
    let wingIn = mWx(m, 34.0)
    canvas.drawLine(x1: cx - wingOut, y1: crownY, x2: cx - wingIn, y2: crownY, color: withAlpha(accent, 0.60), width: mLine(m, 1.7), cap: DashLineCap.round)
    canvas.drawLine(x1: cx + wingIn, y1: crownY, x2: cx + wingOut, y2: crownY, color: withAlpha(accent, 0.60), width: mLine(m, 1.7), cap: DashLineCap.round)
    canvas.drawText(text: snapshotClockText(s), x: cx, y: crownY, size: mSp(m, 20.0), weight: DashFontWeight.heavy, color: wp.starPale, align: DashTextAlign.center, monoDigits: true, glowColor: withAlpha(accent, 0.42))
    // 【独有组件：虫洞扰动指数，右上角｜导航弹出自动隐藏】
    if stage.navMixEase < 0.1 {
        let disturbX = stage.upperFreeRect.maxX - mWx(m, 24.0)
        let disturbY = stage.workRect.minY + mHy(m, 24.0)
        let disturbValText = String(format: "%.0f%%", fx.disturbanceIndex * 100.0)
        canvas.drawText(text: "扰动指数", x: disturbX, y: disturbY - mHy(m, 10.0), size: mSp(m, 11.5), weight: DashFontWeight.bold, color: withAlpha(pal.textMuted, 0.85), align: DashTextAlign.right)
        canvas.drawText(text: disturbValText, x: disturbX, y: disturbY, size: mSp(m, 16.0), weight: DashFontWeight.heavy, color: wormholeHeatColor(fx.disturbanceIndex, pal: wp), align: DashTextAlign.right, monoDigits: true)
    }
    // 速度弧形进度条
    let arcSweep = 76.0
    let leftStart = 142.0
    let leftEnd = 218.0
    let rightStart = -38.0
    let rightEnd = 38.0
    let arcW = dMax(4.0, 7.8 * rs)
    canvas.drawArc(cx: cx, cy: cy, radius: arcR, startDeg: leftStart, endDeg: leftEnd, color: rgba(255, 255, 255, 0.09), lineWidth: arcW, cap: DashLineCap.butt)
    canvas.drawArc(cx: cx, cy: cy, radius: arcR, startDeg: rightStart, endDeg: rightEnd, color: rgba(255, 255, 255, 0.09), lineWidth: arcW, cap: DashLineCap.butt)
    let bands = 18
    let bandDeg = arcSweep / toDouble(bands)
    let filledBands = fx.speedFrac * toDouble(bands)
    if filledBands > 0.02 {
        for b in 0..<bands {
            let fill = dClamp(filledBands - toDouble(b), 0, 1)
            if fill > 0.01 {
                let t = (toDouble(b) + fill) / toDouble(bands)
                let c = wormholeHeatColor(t, pal: wp)
                let la0 = leftStart + toDouble(b) * bandDeg
                let la1 = la0 + bandDeg * fill + 0.3
                let ra1 = rightEnd - toDouble(b) * bandDeg
                let ra0 = ra1 - bandDeg * fill - 0.3
                canvas.drawArc(cx: cx, cy: cy, radius: arcR, startDeg: la0, endDeg: la1, color: withAlpha(lightenColor(c, 0.16), 0.94 * fill), lineWidth: arcW, cap: DashLineCap.butt)
                canvas.drawArc(cx: cx, cy: cy, radius: arcR, startDeg: ra0, endDeg: ra1, color: withAlpha(lightenColor(c, 0.16), 0.94 * fill), lineWidth: arcW, cap: DashLineCap.butt)
            }
        }
    }
    // 大号速度数字
    let speedNum = "\(iMax(0, roundInt(s.speedKmh)))"
    let basePt = strLen(speedNum) >= 3 ? 94.0 : 122.0
    let digitSz = dMax(mSp(m, 40.0), basePt * rs)
    let bottomTint = fx.redlineGlow > 0.20
        ? mixColor(rgba(255.0, 220.0, 230.0), wp.magentaPurple, fx.redlineGlow)
        : mixColor(rgba(255.0, 222.0, 232.0), lightenColor(accent, 0.52), 0.34 + 0.32 * fx.disturbanceIndex)
    let speedGlow = withAlpha(fx.redlineGlow > 0.25 ? wp.hotRed : accent, 0.50 + 0.22 * fx.disturbanceIndex)
    canvas.drawGradientText(
        text: speedNum,
        x: cx, y: cy - 2.0 * rs,
        size: digitSz,
        colors: [rgba(255, 255, 255), rgba(255, 242, 246), bottomTint],
        glowColor: speedGlow,
        skew: 0.07,
        align: DashTextAlign.center,
        kern: 0.0,
        horizontal: false
    )
    canvas.drawText(text: "KM/H", x: cx, y: cy + 56.0 * rs, size: mSp(m, 13.0), weight: DashFontWeight.heavy, color: mixColor(pal.textMuted, wp.starPale, 0.36), align: DashTextAlign.center, glowColor: withAlpha(accent, 0.32), kern: mPx(m, 3.0))
}
/// 粉虹主题功率推进单元格条
private func drawPinkWormholeThrusterBar(
    canvas: DashCanvas,
    stage: ResponsiveStage,
    ctx: DashThemeContext,
    wp: PinkWormholePalette,
    pal: DashThemePalette,
    fx: PinkWormholeFXState
) {
    let m = ctx.metrics
    let band = stage.midLoadSlot.rect
    let leftPillW = mWx(m, 42.0)
    let rightPillW = mWx(m, 70.0)
    let outerX = band.minX + leftPillW + mWx(m, 8.0)
    let outerW = dMax(80.0, band.width - leftPillW - rightPillW - mWx(m, 16.0))
    let outerH = dClamp(band.height * 0.33, mHy(m, 21.0), mHy(m, 32.0))
    let outerY = band.minY + mHy(m, 10.0)
    let outerRect = DashRect(x: outerX, y: outerY, width: outerW, height: outerH)
    let pad = mWx(m, 2.0)
    let cellY = outerRect.minY + mHy(m, 4.0)
    let cellH = dMax(6.0, outerRect.height - mHy(m, 8.0))
    let zeroX = outerRect.minX + outerRect.width * 0.20
    // 回收单元格
    let regCells = 6
    let regGap = mWx(m, 2.7)
    let regRightEdge = zeroX - mWx(m, 6.0)
    let regSpan = dMax(18.0, regRightEdge - (outerRect.minX + pad))
    let regCellW = dMax(2.0, (regSpan - regGap * toDouble(regCells - 1)) / toDouble(regCells))
    let regExact = fx.powerRegFill * toDouble(regCells)
    for i in 0..<regCells {
        let xR = regRightEdge - toDouble(i) * (regCellW + regGap)
        let rect = DashRect(x: xR - regCellW, y: cellY, width: regCellW, height: cellH)
        let path = DashPath()
        path.addRoundedRect(rect, mPx(m, 2.0))
        let fill = dClamp(regExact - toDouble(i), 0, 1)
        if fill > 0.02 {
            canvas.fillPath(path: path, color: withAlpha(pal.accentRegen, 0.30 + 0.66 * fill))
        } else {
            canvas.fillPath(path: path, color: withAlpha(pal.accentRegen, 0.12))
        }
    }
    // 输出单元格：粉虹渐变
    let outX0 = zeroX + mWx(m, 6.0)
    let outCells = 24
    let outGap = mWx(m, 2.5)
    let outSpan = dMax(40.0, (outerRect.maxX - pad) - outX0)
    let outCellW = dMax(2.0, (outSpan - outGap * toDouble(outCells - 1)) / toDouble(outCells))
    let outExact = fx.powerOutFill * toDouble(outCells)
    for i in 0..<outCells {
        let t = toDouble(i + 1) / toDouble(outCells)
        let x = outX0 + toDouble(i) * (outCellW + outGap)
        let rect = DashRect(x: x, y: cellY, width: outCellW, height: cellH)
        let path = DashPath()
        path.addRoundedRect(rect, mPx(m, 2.0))
        let fill = dClamp(outExact - toDouble(i), 0, 1)
        if fill > 0.02 {
            let c = wormholeHeatColor(t, pal: wp)
            canvas.fillPath(path: path, color: withAlpha(lightenColor(c, 0.14), 0.26 + 0.70 * fill))
        } else {
            canvas.fillPath(path: path, color: rgba(255, 255, 255, 0.08))
        }
    }
    canvas.drawLine(x1: zeroX, y1: outerRect.minY + 2.0, x2: zeroX, y2: outerRect.maxY - 2.0, color: wp.starPale, width: mLine(m, 2.4), cap: DashLineCap.round)
    canvas.drawText(text: "制动", x: band.minX + leftPillW * 0.5, y: outerRect.midY, size: mSp(m, 12.0), weight: DashFontWeight.bold, color: pal.accentRegen, align: DashTextAlign.center)
    canvas.drawText(text: "输出", x: outerRect.maxX + mWx(m, 8.0) + rightPillW * 0.5, y: outerRect.midY, size: mSp(m, 12.0), weight: DashFontWeight.bold, color: wp.starPale, align: DashTextAlign.center)
    if fx.powerOutFill > 0.03 {
        let headX = outX0 + fx.powerOutFill * outSpan
        let headCol = wormholeHeatColor(fx.powerOutFill, pal: wp)
        canvas.drawRadialGlow(cx: headX, cy: outerRect.midY, radius: mPx(m, 14.0 + 13.0 * fx.powerOutFill), innerColor: withAlpha(lightenColor(headCol, 0.42), 0.70), outerColor: withAlpha(headCol, 0.0))
    }
}
/// 底部遥测面板，粉虹配色
private func drawPinkWormholeTelemetryDeck(
    canvas: DashCanvas,
    stage: ResponsiveStage,
    ctx: DashThemeContext,
    wp: PinkWormholePalette,
    pal: DashThemePalette
) {
    let m = ctx.metrics
    let s = ctx.s
    let bat = ctx.battery
    let leftWingL = stage.lowerLeftSlot.rect.minX + mWx(m, 6.0)
    let rightWingR = stage.lowerRightSlot.rect.maxX - mWx(m, 6.0)
    let totalSpan = dMax(160.0, rightWingR - leftWingL)
    let wingW = dMin(totalSpan * 0.29, mWx(m, 210.0))
    let leftWingR = leftWingL + wingW
    let rightWingL = rightWingR - wingW
    let deckTop = stage.midLoadSlot.rect.minY + mHy(m, 54.0)
    let labelY = deckTop + mHy(m, 18.0)
    let bigValY = deckTop + mHy(m, 46.0)
    let barY = stage.lowerLeftSlot.rect.maxY - mHy(m, 32.0)
    let subRowY = stage.lowerLeftSlot.rect.maxY - mHy(m, 10.0)
    let tripKm = dMax(0.0, s.displayedTripDistanceKm)
    canvas.drawText(text: "本次里程", x: leftWingL, y: labelY, size: mSp(m, 12.0), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.left)
    canvas.drawText(text: "\(fmt1(tripKm)) km", x: leftWingL, y: bigValY, size: mSp(m, 22.0), weight: DashFontWeight.heavy, color: wp.starPale, align: DashTextAlign.left, monoDigits: true)
    canvas.drawText(text: "本次极速", x: leftWingR, y: labelY, size: mSp(m, 12.0), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.right)
    canvas.drawText(text: fmt1(dMax(0.0, s.maxSpeedKmh)), x: leftWingR, y: bigValY, size: mSp(m, 22.0), weight: DashFontWeight.heavy, color: wp.rosePink, align: DashTextAlign.right, monoDigits: true)
    canvas.drawLine(x1: leftWingL, y1: barY, x2: leftWingR, y2: barY, color: withAlpha(wp.rosePink, 0.26), width: mLine(m, 1.9), cap: DashLineCap.round)
    // 【新增 TPMS胎压组件，无边框】
    let tpRect = DashRect(x: leftWingL, y: barY + mHy(m, 5.0), width: dMax(wingW, mWx(m, 214.0)), height: mHy(m, 25.0))
    drawTirePressureWidget(canvas: canvas, rect: tpRect, ctx: ctx, pal: pal, showFrame: false)
    // 右侧电池信息
    let batLabel: String
    let batValStr: String
    let batColor: DashColor
    if bat.hasData {
        batLabel = bat.tag
        if let p = bat.percent {
            batValStr = bat.percentText
            batColor = p <= 20 ? wp.hotRed : (p <= 45 ? wp.rosePink : wp.softPink)
        } else if let vt = bat.voltageText {
            batValStr = vt
            batColor = wp.softPink
        } else {
            batValStr = "--"
            batColor = pal.textMuted
        }
    } else {
        batLabel = "满刻度"
        batValStr = "\(roundInt(dMax(40.0, s.maxScaleKmh)))"
        batColor = wp.softPink
    }
    canvas.drawText(text: batLabel, x: rightWingL, y: labelY, size: mSp(m, 12.0), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.left)
    canvas.drawText(text: batValStr, x: rightWingL, y: bigValY, size: mSp(m, strLen(batValStr) >= 5 ? 19.5 : 22.0), weight: DashFontWeight.heavy, color: batColor, align: DashTextAlign.left, monoDigits: true, glowColor: withAlpha(batColor, 0.30))
    let barRect = DashRect(x: rightWingL, y: barY - mHy(m, 3.0), width: wingW, height: mHy(m, 5.2))
    canvas.drawPill(rect: barRect, fill: rgba(255,255,255,0.09), stroke: rgba(255,255,255,0.09), radius: mPx(m, 2.6))
    if bat.hasData, let pct = bat.percent {
        let frac = dClamp(toDouble(pct)/100.0,0,1)
        let fw = dMax(6.0, barRect.width * frac)
        let fillRect = DashRect(x: barRect.minX, y: barRect.minY, width: fw, height: barRect.height)
        canvas.drawPill(rect: fillRect, fill: batColor, stroke: batColor, radius: mPx(m, 2.6))
    }
    // 航向信息
    canvas.drawText(text: "航向方位", x: rightWingL, y: subRowY, size: mSp(m, 11.5), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.left)
    canvas.drawText(text: "\(s.compassLabel) \(fmtDeg3(s.headingDegrees))°", x: rightWingR, y: subRowY, size: mSp(m, 13.5), weight: DashFontWeight.heavy, color: wp.starPale, align: DashTextAlign.right, monoDigits: true)
}
/// 主题总入口
public func drawPinkWormholeTheme(
    canvas: DashCanvas,
    powerFX: PowerFXState,
    reactiveFX: ReactiveThemeState,
    s: TelemetrySnapshot
) {
    let ctx = beginReactiveThemeFrame(themeKey:"pinkwormhole",canvas:canvas,state:reactiveFX,powerFX:powerFX,s:s)
    let wp = makePinkWormholePalette()
    let pal = makePinkWormholeThemePalette(wp:wp)
    let stage = resolveResponsiveStage(ctx:ctx, policy:UpperLayoutPolicy.expandHeroWhenNoNav)
    let fx = pinkWormholeFXInstance()
    updatePinkWormholeFX(fx: fx, s:s, outputFrac: ctx.fx.loadOutFrac, regenFrac: ctx.fx.loadRegenFrac)
    let idleBreath = 0.5 + 0.5 * dSin(ctx.now * 2.0 * DASH_PI * 0.55)
    let hero = stage.upperHeroSlot.rect
    let arcR = dMax(50.0, dMin(hero.width*0.34, hero.height*0.58))
    let arcMargin = arcR + mWx(ctx.metrics,16.0)
    let desiredCoreX = dLerp(stage.workRect.midX, hero.midX, stage.navMixEase)
    let coreCx = hero.width > arcMargin * 2.0 ? dClamp(desiredCoreX, hero.minX + arcMargin, hero.maxX - arcMargin) : hero.midX
    let coreCy = hero.minY + hero.height*0.56
    drawPinkWormholeScene(canvas:canvas,coreCx:coreCx,coreCy:coreCy,stage:stage,ctx:ctx,wp:wp,fx:fx,idleBreath:idleBreath)
    canvas.save()
    canvas.clipOutKeepouts()
    drawNavViewportWidget(canvas:canvas,slot:stage.navSlot,slideOffsetX:stage.navSlideOffsetX,ctx:ctx,pal:pal,frameStyle:.seamlessVignette)
    drawPinkWormholeSpeedCore(canvas:canvas,cx:coreCx,cy:coreCy,arcR:arcR,stage:stage,ctx:ctx,wp:wp,pal:pal,fx:fx,s:s)
    drawPinkWormholeThrusterBar(canvas:canvas,stage:stage,ctx:ctx,wp:wp,pal:pal,fx:fx)
    drawPinkWormholeTelemetryDeck(canvas:canvas,stage:stage,ctx:ctx,wp:wp,pal:pal)
    canvas.restore()
}
