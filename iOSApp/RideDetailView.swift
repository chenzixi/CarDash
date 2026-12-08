// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

#if os(iOS)
import SwiftUI
import MapKit

#if canImport(NinebotDashCore)
import NinebotDashCore
#endif

/// 单次骑行明细：关键指标 + 速度着色轨迹 + 车速曲线（可拖动联动）。
struct RideDetailView: View {
    let record: RideRecord
    var onDelete: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var scrubSec: Double?

    private var track: [RideTrackPoint] { RideTrackPoint.build(from: record) }

    private var highlight: RideTrackPoint? {
        guard let scrubSec, !track.isEmpty else { return nil }
        return track.min { abs($0.offsetSec - scrubSec) < abs($1.offsetSec - scrubSec) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    metaCard
                    statsGrid
                    if track.count >= 2 {
                        mapCard
                    }
                    speedCard
                    powerCard
                    if record.busPeakDischargeAmps != nil {
                        busCard
                    }
                    voltageCard
                    if record.hasBMSSoc {
                        socCard
                    }
                    consumptionCard
                    sourceCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 26)
            }
            .background(DS.bg.ignoresSafeArea())
            .navigationTitle("单次骑行明细")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") { dismiss() }
                }
                if let onDelete {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Menu {
                            Button(role: .destructive, action: onDelete) {
                                Label("删除这条记录", systemImage: "trash")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                }
            }
        }
    }

    // MARK: - Cards

    private var metaCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(RideFormat.full(record.startedAt))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(DS.textPrimary)
                Spacer()
                Text(record.sourceLabel)
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(DS.accent.opacity(0.16)))
                    .foregroundStyle(DS.accentText)
            }
            Text("采样 \(record.samples.count) 点 · GPS \(track.count) 点" + calibrationSuffix
                 + (record.hasBMSSoc ? " · 电量源 保护板" : ""))
                .font(.caption2)
                .foregroundStyle(DS.textTertiary)
        }
    }

    private var calibrationSuffix: String {
        guard let f = record.calibrationFactor else { return "" }
        return String(format: " · C 系数 %.4f", f)
    }

    private var statsGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8),
                            GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                  spacing: 8) {
            statCell("里程（表计）", String(format: "%.2f", record.distanceKm), "km", DS.textPrimary)
            if record.gpsDistanceKm >= 0.05 {
                statCell("里程（GPS）", String(format: "%.2f", record.gpsDistanceKm), "km", DS.textSecondary)
            }
            statCell("用时", DashboardController.formatRideDuration(record.durationSec), "", DS.textPrimary)
            statCell("均速", String(format: "%.1f", record.avgSpeedKmh), "km/h", DS.textPrimary)
            statCell("极速", String(format: "%.1f", record.maxSpeedKmh), "km/h", DS.amber)
            statCell("峰值输出", String(format: "%.0f", record.peakPowerWatts), "W", DS.red)
            statCell("峰值回收", String(format: "%.0f", record.peakRegenWatts), "W", DS.green)
            statCell("平均电耗", String(format: "%.1f", abs(record.avgWhPerKm)), "Wh/km", DS.textPrimary)
            statCell("净耗电", String(format: "%.0f", abs(record.energyWh)), "Wh", DS.textPrimary)
            if let peak = record.busPeakDischargeAmps {
                statCell("母线峰值", String(format: "%.1f", peak), "A", DS.red)
            }
            // 电量相关只在接上保护板时出现，避免用车机上报或 App 估算值冒充电量变化。
            if record.hasBMSSoc, let soc = socText {
                statCell("电量变化", soc, "", DS.green)
            }
            if record.hasBMSSoc, let drop = socDropText {
                statCell("电量消耗", drop, "", DS.green)
            }
            statCell("电压区间", voltageText, "", DS.textPrimary)
            statCell("控制器温度", controllerTempText, controllerTempText == "--" ? "" : "℃", DS.red)
            if record.hasBMSSoc, let ah = record.bmsUsedAh {
                statCell("保护板放电", String(format: "%.2f", ah), "Ah", DS.green)
            }
            statCell("峰值电耗", String(format: "%.0f", record.peakInstantWhPerKm), "Wh/km", DS.amber)
            statCell("行驶时长", DashboardController.formatRideDuration(record.movingDurationSec), "", DS.textSecondary)
        }
    }

    private var socText: String? {
        guard record.hasBMSSoc,
              let s = record.bmsSocStartPercent,
              let e = record.bmsSocEndPercent else { return nil }
        return String(format: "%.1f%% → %.1f%%", s, e)
    }

    /// 保护板算出的本次耗电百分比（起止电量之差）。
    private var socDropText: String? {
        guard record.hasBMSSoc,
              let s = record.bmsSocStartPercent,
              let e = record.bmsSocEndPercent else { return nil }
        return String(format: "%.1f%%", max(0, s - e))
    }

    private var voltageText: String {
        guard let mn = record.voltageMin, let mx = record.voltageMax else { return "--" }
        return String(format: "%.1f - %.1fV", mn, mx)
    }

    private func statCell(_ title: String, _ value: String, _ unit: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(DS.textTertiary)
                .lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if !unit.isEmpty {
                    Text(unit)
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(DS.textTertiary)
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: DS.innerRadius, style: .continuous)
                .fill(DS.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: DS.innerRadius, style: .continuous)
                        .stroke(DS.border, lineWidth: 0.7)
                )
        )
    }

    private var mapCard: some View {
        VStack(spacing: 8) {
            RideTrackMapView(points: track, highlight: highlight)
                .frame(height: 220)
                .clipShape(RoundedRectangle(cornerRadius: DS.innerRadius, style: .continuous))
            HStack(spacing: 10) {
                ForEach(RideSpeedBucket.allCases, id: \.rawValue) { bucket in
                    HStack(spacing: 4) {
                        Circle().fill(bucket.color).frame(width: 6, height: 6)
                        Text(bucket.title)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(DS.textTertiary)
                    }
                }
                Spacer()
                Text("WGS84→GCJ02")
                    .font(.system(size: 9))
                    .foregroundStyle(DS.textTertiary)
            }
            .padding(.horizontal, 4)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous)
                .fill(DS.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous)
                        .stroke(DS.border, lineWidth: 0.8)
                )
        )
    }

    /// 控制器（MOS）温度区间，如 `38–52`；无数据时 `--`。
    private var controllerTempText: String {
        guard let mn = record.controllerTempMin, let mx = record.controllerTempMax else { return "--" }
        return String(format: "%.0f–%.0f", mn, mx)
    }

    // MARK: - Charts

    private var speedCard: some View {
        metricCard(title: "车速曲线",
                   summary: String(format: "极速 %.1f · 均速 %.1f km/h", record.maxSpeedKmh, record.avgSpeedKmh),
                   footnote: scrubSpeedText) {
            RideSpeedChart(
                samples: record.samples,
                durationSec: max(1, record.durationSec),
                maxSpeedKmh: max(10, record.maxSpeedKmh),
                scrubSec: $scrubSec
            )
            .frame(height: 120)
        }
    }

    private var powerCard: some View {
        metricCard(title: "功率与功量回收",
                   summary: String(format: "峰值 %.0f W · 回收 %.0f W", record.peakPowerWatts, record.peakRegenWatts),
                   footnote: scrubPowerText) {
            RidePowerChart(
                samples: record.samples,
                durationSec: max(1, record.durationSec),
                values: powerValues,
                maxAbs: max(100, max(record.peakPowerWatts, record.peakRegenWatts)),
                scrubSec: $scrubSec
            )
            .frame(height: 112)
        }
    }

    private var busCard: some View {
        metricCard(title: "母线放电曲线",
                   summary: busSummary,
                   footnote: scrubValueText(busCurrentValues, "%.1f A")) {
            RideMetricChart(
                samples: record.samples,
                durationSec: max(1, record.durationSec),
                values: busCurrentValues,
                fixedRange: busCurrentRange,
                lineColor: DS.red,
                scrubSec: $scrubSec
            )
            .frame(height: 108)
        }
    }

    private var busCurrentValues: [Double?] { record.busCurrentSeries }

    private var busCurrentRange: ClosedRange<Double>? {
        guard let peak = record.busPeakDischargeAmps, let valley = record.busValleyAmps else { return nil }
        return min(0, valley) ... max(1, peak * 1.08)
    }

    private var busSummary: String {
        var parts: [String] = []
        if let peak = record.busPeakDischargeAmps {
            parts.append(String(format: "峰值 %.1f A", peak))
        }
        if let valley = record.busValleyAmps, valley < 0 {
            parts.append(String(format: "谷值 %.1f A", valley))
        }
        if let avg = record.busAvgAmps {
            parts.append(String(format: "平均 %.1f A", avg))
        }
        if record.busRegenAh > 0.01 {
            parts.append(String(format: "回收 %.2f Ah", record.busRegenAh))
        }
        return parts.joined(separator: " · ")
    }

    private var voltageCard: some View {
        metricCard(title: "母线电压变化",
                   summary: voltageSummary,
                   footnote: scrubValueText(voltageValues, "%.1f V")) {
            RideMetricChart(
                samples: record.samples,
                durationSec: max(1, record.durationSec),
                values: voltageValues,
                fixedRange: voltageRange,
                lineColor: DS.purple,
                scrubSec: $scrubSec
            )
            .frame(height: 108)
        }
    }

    private var socCard: some View {
        metricCard(title: record.hasBMSSoc ? "电量变化曲线（保护板）" : "电量变化曲线",
                   summary: socSummary,
                   footnote: scrubValueText(percentValues, "%.1f%%")) {
            RideMetricChart(
                samples: record.samples,
                durationSec: max(1, record.durationSec),
                values: percentValues,
                fixedRange: 0...100,
                lineColor: DS.green,
                scrubSec: $scrubSec
            )
            .frame(height: 108)
        }
    }

    private var consumptionCard: some View {
        metricCard(title: "瞬时电耗",
                   summary: String(format: "平均 %.1f Wh/km · 峰值 %.0f Wh/km", abs(record.avgWhPerKm), record.peakInstantWhPerKm),
                   footnote: scrubValueText(consumptionValues, "%.0f Wh/km")) {
            RideMetricChart(
                samples: record.samples,
                durationSec: max(1, record.durationSec),
                values: consumptionValues,
                fixedRange: nil,
                lineColor: DS.amber,
                scrubSec: $scrubSec
            )
            .frame(height: 108)
        }
    }

    private var powerValues: [Double?] { record.samples.map(\.powerWatts) }
    private var voltageValues: [Double?] { record.samples.map(\.voltageVolts) }
    private var percentValues: [Double?] { record.socValues }

    private var consumptionValues: [Double?] {
        record.samples.map { sample in
            guard let p = sample.powerWatts, sample.speedKmh > 1, p > 0 else { return nil }
            return min(300, p / sample.speedKmh)
        }
    }

    private var voltageRange: ClosedRange<Double>? {
        guard let mn = record.voltageMin, let mx = record.voltageMax else { return nil }
        let pad = max(0.4, (mx - mn) * 0.25)
        return (mn - pad)...(mx + pad)
    }

    private var voltageSummary: String {
        guard let mn = record.voltageMin, let mx = record.voltageMax, let drop = record.maxVoltageDrop else { return "无电压数据" }
        return String(format: "%.1f – %.1f V（最大压降 %.1f V）", mn, mx, drop)
    }

    private var socSummary: String {
        guard let s = record.bmsSocStartPercent, let e = record.bmsSocEndPercent else { return "无保护板数据" }
        let base = String(format: "%.1f%% → %.1f%%（消耗 %.1f%%）", s, e, max(0, s - e))
        if let ah = record.bmsUsedAh {
            return base + String(format: " · 放电 %.2f Ah", ah)
        }
        return base
    }

    private var scrubSpeedText: String? {
        guard let h = highlight else { return nil }
        return String(format: "%@ · %.1f km/h", DashboardController.formatRideDuration(h.offsetSec), h.speedKmh)
    }

    private var scrubPowerText: String? {
        scrubValueText(powerValues, "%.0f W")
    }

    private func scrubValueText(_ values: [Double?], _ format: String) -> String? {
        guard let sec = scrubSec, !values.isEmpty else { return nil }
        let ratio = min(1, max(0, sec / max(1, record.durationSec)))
        let index = min(values.count - 1, max(0, Int((ratio * Double(values.count - 1)).rounded())))
        guard let v = values[index] else { return nil }
        return DashboardController.formatRideDuration(sec) + " · " + String(format: format, v)
    }

    @ViewBuilder
    private func metricCard<Content: View>(title: String,
                                           summary: String,
                                           footnote: String? = nil,
                                           @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(DS.textPrimary)
                Spacer()
                Text(summary)
                    .font(.caption2)
                    .foregroundStyle(DS.textTertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            content()
            HStack {
                Text("00:00")
                Spacer()
                if let footnote {
                    Text(footnote)
                        .foregroundStyle(DS.accentText)
                }
                Spacer()
                Text(DashboardController.formatRideDuration(record.durationSec))
            }
            .font(.system(size: 10, weight: .medium, design: .monospaced))
            .foregroundStyle(DS.textSecondary)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous)
                .fill(DS.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous)
                        .stroke(DS.border, lineWidth: 0.8)
                )
        )
    }

    private var sourceCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("说明")
                .font(.caption.weight(.bold))
                .foregroundStyle(DS.textSecondary)
            Text("记录由 App 以 1 Hz 采样车速、功率、电压、控制器温度与 GPS；「里程（表计）」按原始车速积分（链路中断不超过 30 s 会用上一有效速度补算），「里程（GPS）」是轨迹逐点累加，两者略有差异属正常，偏差大说明车速系数需要校准。轨迹仅保留 GPS 有效（精度 ≤30 m）的点。母线放电电流按「功率 ÷ 电压」换算，展示峰值、谷值与实时曲线，放电为正、回收为负。「电量变化」只在骑行期间连接了保护板（BMS/计量模块）时显示，取保护板从骑行开始到结束的电量读数；没连保护板就不显示，不再用车辆上报或 App 估算值替代。删除记录只影响本机，不上传任何数据。")
                .font(.caption2)
                .foregroundStyle(DS.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 4)
    }
}

