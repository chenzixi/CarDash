// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

#if os(iOS)
import SwiftUI

#if canImport(NinebotDashCore)
import NinebotDashCore
#endif

/// 「行程」大模块：本次骑行实时卡片 + 历史单次骑行列表。
struct RideHistoryView: View {
    @ObservedObject var controller: DashboardController
    @State private var selectedRide: RideRecord?
    @State private var confirmDeleteId: UUID?
    @State private var confirmClearAll = false

    private var records: [RideRecord] { controller.rideRecords }

    private var totalDistanceKm: Double {
        records.reduce(0) { $0 + $1.distanceKm }
    }

    private var totalDurationSec: Double {
        records.reduce(0) { $0 + $1.durationSec }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                summaryStrip
                if controller.isRecordingRide {
                    liveRecordingCard
                }
                if records.isEmpty {
                    emptyState
                } else {
                    sectionTitle("历史记录", trailing: "\(records.count) 次")
                    ForEach(records) { record in
                        RideRowCard(record: record)
                            .contentShape(RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous))
                            .onTapGesture { selectedRide = record }
                            .contextMenu {
                                Button(role: .destructive) {
                                    confirmDeleteId = record.id
                                } label: {
                                    Label("删除这条记录", systemImage: "trash")
                                }
                            }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 24)
        }
        .background(DS.bg.ignoresSafeArea())
        .sheet(item: $selectedRide) { record in
            RideDetailView(record: record, onDelete: {
                controller.deleteRide(record.id)
                selectedRide = nil
            })
        }
        .confirmationDialog("删除这条骑行记录？", isPresented: Binding(
            get: { confirmDeleteId != nil },
            set: { if !$0 { confirmDeleteId = nil } }
        ), titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                if let id = confirmDeleteId {
                    controller.deleteRide(id)
                }
                confirmDeleteId = nil
            }
            Button("取消", role: .cancel) { confirmDeleteId = nil }
        }
        .confirmationDialog("清空全部骑行记录？", isPresented: $confirmClearAll, titleVisibility: .visible) {
            Button("全部删除", role: .destructive) {
                for record in records { controller.deleteRide(record.id) }
            }
            Button("取消", role: .cancel) {}
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("行程")
                    .font(.system(size: 26, weight: .heavy, design: .rounded))
                    .foregroundStyle(DS.textPrimary)
                Text("投屏开始自动记录 · 每次骑行一条")
                    .font(.caption)
                    .foregroundStyle(DS.textSecondary)
            }
            Spacer()
            Button {
                controller.refreshRideRecords()
                UISelectionFeedbackGenerator().selectionChanged()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DS.textSecondary)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(DS.surfaceHigh))
            }
            .buttonStyle(.plain)
        }
    }

    private var summaryStrip: some View {
        HStack(spacing: 0) {
            summaryCell(title: "总里程", value: String(format: "%.1f", totalDistanceKm), unit: "km", tint: DS.accentText)
            divider
            summaryCell(title: "骑行次数", value: "\(records.count)", unit: "次", tint: DS.textPrimary)
            divider
            summaryCell(title: "总时长", value: DashboardController.formatRideDuration(totalDurationSec), unit: "", tint: DS.textPrimary)
        }
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous)
                .fill(DS.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous)
                        .stroke(DS.border, lineWidth: 0.8)
                )
        )
    }

    private var divider: some View {
        Rectangle()
            .fill(DS.separator)
            .frame(width: 1, height: 28)
    }

    private func summaryCell(title: String, value: String, unit: String, tint: Color) -> some View {
        VStack(spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if !unit.isEmpty {
                    Text(unit)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(DS.textTertiary)
                }
            }
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(DS.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var liveRecordingCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle()
                    .fill(DS.red)
                    .frame(width: 8, height: 8)
                Text("正在记录")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(DS.textPrimary)
                Spacer()
                Button("停止并保存") {
                    controller.stopRideRecording()
                }
                .font(.caption.weight(.bold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Capsule().fill(DS.red.opacity(0.14)))
                .foregroundStyle(DS.red)
                .buttonStyle(.plain)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(String(format: "%.2f", controller.liveRide.distanceKm))
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .foregroundStyle(DS.textPrimary)
                Text("km")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DS.textTertiary)
                Spacer()
                Text(DashboardController.formatRideDuration(controller.liveRide.durationSec))
                    .font(.system(size: 17, weight: .semibold, design: .monospaced))
                    .foregroundStyle(DS.textSecondary)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous)
                .fill(DS.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous)
                        .stroke(DS.red.opacity(0.35), lineWidth: 1)
                )
        )
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "bicycle")
                .font(.system(size: 34, weight: .regular))
                .foregroundStyle(DS.textTertiary)
            Text("还没有骑行记录")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(DS.textPrimary)
            Text("开始仪表投屏会自动记录，也可以在仪表页手动开关。骑满 20 秒、30 米以上才会保存。")
                .font(.caption)
                .foregroundStyle(DS.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            Button {
                controller.toggleRideRecording()
            } label: {
                Text(controller.isRecordingRide ? "停止记录" : "立即开始记录")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 18)
                    .frame(minHeight: 38)
                    .background(Capsule().fill(DS.accent))
                    .foregroundStyle(DS.onAccent)
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
        .background(
            RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous)
                .fill(DS.surface.opacity(0.6))
                .overlay(
                    RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous)
                        .strokeBorder(DS.border, style: StrokeStyle(lineWidth: 1, dash: [5, 5]))
                )
        )
    }

    private func sectionTitle(_ title: String, trailing: String?) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(DS.textSecondary)
                .textCase(.uppercase)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.caption)
                    .foregroundStyle(DS.textTertiary)
            }
        }
        .padding(.top, 6)
    }
}

