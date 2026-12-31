// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

#if os(iOS)
import SwiftUI

#if canImport(NinebotDashCore)
import NinebotDashCore
#endif

/// 「行程」大模块：本次骑行实时卡片 + 按月统计与按日分组的骑行历史。
struct RideHistoryView: View {
    @ObservedObject var controller: DashboardController
    @State private var selectedRide: RideRecord?
    @State private var confirmDeleteId: UUID?
    @State private var confirmClearAll = false
    @State private var selectedMonthKey: String?

    private let monthlyBlue = Color(red: 0.02, green: 0.48, blue: 1.0)
    private let routeGreen = Color(red: 0.16, green: 0.76, blue: 0.36)
    private let routeOrange = Color(red: 1.0, green: 0.52, blue: 0.16)

    private var records: [RideRecord] { controller.rideRecords }

    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .autoupdatingCurrent
        return cal
    }

    private func monthStart(_ date: Date) -> Date {
        let comps = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: comps) ?? date
    }

    private var currentMonthStart: Date { monthStart(Date()) }

    private var earliestRecordMonth: Date? {
        records.map { monthStart($0.startedAt) }.min()
    }

    private var latestRecordMonth: Date? {
        records.map { monthStart($0.startedAt) }.max()
    }

    private var selectedMonthStart: Date {
        if let key = selectedMonthKey, let parsed = RideFormat.parseMonthKey(key) {
            return monthStart(parsed)
        }
        return latestRecordMonth ?? currentMonthStart
    }

    private var availableMonths: [Date] {
        var set = Set(records.map { monthStart($0.startedAt) })
        set.insert(selectedMonthStart)
        set.insert(currentMonthStart)
        return set.sorted(by: >)
    }

    private var monthRecords: [RideRecord] {
        let target = selectedMonthStart
        return records.filter { monthStart($0.startedAt) == target }
    }

    private var monthDistanceKm: Double {
        monthRecords.reduce(0) { $0 + $1.distanceKm }
    }

    private var monthDurationSec: Double {
        monthRecords.reduce(0) { $0 + $1.durationSec }
    }

    private var monthRideDays: Int {
        Set(monthRecords.map { calendar.startOfDay(for: $0.startedAt) }).count
    }

    private var monthBestDayDistanceKm: Double {
        let byDay = Dictionary(grouping: monthRecords) { calendar.startOfDay(for: $0.startedAt) }
        return byDay.values.map { dayRecords in
            dayRecords.reduce(0) { $0 + $1.distanceKm }
        }.max() ?? 0
    }

    private var dayGroups: [RideDayGroup] {
        let grouped = Dictionary(grouping: monthRecords) { calendar.startOfDay(for: $0.startedAt) }
        return grouped.keys.sorted(by: >).map { day in
            RideDayGroup(
                day: day,
                records: (grouped[day] ?? []).sorted { $0.startedAt > $1.startedAt }
            )
        }
    }

    private var isCurrentMonth: Bool {
        calendar.isDate(selectedMonthStart, equalTo: currentMonthStart, toGranularity: .month)
    }

    private var maxNavigableMonth: Date {
        max(currentMonthStart, latestRecordMonth ?? currentMonthStart)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                monthNavigator
                monthlyOverviewCard
                if controller.isRecordingRide {
                    liveRecordingCard
                }
                if records.isEmpty {
                    emptyState
                } else if dayGroups.isEmpty {
                    noMonthRecordsState
                } else {
                    ForEach(dayGroups) { group in
                        daySection(group)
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

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("全部行程")
                    .font(.system(size: 26, weight: .heavy, design: .rounded))
                    .foregroundStyle(DS.textPrimary)
                Text(isCurrentMonth
                     ? "本月 \(monthRecords.count) 次骑行记录"
                     : "\(RideFormat.yearMonth(selectedMonthStart)) \(monthRecords.count) 次骑行记录")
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
            Menu {
                Button(role: .destructive) {
                    confirmClearAll = true
                } label: {
                    Label("清空全部骑行记录", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DS.textSecondary)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(DS.surfaceHigh))
            }
            .buttonStyle(.plain)
            .disabled(records.isEmpty)
        }
    }

    private var monthNavigator: some View {
        HStack(spacing: 10) {
            Button {
                shiftMonth(-1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(canGoPreviousMonth ? DS.textSecondary : DS.textTertiary.opacity(0.4))
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .disabled(!canGoPreviousMonth)

            Spacer(minLength: 0)

            Menu {
                ForEach(availableMonths, id: \.self) { month in
                    Button {
                        selectedMonthKey = RideFormat.monthKey(month)
                        UISelectionFeedbackGenerator().selectionChanged()
                    } label: {
                        if calendar.isDate(month, equalTo: selectedMonthStart, toGranularity: .month) {
                            Label(RideFormat.yearMonth(month), systemImage: "checkmark")
                        } else {
                            Text(RideFormat.yearMonth(month))
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(RideFormat.yearMonth(selectedMonthStart))
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(DS.textPrimary)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(DS.textTertiary)
                }
                .padding(.horizontal, 18)
                .frame(height: 36)
                .background(
                    Capsule()
                        .fill(DS.surface)
                        .overlay(Capsule().stroke(DS.border, lineWidth: 0.8))
                )
            }
            .buttonStyle(.plain)

            Spacer(minLength: 0)

            Button {
                shiftMonth(1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(canGoNextMonth ? DS.textSecondary : DS.textTertiary.opacity(0.4))
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .disabled(!canGoNextMonth)
        }
    }

    private var canGoPreviousMonth: Bool {
        guard let earliest = earliestRecordMonth else { return false }
        return selectedMonthStart > earliest
    }

    private var canGoNextMonth: Bool {
        selectedMonthStart < maxNavigableMonth
    }

    private func shiftMonth(_ delta: Int) {
        guard let next = calendar.date(byAdding: .month, value: delta, to: selectedMonthStart) else { return }
        selectedMonthKey = RideFormat.monthKey(monthStart(next))
        UISelectionFeedbackGenerator().selectionChanged()
    }

    // MARK: - Monthly overview

    private var monthlyOverviewCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                Text("本月总览")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(monthlyBlue)
                Spacer()
                Text(RideFormat.yearMonth(selectedMonthStart))
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(DS.textTertiary)
            }

            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(String(format: "%.1f", monthDistanceKm))
                    .font(.system(size: 46, weight: .heavy, design: .rounded))
                    .foregroundStyle(DS.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                Text("km")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(monthlyBlue)
            }

            HStack(spacing: 0) {
                overviewCell(
                    title: "骑行天数",
                    value: "\(monthRideDays)",
                    unit: "天"
                )
                overviewDivider
                overviewCell(
                    title: "累计时长",
                    value: DashboardController.formatRideDuration(monthDurationSec),
                    unit: ""
                )
                overviewDivider
                overviewCell(
                    title: "单日最长",
                    value: String(format: "%.1f", monthBestDayDistanceKm),
                    unit: "km"
                )
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [monthlyBlue.opacity(0.15), monthlyBlue.opacity(0.07)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(monthlyBlue.opacity(0.35), lineWidth: 0.9)
                )
        )
    }

    private var overviewDivider: some View {
        Rectangle()
            .fill(monthlyBlue.opacity(0.16))
            .frame(width: 1, height: 30)
    }

    private func overviewCell(title: String, value: String, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(DS.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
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
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 2)
    }

    // MARK: - Day sections

    private func daySection(_ group: RideDayGroup) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(RideFormat.dayTitle(group.day))
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(DS.textPrimary)
                Spacer()
                Text("\(group.records.count)次 · \(String(format: "%.1f", group.totalDistanceKm))km")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(DS.textTertiary)
            }
            .padding(.top, 4)

            VStack(spacing: 0) {
                ForEach(group.records.indices, id: \.self) { index in
                    let record = group.records[index]
                    RideMonthRow(
                        record: record,
                        monthlyBlue: monthlyBlue,
                        routeGreen: routeGreen,
                        routeOrange: routeOrange
                    )
                    .contentShape(Rectangle())
                    .onTapGesture { selectedRide = record }
                    .contextMenu {
                        Button(role: .destructive) {
                            confirmDeleteId = record.id
                        } label: {
                            Label("删除这条记录", systemImage: "trash")
                        }
                    }
                    if index < group.records.count - 1 {
                        Rectangle()
                            .fill(DS.separator)
                            .frame(height: 1)
                            .padding(.leading, 112)
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(DS.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(DS.border, lineWidth: 0.8)
                    )
            )
        }
    }

    // MARK: - Live / empty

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

    private var noMonthRecordsState: some View {
        VStack(spacing: 8) {
            Image(systemName: "calendar")
                .font(.system(size: 26, weight: .regular))
                .foregroundStyle(DS.textTertiary)
            Text("\(RideFormat.yearMonth(selectedMonthStart)) 没有骑行记录")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(DS.textPrimary)
            Text("可以点击上方月份切换查看其他月份")
                .font(.caption)
                .foregroundStyle(DS.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .background(
            RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous)
                .fill(DS.surface.opacity(0.6))
                .overlay(
                    RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous)
                        .strokeBorder(DS.border, style: StrokeStyle(lineWidth: 1, dash: [5, 5]))
                )
        )
    }
}

private struct RideDayGroup: Identifiable {
    let day: Date
    let records: [RideRecord]
    var id: Date { day }
    var totalDistanceKm: Double { records.reduce(0) { $0 + $1.distanceKm } }
}

/// 单次骑行摘要行：轨迹缩略图 + 起止时间 / 里程 + 耗时、均速、极速。
private struct RideMonthRow: View {
    let record: RideRecord
    let monthlyBlue: Color
    let routeGreen: Color
    let routeOrange: Color

    private var hasRoute: Bool {
        record.samples.filter { sample in
            guard let lat = sample.latitude, let lon = sample.longitude else { return false }
            return abs(lat) <= 90 && abs(lon) <= 180 && !(abs(lat) < 0.0001 && abs(lon) < 0.0001)
        }.count >= 2
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            RideRouteThumbnail(record: record, routeGreen: routeGreen, routeOrange: routeOrange)
                .frame(width: 86, height: 86)
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))

            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(RideFormat.shortTime(record.startedAt))-\(RideFormat.shortTime(record.endedAt))")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(DS.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(String(format: "%.1f", record.distanceKm))
                        .font(.system(size: 21, weight: .heavy, design: .rounded))
                        .foregroundStyle(monthlyBlue)
                        .lineLimit(1)
                    Text("km")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(DS.textTertiary)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DS.textTertiary)
                }

                HStack(spacing: 5) {
                    Circle()
                        .fill(routeGreen)
                        .frame(width: 6, height: 6)
                    Text(hasRoute ? "GPS 轨迹已记录" : record.sourceLabel)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DS.textSecondary)
                        .lineLimit(1)
                }

                HStack(spacing: 0) {
                    metricColumn(title: "耗时", value: DashboardController.formatRideDuration(record.durationSec))
                    metricColumn(title: "均速", value: "\(String(format: "%.0f", record.avgSpeedKmh)) km/h")
                    metricColumn(title: "极速", value: "\(String(format: "%.0f", record.maxSpeedKmh)) km/h")
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 13)
    }

    private func metricColumn(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(DS.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(DS.textTertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 轻量本地轨迹缩略图（不依赖网络地图瓦片）：淡色路网底图 + 蓝色轨迹 + 起终点。
private struct RideRouteThumbnail: View {
    let record: RideRecord
    let routeGreen: Color
    let routeOrange: Color

    private var coords: [(lat: Double, lon: Double)] {
        record.samples.compactMap { sample in
            guard let lat = sample.latitude, let lon = sample.longitude else { return nil }
            guard abs(lat) <= 90, abs(lon) <= 180, !(abs(lat) < 0.0001 && abs(lon) < 0.0001) else { return nil }
            return (lat, lon)
        }
    }

    var body: some View {
        ZStack {
            Canvas { context, size in
                let rect = CGRect(origin: .zero, size: size)
                context.fill(Path(rect), with: .color(Color(red: 0.95, green: 0.96, blue: 0.94)))

                // Soft map blocks
                context.fill(Path(CGRect(x: 0, y: 0, width: size.width * 0.42, height: size.height * 0.34)),
                             with: .color(Color(red: 0.87, green: 0.92, blue: 0.85).opacity(0.8)))
                context.fill(Path(CGRect(x: size.width * 0.62, y: size.height * 0.58, width: size.width * 0.38, height: size.height * 0.42)),
                             with: .color(Color(red: 0.88, green: 0.92, blue: 0.96).opacity(0.75)))
                context.fill(Path(CGRect(x: size.width * 0.08, y: size.height * 0.66, width: size.width * 0.32, height: size.height * 0.22)),
                             with: .color(Color(red: 0.93, green: 0.92, blue: 0.86).opacity(0.8)))

                // Roads
                for i in 1...4 {
                    let x = size.width * CGFloat(i) / 5.0
                    var road = Path()
                    road.move(to: CGPoint(x: x, y: 0))
                    road.addLine(to: CGPoint(x: x + size.width * 0.10, y: size.height))
                    context.stroke(road, with: .color(Color.white.opacity(0.9)), lineWidth: 2.4)
                    context.stroke(road, with: .color(Color.black.opacity(0.05)), lineWidth: 0.7)
                }
                for i in 1...4 {
                    let y = size.height * CGFloat(i) / 5.0
                    var road = Path()
                    road.move(to: CGPoint(x: 0, y: y))
                    road.addLine(to: CGPoint(x: size.width, y: y - size.height * 0.08))
                    context.stroke(road, with: .color(Color.white.opacity(0.85)), lineWidth: 2.0)
                    context.stroke(road, with: .color(Color.black.opacity(0.04)), lineWidth: 0.6)
                }

                let points = normalizedPoints(in: size)
                guard points.count >= 2 else { return }

                var route = Path()
                route.move(to: points[0])
                for point in points.dropFirst() {
                    route.addLine(to: point)
                }
                context.stroke(route, with: .color(Color.white.opacity(0.95)), style: StrokeStyle(lineWidth: 5.0, lineCap: .round, lineJoin: .round))
                context.stroke(route, with: .color(Color(red: 0.06, green: 0.34, blue: 0.96)), style: StrokeStyle(lineWidth: 2.8, lineCap: .round, lineJoin: .round))

                if let first = points.first, let last = points.last {
                    let startRect = CGRect(x: first.x - 4.0, y: first.y - 4.0, width: 8, height: 8)
                    context.fill(Path(ellipseIn: startRect.insetBy(dx: -0.8, dy: -0.8)), with: .color(Color.white))
                    context.fill(Path(ellipseIn: startRect), with: .color(routeGreen))

                    let endRect = CGRect(x: last.x - 4.2, y: last.y - 4.2, width: 8.4, height: 8.4)
                    context.fill(Path(ellipseIn: endRect.insetBy(dx: -0.8, dy: -0.8)), with: .color(Color.white))
                    context.fill(Path(ellipseIn: endRect), with: .color(routeOrange))
                }
            }

            if coords.count < 2 {
                Image(systemName: "bicycle")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(DS.textTertiary)
            }
        }
    }

    private func normalizedPoints(in size: CGSize) -> [CGPoint] {
        let raw = coords
        guard raw.count >= 2 else { return [] }
        let strideStep = max(1, raw.count / 160)
        let sampled = raw.enumerated().compactMap { index, pair -> (Double, Double)? in
            index % strideStep == 0 || index == raw.count - 1 ? pair : nil
        }
        guard sampled.count >= 2 else { return [] }

        let midLat = raw.reduce(0) { $0 + $1.lat } / Double(raw.count)
        let lonScale = max(0.2, cos(midLat * .pi / 180.0))
        let projected = sampled.map { ($0.1 * lonScale, $0.0) }
        guard let minX = projected.map({ $0.0 }).min(),
              let maxX = projected.map({ $0.0 }).max(),
              let minY = projected.map({ $0.1 }).min(),
              let maxY = projected.map({ $0.1 }).max() else { return [] }

        let spanX = max(maxX - minX, 1e-6)
        let spanY = max(maxY - minY, 1e-6)
        let inset: CGFloat = 14
        let usableW = max(1, size.width - inset * 2)
        let usableH = max(1, size.height - inset * 2)
        let scale = min(usableW / CGFloat(spanX), usableH / CGFloat(spanY))
        let drawnW = CGFloat(spanX) * scale
        let drawnH = CGFloat(spanY) * scale
        let originX = (size.width - drawnW) / 2
        let originY = (size.height - drawnH) / 2

        return projected.map { (px, py) in
            CGPoint(
                x: originX + CGFloat(px - minX) * scale,
                y: size.height - (originY + CGFloat(py - minY) * scale)
            )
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

    private static let yearMonthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy/MM"
        return f
    }()

    private static let monthKeyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM"
        return f
    }()

    private static let dayTitleFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日"
        return f
    }()

    static func day(_ date: Date) -> String { dayFormatter.string(from: date) }
    static func monthDay(_ date: Date) -> String { monthDayFormatter.string(from: date) }
    static func full(_ date: Date) -> String { fullFormatter.string(from: date) }
    static func shortTime(_ date: Date) -> String { shortTimeFormatter.string(from: date) }
    static func yearMonth(_ date: Date) -> String { yearMonthFormatter.string(from: date) }
    static func monthKey(_ date: Date) -> String { monthKeyFormatter.string(from: date) }

    static func parseMonthKey(_ key: String) -> Date? {
        monthKeyFormatter.date(from: key)
    }

    static func dayTitle(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return "今天" }
        if Calendar.current.isDateInYesterday(date) { return "昨天" }
        return dayTitleFormatter.string(from: date)
    }
}
#endif