// MARK: - Track point

struct RideTrackPoint: Identifiable {
    let id = UUID()
    let offsetSec: Double
    let latitude: Double
    let longitude: Double
    let speedKmh: Double
    let distanceKm: Double

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    /// Records raw WGS-84 fixes; Apple Maps in China renders GCJ-02, so shift once here.
    static func build(from record: RideRecord) -> [RideTrackPoint] {
        record.trackSamples.compactMap { sample in
            guard let lat = sample.latitude, let lon = sample.longitude else { return nil }
            let gcj = GeoCoordMath.wgs84ToGcj02(NavigationGeoPoint(latitude: lat, longitude: lon))
            return RideTrackPoint(
                offsetSec: sample.offsetSec,
                latitude: gcj.latitude,
                longitude: gcj.longitude,
                speedKmh: sample.speedKmh,
                distanceKm: sample.distanceKm
            )
        }
    }
}

extension RideSpeedBucket {
    var color: Color {
        switch self {
        case .slow: return Color(uiColor: .systemGray)
        case .cruise: return Color(uiColor: .systemBlue)
        case .fast: return Color(uiColor: .systemOrange)
        case .blast: return Color(uiColor: .systemRed)
        }
    }

    var uiColor: UIColor {
        switch self {
        case .slow: return .systemGray
        case .cruise: return .systemBlue
        case .fast: return .systemOrange
        case .blast: return .systemRed
        }
    }
}

