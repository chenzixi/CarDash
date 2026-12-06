// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

#if os(iOS)
import SwiftUI

/// 液态玻璃（Liquid Glass）观感的纯 SwiftUI 复刻。
///
/// 工程部署目标是 iOS 16、CI 跑在 Xcode 16 上，用不了 iOS 26 的 `glassEffect`，
/// 所以这里手工叠出液态玻璃的四层质感：
/// 1. 背景 `ultraThinMaterial` 毛玻璃，透出后面的內容；
/// 2. 上亮下暗的折射渐变，模拟玻璃厚度带来的光线弯折；
/// 3. 顶缘镜面高光 + 内圈反光带，给边缘一条会「发亮」的棱；
/// 4. 主题色的环境光溢散，让玻璃看起来有颜色、不是一块灰。
struct LiquidGlassBarBackground<S: InsettableShape>: View {
    var shape: S
    var accent: Color = .white
    /// 玻璃厚度感的强度，Tab 栏用 1.0，小控件可以调低。
    var depth: Double = 1.0

    var body: some View {
        ZStack {
            shape.fill(.ultraThinMaterial)

            shape.fill(
                LinearGradient(
                    stops: [
                        .init(color: .white.opacity(0.30 * depth), location: 0.0),
                        .init(color: .white.opacity(0.06 * depth), location: 0.38),
                        .init(color: .black.opacity(0.04 * depth), location: 0.72),
                        .init(color: .black.opacity(0.16 * depth), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )

            shape.fill(
                RadialGradient(
                    colors: [
                        accent.opacity(0.24 * depth),
                        accent.opacity(0.05 * depth),
                        .clear
                    ],
                    center: .topLeading,
                    startRadius: 1,
                    endRadius: 240
                )
            )

            // 顶缘镜面弧光：左上最亮，向下与向右衰减。
            shape.strokeBorder(
                LinearGradient(
                    colors: [
                        .white.opacity(0.88 * depth),
                        .white.opacity(0.26 * depth),
                        .white.opacity(0.05),
                        .white.opacity(0.34 * depth)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1
            )

            // 内侧反光带：贴着上边缘的一条扩散亮带。
            shape.inset(by: 1.2).stroke(
                LinearGradient(
                    colors: [.white.opacity(0.30 * depth), .clear],
                    startPoint: .top,
                    endPoint: .center
                ),
                lineWidth: 1
            )
        }
        .compositingGroup()
        .shadow(color: Color.black.opacity(0.18), radius: 18, y: 8)
        .shadow(color: accent.opacity(0.18 * depth), radius: 22, y: 2)
    }
}

/// 选中态玻璃胶囊：主题色填充 + 左上高光 + 边缘亮棱 + 同色投影。
struct LiquidGlassPill<S: InsettableShape>: View {
    var shape: S
    var tint: Color

    var body: some View {
        ZStack {
            shape.fill(
                LinearGradient(
                    colors: [tint.opacity(0.98), tint.opacity(0.76)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            shape.fill(
                RadialGradient(
                    colors: [.white.opacity(0.42), .white.opacity(0.04), .clear],
                    center: .topLeading,
                    startRadius: 1,
                    endRadius: 96
                )
            )
            shape.fill(
                LinearGradient(
                    colors: [.black.opacity(0.10), .clear],
                    startPoint: .bottom,
                    endPoint: .center
                )
            )
            shape.strokeBorder(
                LinearGradient(
                    colors: [
                        .white.opacity(0.62),
                        .white.opacity(0.10),
                        .black.opacity(0.16)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 1
            )
        }
        .compositingGroup()
        .shadow(color: tint.opacity(0.42), radius: 12, y: 4)
    }
}

/// 优先用系统原生 Liquid Glass（iOS 26+），老系统回落到自绘复刻。
///
/// 原生版本由系统负责材质采样、触摸高光与形状融合，观感和动效都是官方的；
/// 低版本走 `LiquidGlassBarBackground`，保证 iOS 16 上不塌。
struct AdaptiveGlassBackground<S: InsettableShape>: ViewModifier {
    var shape: S
    var accent: Color
    var depth: Double

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: shape)
        } else {
            content.background {
                LiquidGlassBarBackground(shape: shape, accent: accent, depth: depth)
            }
        }
    }
}

extension View {
    /// 玻璃底板：iOS 26+ 用原生 `glassEffect`，否则用自绘近似。
    func adaptiveGlassSurface<S: InsettableShape>(
        _ shape: S,
        accent: Color,
        depth: Double = 1
    ) -> some View {
        modifier(AdaptiveGlassBackground(shape: shape, accent: accent, depth: depth))
    }
}

/// 在玻璃上滑动的一束光，切换 Tab 时扫过，模拟液体的流动。
struct LiquidGlassSheen: View {
    var progress: CGFloat

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let band = width * 0.34
            LinearGradient(
                colors: [.clear, .white.opacity(0.16), .clear],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: band, height: geo.size.height * 1.6)
            .blur(radius: 7)
            .rotationEffect(.degrees(14))
            .offset(x: -band * 0.4 + (width + band) * progress, y: -geo.size.height * 0.3)
            .allowsHitTesting(false)
        }
    }
}

#endif
