// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// 由轮胎规格（如 `90/90-12`、`120/70-12`、`3.00-10`）换算成滚动周长。
///
/// 外径 = 轮辋直径 + 2 × 胎侧高度：
/// - 公制：胎宽 90 mm、扁平比 90% → 胎侧 81 mm
/// - 英制：3.00-10 表示宽 3.00 英寸、扁平比 100%
///
/// 结果按 `π × 外径` 计算，单位米。计算的是名义尺寸，实际周长会因胎压、磨损、
/// 花纹差异有 1%~3% 偏差，需要更精确请用 GPS 校准。
public enum TireSizeCalculator {
    /// 解析轮胎规格并返回周长（米）；格式不合法时返回 nil。
    public static func circumferenceMeters(from raw: String) -> Double? {
        let text = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "×", with: "/")
            .replacingOccurrences(of: "*", with: "/")
        guard !text.isEmpty else { return nil }

        // 轮辋直径：最后一段数字，单位英寸
        let dashParts = text.split(separator: "-")
        guard dashParts.count == 2,
              let rimInch = Double(dashParts[1]),
              rimInch >= 6, rimInch <= 21 else { return nil }

        let frontParts = dashParts[0].split(separator: "/")
        guard let widthValue = Double(frontParts[0]), widthValue > 0 else { return nil }

        let widthMM: Double
        let aspectRatio: Double
        if frontParts.count >= 2, let aspect = Double(frontParts[1]), aspect > 0 {
            // 公制：宽 mm / 扁平比 %
            widthMM = widthValue
            aspectRatio = aspect / 100.0
        } else if widthValue < 20 {
            // 英制：宽 3.00 英寸，扁平比按 100%
            widthMM = widthValue * 25.4
            aspectRatio = 1.0
        } else {
            // 只写宽度（如 90-12）按 100% 扁平比
            widthMM = widthValue
            aspectRatio = 1.0
        }

        let rimMM = rimInch * 25.4
        let outerMM = rimMM + widthMM * aspectRatio * 2
        let circumference = Double.pi * outerMM / 1000.0
        guard circumference >= 0.8, circumference <= 2.6 else { return nil }
        return circumference
    }

    /// 常见踏板车 / 电摩轮胎规格（10–14 寸），设置页下拉选择用。
    public static let presetSizes: [String] = [
        "3.00-10", "3.50-10", "90/90-10", "100/90-10", "110/90-10", "120/70-10",
        "90/90-12", "100/90-12", "110/70-12", "120/70-12", "130/70-12",
        "110/70-13", "120/70-13", "130/70-13",
        "80/90-14", "90/90-14", "100/80-14", "110/70-14", "120/70-14"
    ]

    /// 常见规格的展示串，用于 UI 占位提示。
    public static let exampleHint = "90/90-12、120/70-12、3.00-10"
}