// MARK: - Map

/// Speed-coloured MKPolyline track with start / end pins and a scrub marker.
struct RideTrackMapView: UIViewRepresentable {
    let points: [RideTrackPoint]
    var highlight: RideTrackPoint?

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var colors: [ObjectIdentifier: UIColor] = [:]
        var signature: String = ""
        var highlightAnnotation: MKPointAnnotation?
        var startAnnotation: MKPointAnnotation?
        var endAnnotation: MKPointAnnotation?

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let line = overlay as? MKPolyline else {
                return MKOverlayRenderer(overlay: overlay)
            }
            let renderer = MKPolylineRenderer(polyline: line)
            renderer.strokeColor = colors[ObjectIdentifier(line)] ?? .systemBlue
            renderer.lineWidth = 4
            renderer.lineCap = .round
            renderer.lineJoin = .round
            return renderer
        }
    }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView(frame: .zero)
        map.delegate = context.coordinator
        map.isRotateEnabled = false
        map.isPitchEnabled = false
        map.showsCompass = false
        map.showsScale = false
        map.pointOfInterestFilter = .excludingAll
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let coord = context.coordinator
        let signature = "\(points.count)-\(points.first?.offsetSec ?? -1)-\(points.last?.offsetSec ?? -1)"
        if coord.signature != signature {
            coord.signature = signature
            map.removeOverlays(map.overlays)
            coord.colors.removeAll()
            map.removeAnnotations(map.annotations)

            guard points.count >= 2 else { return }

            // Split into contiguous runs of the same speed bucket.
            var runStart = 0
            for i in 1..<points.count {
                let bucketChanged = RideSpeedBucket.bucket(for: points[i].speedKmh)
                    != RideSpeedBucket.bucket(for: points[i - 1].speedKmh)
                let jumped = abs(points[i].offsetSec - points[i - 1].offsetSec) > 6
                if bucketChanged || jumped || i == points.count - 1 {
                    let end = (i == points.count - 1) ? i : i - 1
                    if end > runStart {
                        let slice = Array(points[runStart...end])
                        var coords = slice.map(\.coordinate)
                        let line = MKPolyline(coordinates: &coords, count: coords.count)
                        coord.colors[ObjectIdentifier(line)] = RideSpeedBucket.bucket(for: slice[0].speedKmh).uiColor
                        map.addOverlay(line)
                    }
                    runStart = i
                }
            }

            let start = MKPointAnnotation()
            start.coordinate = points[0].coordinate
            start.title = "起点"
            let end = MKPointAnnotation()
            end.coordinate = points[points.count - 1].coordinate
            end.title = "终点"
            map.addAnnotations([start, end])
            coord.startAnnotation = start
            coord.endAnnotation = end

            // Fit the whole track with a little breathing room.
            var minLat = points[0].latitude, maxLat = points[0].latitude
            var minLon = points[0].longitude, maxLon = points[0].longitude
            for p in points {
                minLat = min(minLat, p.latitude); maxLat = max(maxLat, p.latitude)
                minLon = min(minLon, p.longitude); maxLon = max(maxLon, p.longitude)
            }
            let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2)
            let span = MKCoordinateSpan(
                latitudeDelta: max(0.0016, (maxLat - minLat) * 1.45),
                longitudeDelta: max(0.0016, (maxLon - minLon) * 1.45)
            )
            map.setRegion(MKCoordinateRegion(center: center, span: span), animated: false)
        }

        // Scrub marker
        if let highlight {
            if let existing = coord.highlightAnnotation {
                map.removeAnnotation(existing)
            }
            let pin = MKPointAnnotation()
            pin.coordinate = highlight.coordinate
            pin.title = String(format: "%.1f km/h", highlight.speedKmh)
            map.addAnnotation(pin)
            coord.highlightAnnotation = pin
        } else if let existing = coord.highlightAnnotation {
            map.removeAnnotation(existing)
            coord.highlightAnnotation = nil
        }
    }
}