/// 一行骑行摘要卡片。
struct RideRowCard: View {
    let record: RideRecord

    var body: some View {
        HStack(spacing: 12) {
            VStack(spacing: 2) {
                Text(RideFormat.day(record.startedAt))
                    .font(.system(size: 20, weight: .heavy, design: .rounded))
                    .foregroundStyle(DS.textPrimary)
                Text(RideFormat.monthDay(record.startedAt))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(DS.textTertiary)
            }
            .frame(width: 46)

            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(String(format: "%.1f", record.distanceKm))
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(DS.textPrimary)
                    Text("km")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DS.textTertiary)
                    Text("·")
                        .foregroundStyle(DS.textTertiary)
                    Text(DashboardController.formatRideDuration(record.durationSec))
                        .font(.system(size: 13, weight: .medium, design: .monospaced))
                        .foregroundStyle(DS.textSecondary)
                }
                HStack(spacing: 10) {
                    metric("均速", String(format: "%.0f", record.avgSpeedKmh))
                    metric("极速", String(format: "%.0f", record.maxSpeedKmh))
                    metric("峰值", String(format: "%.0fW", record.peakPowerWatts))
                    metric("净耗", String(format: "%.0fWh", abs(record.energyWh)))
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(DS.textTertiary)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous)
                .fill(DS.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous)
                        .stroke(DS.border, lineWidth: 0.8)
                )
        )
    }

    private func metric(_ title: String, _ value: String) -> some View {
        HStack(spacing: 3) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(DS.textTertiary)
            Text(value)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(DS.textSecondary)
        }
    }
}

enum RideFormat {
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "d"
        return f
    }()

    private static let monthDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月"
        return f
    }()

    private static let fullFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy年M月d日 HH:mm"
        return f
    }()

    private static let shortTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "HH:mm"
        return f
    }()

    static func day(_ date: Date) -> String { dayFormatter.string(from: date) }
    static func monthDay(_ date: Date) -> String { monthDayFormatter.string(from: date) }
    static func full(_ date: Date) -> String { fullFormatter.string(from: date) }
    static func shortTime(_ date: Date) -> String { shortTimeFormatter.string(from: date) }
}
#endif
