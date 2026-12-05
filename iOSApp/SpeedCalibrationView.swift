// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

#if os(iOS)
import SwiftUI

#if canImport(NinebotDashCore)
import NinebotDashCore
#endif

/// GPS 速度校准：用 GPS 真值反推车速换算系数，替代凭感觉拖百分比。
struct SpeedCalibrationView: View {
    @ObservedObject var controller: DashboardController
    @Environment(\.dismiss) private var dismiss

    private var session: SpeedCalibrationSession { controller.speedCalibration }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    modePicker
                    liveCompare
                    progressCard
                    coefficientCard
                    actionButtons
                    noteCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(DS.bg.ignoresSafeArea())
            .onAppear {
                if !session.isRunning {
                    controller.prepareSpeedCalibration(mode: session.mode)
                }
            }
            .navigationTitle("车速与周长校准")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") {
                        if session.isRunning { controller.cancelSpeedCalibration() }
                        dismiss()
                    }
                }
            }
        }
    }

    // MARK: - Sections

    private var modePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("", selection: Binding(
                get: { session.mode },
                set: { mode in
                    guard !session.isRunning else { return }
                    controller.prepareSpeedCalibration(mode: mode)
                }
            )) {
                ForEach(SpeedCalibrationSession.Mode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .disabled(session.isRunning)

            Text(session.mode.subtitle)
                .font(.caption2)
                .foregroundStyle(DS.textTertiary)
        }
    }

    private var liveCompare: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("实时对比")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(DS.textSecondary)
                Text("BLE 车速 vs 手机 GPS")
                    .font(.caption2)
                    .foregroundStyle(DS.textTertiary)
                Spacer()
                Text(session.hasBLESpeed ? "BLE 已接管" : "BLE 未接管")
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill((session.hasBLESpeed ? DS.green : DS.amber).opacity(0.16)))
                    .foregroundStyle(session.hasBLESpeed ? DS.green : DS.amber)
            }
            HStack(spacing: 10) {
                compareCell(
                    title: "仪表车速",
                    value: String(format: "%.1f", session.lastBleKmh),
                    sub: "km/h",
                    tint: DS.accentText,
                    border: DS.accent.opacity(0.35)
                )
                compareCell(
                    title: "手机 GPS 速度",
                    value: String(format: "%.1f", session.lastGpsKmh),
                    sub: gpsSubtitle,
                    tint: DS.green,
                    border: DS.green.opacity(0.3)
                )
            }
            if !session.hasGPSFix {
                Label("暂无 GPS 定位，校准需要开阔天空，隧道 / 地下车库无效", systemImage: "location.slash")
                    .font(.caption2)
                    .foregroundStyle(DS.amber)
            }
        }
        .padding(12)
        .background(cardBackground)
    }

    private var gpsSubtitle: String {
        guard session.lastGpsAccuracy > 0 else { return "km/h · 精度 --" }
        return String(format: "km/h · 精度 ±%.0f m", session.lastGpsAccuracy)
    }

    private func compareCell(title: String, value: String, sub: String, tint: Color, border: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(DS.textTertiary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text("km/h")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(DS.textTertiary)
            }
            Text(sub)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(DS.textTertiary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: DS.innerRadius, style: .continuous)
                .fill(DS.surfaceHigh.opacity(0.5))
                .overlay(
                    RoundedRectangle(cornerRadius: DS.innerRadius, style: .continuous)
                        .stroke(border, lineWidth: 1)
                )
        )
    }

    private var progressCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(session.isRunning ? String(format: "%.0f", session.distanceRemainingMeters) : String(format: "%.0f", session.mode.targetDistanceKm * 1000))
                    .font(.system(size: 40, weight: .heavy, design: .rounded))
                    .foregroundStyle(DS.textPrimary)
                Text("/ \(Int(session.mode.targetDistanceKm * 1000)) m")
                    .font(.caption)
                    .foregroundStyle(DS.textTertiary)
                Spacer()
                Text(session.isRunning ? "采集中" : "未开始")
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill((session.isRunning ? DS.accent : DS.textTertiary).opacity(0.16)))
                    .foregroundStyle(session.isRunning ? DS.accentText : DS.textTertiary)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(DS.surfaceHigh)
                    Capsule()
                        .fill(LinearGradient(colors: [DS.accent.opacity(0.75), DS.accent], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(0, min(1, session.progress)) * geo.size.width)
                }
            }
            .frame(height: 10)

            HStack(spacing: 14) {
                statLine("GPS 里程", String(format: "%.0f m", session.gpsDistanceKm * 1000))
                statLine("车速积分", String(format: "%.0f m", session.bleDistanceKm * 1000))
                statLine("有效时长", String(format: "%.0f s", session.acceptedSec))
            }

            if let deviation = session.deviationPercent, session.gpsDistanceKm > 0.02 {
                HStack(spacing: 4) {
                    Text("实时速度偏差")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DS.textSecondary)
                    Text(String(format: "%+.1f%%", deviation))
                        .font(.system(size: 20, weight: .heavy, design: .rounded))
                        .foregroundStyle(abs(deviation) <= 2 ? DS.green : (abs(deviation) <= 5 ? DS.amber : DS.red))
                }
            }
        }
        .padding(12)
        .background(cardBackground)
    }

    private var coefficientCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("v = rpm × C_eff × 60 / 1000")
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(DS.accentText)
            HStack(alignment: .firstTextBaseline) {
                Text("当前系数 C")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(DS.textSecondary)
                Spacer()
                Text(String(format: "%.4f m", session.equivalentCircumferenceMeters))
                    .font(.system(size: 18, weight: .bold, design: .monospaced))
                    .foregroundStyle(DS.textPrimary)
            }
            Divider().background(DS.separator)
            infoRow("基准周长 / 传动比", String(format: "%.3f m / %.2f", session.baseCircumferenceMeters, session.baseGearRatio))
            infoRow("基准车速系数", String(format: "%.4f", session.baseFactor))
            infoRow("最近校准溯源", String(format: "默认等效周长（%.4f m）", session.baseCircumferenceMeters))
            if let projected = session.projectedFactor {
                Divider().background(DS.separator)
                HStack(alignment: .firstTextBaseline) {
                    Text("校准后系数 C")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DS.textSecondary)
                    Spacer()
                    Text(String(format: "%.4f m", session.projectedCircumferenceMeters))
                        .font(.system(size: 18, weight: .bold, design: .monospaced))
                        .foregroundStyle(DS.green)
                }
                infoRow("写入车速系数", String(format: "%.4f（原 %.4f）", projected, session.baseFactor))
            }
        }
        .padding(12)
        .background(cardBackground)
    }

    private var actionButtons: some View {
        VStack(spacing: 10) {
            Button {
                if session.isRunning {
                    controller.cancelSpeedCalibration()
                } else {
                    controller.beginSpeedCalibration(mode: session.mode)
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: session.isRunning ? "stop.fill" : "location.fill")
                    Text(session.isRunning ? "结束采集（保留已采数据）" : "开始 GPS 骑行采集")
                }
                .font(.system(size: 15, weight: .bold))
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(
                    RoundedRectangle(cornerRadius: DS.innerRadius, style: .continuous)
                        .fill(session.isRunning ? DS.surfaceHigh : DS.accent)
                )
                .foregroundStyle(session.isRunning ? DS.textPrimary : DS.onAccent)
            }
            .buttonStyle(.plain)

            Button {
                controller.applySpeedCalibration()
                dismiss()
            } label: {
                Text(session.canApply
                     ? String(format: "应用校准（系数 → %.4f）", session.projectedFactor ?? session.baseFactor)
                     : "应用校准（还差 \(Int(session.distanceRemainingMeters)) m）")
                    .font(.system(size: 15, weight: .bold))
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(
                        RoundedRectangle(cornerRadius: DS.innerRadius, style: .continuous)
                            .fill(session.canApply ? DS.green : DS.surfaceHigh)
                    )
                    .foregroundStyle(session.canApply ? Color.black.opacity(0.85) : DS.textTertiary)
            }
            .buttonStyle(.plain)
            .disabled(!session.canApply)
        }
    }

    private var noteCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("怎么骑才准")
                .font(.caption.weight(.bold))
                .foregroundStyle(DS.textSecondary)
            bullet("找一段空旷直路，先关掉官方控制器 App，避免抢连。")
            bullet("起步后保持 15–50 km/h 之间某个稳定速度，骑满目标距离再点结束。")
            bullet("GPS 精度要 ≤12 m；高架桥下、隧道、密集楼宇会拉低精度，样本会被自动剔除。")
            bullet("校准只改「车速微调比例」这一个系数，不改轮胎周长与极对数。")
        }
        .padding(.horizontal, 4)
    }

    private func statLine(_ title: String, _ value: String) -> some View {
        HStack(spacing: 3) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(DS.textTertiary)
            Text(value)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(DS.textSecondary)
        }
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text("·")
                .foregroundStyle(DS.textTertiary)
            Text(text)
                .font(.caption2)
                .foregroundStyle(DS.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(DS.textSecondary)
            Spacer()
            Text(value)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(DS.textTertiary)
                .lineLimit(1)
        }
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous)
            .fill(DS.surface)
            .overlay(
                RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous)
                    .stroke(DS.border, lineWidth: 0.8)
            )
    }
}


#endif