// MARK: - Speed chart

/// Filled speed curve with drag-to-scrub.
struct RideSpeedChart: View {
    let samples: [RideSample]
    let durationSec: Double
    let maxSpeedKmh: Double
    @Binding var scrubSec: Double?

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let topPad: CGFloat = 8
            let usableH = max(1, h - topPad)

            ZStack(alignment: .topLeading) {
                // Grid
                ForEach(0..<4, id: \.self) { row in
                    let y = topPad + usableH * CGFloat(row) / 3
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: y))
                        p.addLine(to: CGPoint(x: w, y: y))
                    }
                    .stroke(DS.separator.opacity(0.7), style: StrokeStyle(lineWidth: 0.6, dash: [3, 4]))
                }

                // Area + line
                Canvas { context, size in
                    guard samples.count >= 2 else { return }
                    var path = Path()
                    var area = Path()
                    let duration = max(1, durationSec)
                    for (index, sample) in samples.enumerated() {
                        let x = CGFloat(min(1, max(0, sample.offsetSec / duration))) * size.width
                        let norm = CGFloat(min(1, max(0, sample.speedKmh / maxSpeedKmh)))
                        let y = topPad + (1 - norm) * (size.height - topPad)
                        if index == 0 {
                            path.move(to: CGPoint(x: x, y: y))
                            area.move(to: CGPoint(x: x, y: size.height))
                            area.addLine(to: CGPoint(x: x, y: y))
                        } else {
                            path.addLine(to: CGPoint(x: x, y: y))
                            area.addLine(to: CGPoint(x: x, y: y))
                        }
                    }
                    area.addLine(to: CGPoint(x: size.width, y: size.height))
                    area.closeSubpath()

                    context.fill(
                        area,
                        with: .linearGradient(
                            Gradient(colors: [DS.accent.opacity(0.34), DS.accent.opacity(0.02)]),
                            startPoint: CGPoint(x: 0, y: topPad),
                            endPoint: CGPoint(x: 0, y: size.height)
                        )
                    )
                    context.stroke(path, with: .color(DS.accent), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }

                // Scrub line
                if let scrubSec {
                    let x = CGFloat(min(1, max(0, scrubSec / max(1, durationSec)))) * w
                    Rectangle()
                        .fill(DS.textPrimary.opacity(0.55))
                        .frame(width: 1)
                        .offset(x: x)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let ratio = min(1, max(0, value.location.x / max(1, w)))
                        scrubSec = Double(ratio) * durationSec
                    }
            )
        }
    }
}

// MARK: - Generic metric chart（电压 / 电量 / 电耗）

/// Filled line chart with a shared scrub cursor.
struct RideMetricChart: View {
    let samples: [RideSample]
    let durationSec: Double
    let values: [Double?]
    let fixedRange: ClosedRange<Double>?
    let lineColor: Color
    @Binding var scrubSec: Double?

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let h = max(1, geo.size.height)
            let topPad: CGFloat = 6
            let plotH = h - topPad
            let range = resolvedRange
            let span = max(0.0001, range.upperBound - range.lowerBound)

            ZStack(alignment: .topLeading) {
                ForEach(0..<3, id: \.self) { row in
                    Path { p in
                        let y = topPad + plotH * CGFloat(row) / 2
                        p.move(to: CGPoint(x: 0, y: y))
                        p.addLine(to: CGPoint(x: w, y: y))
                    }
                    .stroke(DS.separator.opacity(0.65), style: StrokeStyle(lineWidth: 0.6, dash: [3, 4]))
                }

                Canvas { context, size in
                    guard samples.count >= 2 else { return }
                    var line = Path()
                    var area = Path()
                    var started = false
                    var lastX: CGFloat = 0
                    for (index, sample) in samples.enumerated() {
                        guard index < values.count, let v = values[index] else { continue }
                        let x = CGFloat(min(1, max(0, sample.offsetSec / max(1, durationSec)))) * size.width
                        let norm = CGFloat(min(1, max(0, (v - range.lowerBound) / span)))
                        let y = topPad + (1 - norm) * (size.height - topPad)
                        if !started {
                            line.move(to: CGPoint(x: x, y: y))
                            area.move(to: CGPoint(x: x, y: size.height))
                            area.addLine(to: CGPoint(x: x, y: y))
                            started = true
                        } else {
                            line.addLine(to: CGPoint(x: x, y: y))
                            area.addLine(to: CGPoint(x: x, y: y))
                        }
                        lastX = x
                    }
                    guard started else { return }
                    area.addLine(to: CGPoint(x: lastX, y: size.height))
                    area.closeSubpath()
                    context.fill(
                        area,
                        with: .linearGradient(
                            Gradient(colors: [lineColor.opacity(0.26), lineColor.opacity(0.02)]),
                            startPoint: CGPoint(x: 0, y: topPad),
                            endPoint: CGPoint(x: 0, y: size.height)
                        )
                    )
                    context.stroke(line, with: .color(lineColor), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }

                if let scrubSec {
                    Rectangle()
                        .fill(DS.textPrimary.opacity(0.5))
                        .frame(width: 1)
                        .offset(x: CGFloat(min(1, max(0, scrubSec / max(1, durationSec)))) * w)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        scrubSec = Double(min(1, max(0, value.location.x / w))) * durationSec
                    }
            )
        }
    }

    private var resolvedRange: ClosedRange<Double> {
        if let fixedRange { return fixedRange }
        let nums = values.compactMap { $0 }.filter { $0.isFinite }
        guard let lo = nums.min(), let hi = nums.max() else { return 0...1 }
        guard hi - lo > 0.0001 else { return (lo - 1)...(hi + 1) }
        let pad = max(0.5, (hi - lo) * 0.15)
        return (lo - pad)...(hi + pad)
    }
}

// MARK: - Power chart（输出向上 / 回收向下）

struct RidePowerChart: View {
    let samples: [RideSample]
    let durationSec: Double
    let values: [Double?]
    let maxAbs: Double
    @Binding var scrubSec: Double?

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let h = max(1, geo.size.height)
            let peak = max(100, maxAbs)

            ZStack(alignment: .topLeading) {
                Path { p in
                    p.move(to: CGPoint(x: 0, y: h / 2))
                    p.addLine(to: CGPoint(x: w, y: h / 2))
                }
                .stroke(DS.separator.opacity(0.75), style: StrokeStyle(lineWidth: 0.7, dash: [3, 4]))

                Canvas { context, size in
                    guard samples.count >= 2 else { return }
                    let baseline = size.height / 2
                    let headroom = max(2, baseline - 4)

                    var positiveArea = Path()
                    var negativeArea = Path()
                    var positiveOpen = false
                    var negativeOpen = false
                    var lastPositiveX: CGFloat = 0
                    var lastNegativeX: CGFloat = 0
                    var previousPoint: CGPoint?
                    var segments: [(CGPoint, CGPoint, Bool)] = []

                    for (index, sample) in samples.enumerated() {
                        guard index < values.count, let v = values[index] else { continue }
                        let x = CGFloat(min(1, max(0, sample.offsetSec / max(1, durationSec)))) * size.width
                        let clamped = min(peak, max(-peak, v))
                        let y = baseline - CGFloat(clamped / peak) * headroom
                        let point = CGPoint(x: x, y: y)
                        if let previousPoint {
                            segments.append((previousPoint, point, v >= 0))
                        }
                        if v >= 0 {
                            if !positiveOpen {
                                positiveArea.move(to: CGPoint(x: x, y: baseline))
                                positiveArea.addLine(to: point)
                                positiveOpen = true
                            } else {
                                positiveArea.addLine(to: point)
                            }
                            lastPositiveX = x
                        } else {
                            if !negativeOpen {
                                negativeArea.move(to: CGPoint(x: x, y: baseline))
                                negativeArea.addLine(to: point)
                                negativeOpen = true
                            } else {
                                negativeArea.addLine(to: point)
                            }
                            lastNegativeX = x
                        }
                        previousPoint = point
                    }

                    if positiveOpen {
                        positiveArea.addLine(to: CGPoint(x: lastPositiveX, y: baseline))
                        positiveArea.closeSubpath()
                        context.fill(
                            positiveArea,
                            with: .linearGradient(
                                Gradient(colors: [DS.amber.opacity(0.42), DS.amber.opacity(0.04)]),
                                startPoint: CGPoint(x: 0, y: 0),
                                endPoint: CGPoint(x: 0, y: baseline)
                            )
                        )
                    }
                    if negativeOpen {
                        negativeArea.addLine(to: CGPoint(x: lastNegativeX, y: baseline))
                        negativeArea.closeSubpath()
                        context.fill(negativeArea, with: .color(DS.green.opacity(0.28)))
                    }
                    for segment in segments {
                        var path = Path()
                        path.move(to: segment.0)
                        path.addLine(to: segment.1)
                        context.stroke(path,
                                       with: .color(segment.2 ? DS.amber : DS.green),
                                       style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                    }
                }

                if let scrubSec {
                    Rectangle()
                        .fill(DS.textPrimary.opacity(0.5))
                        .frame(width: 1)
                        .offset(x: CGFloat(min(1, max(0, scrubSec / max(1, durationSec)))) * w)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        scrubSec = Double(min(1, max(0, value.location.x / w))) * durationSec
                    }
            )
        }
    }
}
#endif
