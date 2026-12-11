// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// One 1 Hz sample of a ride: speed / power / battery plus an optional GPS fix.
/// Samples are stored newest-last and carry a cumulative distance so charts and
/// the track map never need to re-integrate.
public struct RideSample: Codable, Sendable, Equatable {
    /// Seconds since the ride started.
    public var offsetSec: Double
    public var latitude: Double?
    public var longitude: Double?
    public var speedKmh: Double
    public var powerWatts: Double?
    public var voltageVolts: Double?
    public var batteryPercent: Double?
    /// BMS (保护板/计量模块) coulomb-counted SOC at this sample, when a smart BMS was connected.
    public var bmsSocPercent: Double?
    /// BMS reported remaining capacity (Ah) — the board's own coulomb counter.
    public var bmsRemainingAh: Double?
    /// BMS reported design capacity (Ah), used to turn `bmsRemainingAh` into a fine-grained SOC.
    public var bmsDesignAh: Double?
    /// Controller (MOS) temperature in Celsius; nil when the controller reports none.
    public var controllerTempC: Double?
    /// Cumulative ride distance in km at this sample.
    public var distanceKm: Double
    public var gpsAccuracyMeters: Double?

    public init(
        offsetSec: Double,
        latitude: Double? = nil,
        longitude: Double? = nil,
        speedKmh: Double,
        powerWatts: Double? = nil,
        voltageVolts: Double? = nil,
        batteryPercent: Double? = nil,
        bmsSocPercent: Double? = nil,
        bmsRemainingAh: Double? = nil,
        bmsDesignAh: Double? = nil,
        controllerTempC: Double? = nil,
        distanceKm: Double,
        gpsAccuracyMeters: Double? = nil
    ) {
        self.offsetSec = offsetSec
        self.latitude = latitude
        self.longitude = longitude
        self.speedKmh = speedKmh
        self.powerWatts = powerWatts
        self.voltageVolts = voltageVolts
        self.batteryPercent = batteryPercent
        self.bmsSocPercent = bmsSocPercent
        self.bmsRemainingAh = bmsRemainingAh
        self.bmsDesignAh = bmsDesignAh
        self.controllerTempC = controllerTempC
        self.distanceKm = distanceKm
        self.gpsAccuracyMeters = gpsAccuracyMeters
    }

    /// BMS-native SOC for this sample as reported by the board (1% resolution).
    public var bmsPercent: Double? {
        bmsSocPercent.map { min(max($0, 0.0), 100.0) }
    }

    public var hasCoordinate: Bool {
        guard let lat = latitude, let lon = longitude else { return false }
        return abs(lat) <= 90.0 && abs(lon) <= 180.0 && !(abs(lat) < 0.0001 && abs(lon) < 0.0001)
    }
}

/// A completed single-ride record. All headline numbers are derived from samples,
/// so the persisted JSON only needs raw samples plus the source label.
public struct RideRecord: Codable, Identifiable, Sendable, Equatable {
    public var id: UUID
    public var startedAt: Date
    public var endedAt: Date
    public var sourceLabel: String
    public var samples: [RideSample]
    /// Speed calibration factor in effect while recording (for posterity).
    public var calibrationFactor: Double?

    public init(
        id: UUID = UUID(),
        startedAt: Date,
        endedAt: Date,
        sourceLabel: String,
        samples: [RideSample],
        calibrationFactor: Double? = nil
    ) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.sourceLabel = sourceLabel
        self.samples = samples
        self.calibrationFactor = calibrationFactor
    }

    // MARK: - Headline stats

    public var durationSec: Double {
        max(0, endedAt.timeIntervalSince(startedAt))
    }

    public var distanceKm: Double {
        samples.last?.distanceKm ?? 0
    }

    /// GPS 轨迹长度（km），用于和「速度积分」的车表里程交叉校验。
    /// 逐点 haversine 累加，剔除漂移（<1.5 m 的抖动）和明显跳点（隐含速度 > 45 m/s）。
    public var gpsDistanceKm: Double {
        let pts = trackSamples.compactMap { s -> (lat: Double, lon: Double)? in
            guard let la = s.latitude, let lo = s.longitude else { return nil }
            return (la, lo)
        }
        guard pts.count > 1 else { return 0 }
        var total: Double = 0
        for i in 1..<pts.count {
            let d = Self.haversineMeters(pts[i - 1], pts[i])
            guard d >= 1.5, d <= 200 else { continue }
            total += d
        }
        return total / 1000.0
    }

    static func haversineMeters(
        _ a: (lat: Double, lon: Double),
        _ b: (lat: Double, lon: Double)
    ) -> Double {
        let r = 6_371_000.0
        let dLat = (b.lat - a.lat) * .pi / 180
        let dLon = (b.lon - a.lon) * .pi / 180
        let la1 = a.lat * .pi / 180
        let la2 = b.lat * .pi / 180
        let h = sin(dLat / 2) * sin(dLat / 2)
            + cos(la1) * cos(la2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * asin(min(1, sqrt(h)))
    }

    /// Time actually moving (speed >= 1 km/h), used for the moving-average speed.
    public var movingDurationSec: Double {
        guard samples.count > 1 else { return 0 }
        var total: Double = 0
        for i in 1..<samples.count {
            let dt = samples[i].offsetSec - samples[i - 1].offsetSec
            guard dt > 0, dt <= 30.0 else { continue }
            if samples[i - 1].speedKmh >= 1.0 { total += dt }
        }
        return total
    }

    public var avgSpeedKmh: Double {
        let hours = durationSec / 3600.0
        guard hours > 0.0005 else { return 0 }
        return distanceKm / hours
    }

    public var movingAvgSpeedKmh: Double {
        let hours = movingDurationSec / 3600.0
        guard hours > 0.0005 else { return 0 }
        return distanceKm / hours
    }

    public var maxSpeedKmh: Double {
        samples.map(\.speedKmh).max() ?? 0
    }

    public var peakPowerWatts: Double {
        max(0, samples.compactMap(\.powerWatts).max() ?? 0)
    }

    /// Regenerated (negative) peak, reported as a positive number.
    public var peakRegenWatts: Double {
        let minPower = samples.compactMap(\.powerWatts).min() ?? 0
        return max(0, -minPower)
    }

    /// Net energy in Wh (positive = consumed, negative = net charged by regen).
    public var energyWh: Double {
        guard samples.count > 1 else { return 0 }
        var total: Double = 0
        for i in 1..<samples.count {
            let dt = samples[i].offsetSec - samples[i - 1].offsetSec
            guard dt > 0, dt <= 5.0, let p = samples[i].powerWatts else { continue }
            total += p * dt / 3600.0
        }
        return total
    }

    public var avgWhPerKm: Double {
        guard distanceKm > 0.01 else { return 0 }
        return energyWh / distanceKm
    }

    /// True when the 保护板 covered the ride from start to end.
    ///
    /// Only then is「电量变化」trustworthy: if the board connected mid-ride we don't know the real
    /// starting SOC, and the detail page shows nothing instead of a misleading delta.
    ///
    /// 起点/终点各留一段容差：投屏开始时 App 才去自动连保护板，前几秒、以及收尾断开前的样本
    /// 可能还没有保护板读数；只要读数覆盖了这次骑行的大部分时间，起止电量就是可信的。
    public var hasBMSSoc: Bool {
        let flags = samples.map(Self.hasBMSReading)
        guard let first = flags.firstIndex(of: true),
              let last = flags.lastIndex(of: true) else { return false }
        guard samples.count > 4 else { return true }

        let total = max(1.0, samples[samples.count - 1].offsetSec - samples[0].offsetSec)
        // 允许端点丢帧的上限：最多 20 s，短途骑行按 15% 时长收窄。
        let tolerance = min(20.0, max(3.0, total * 0.15))
        let coveredStart = samples[first].offsetSec - samples[0].offsetSec <= tolerance
        let coveredEnd = samples[samples.count - 1].offsetSec - samples[last].offsetSec <= tolerance
        let coverage = Double(flags.filter { $0 }.count) / Double(samples.count)
        return coveredStart && coveredEnd && coverage >= 0.6
    }

    private static func hasBMSReading(_ sample: RideSample) -> Bool {
        sample.bmsRemainingAh != nil || sample.bmsSocPercent != nil
    }

    /// 保护板额定容量（Ah）。同一条记录内取最后一次上报值，保证整段曲线用同一分母。
    public var bmsDesignAh: Double? {
        samples.compactMap(\.bmsDesignAh).last
    }

    /// 单条样本的 BMS 电量：优先「剩余容量 ÷ 额定容量」（0.01% 分辨率），否则用板子上报的 1% SOC。
    private func bmsPercent(for sample: RideSample) -> Double? {
        if let remaining = sample.bmsRemainingAh, let design = bmsDesignAh, design > 1.0 {
            return min(max(remaining / design * 100.0, 0.0), 100.0)
        }
        return sample.bmsPercent
    }

    /// First/last BMS coulomb-counted SOC of the ride.
    public var bmsSocStartPercent: Double? {
        samples.first(where: { $0.bmsRemainingAh != nil || $0.bmsSocPercent != nil }).flatMap(bmsPercent(for:))
    }

    public var bmsSocEndPercent: Double? {
        samples.last(where: { $0.bmsRemainingAh != nil || $0.bmsSocPercent != nil }).flatMap(bmsPercent(for:))
    }

    /// BMS remaining-capacity readings at the ride boundaries (Ah), and what the ride actually drew.
    public var bmsStartAh: Double? {
        samples.first(where: { $0.bmsRemainingAh != nil })?.bmsRemainingAh
    }

    public var bmsEndAh: Double? {
        samples.last(where: { $0.bmsRemainingAh != nil })?.bmsRemainingAh
    }

    /// 单次骑行放电量（Ah），按保护板剩余容量前后差值计算；回充时可能为负。
    public var bmsUsedAh: Double? {
        guard let s = bmsStartAh, let e = bmsEndAh else { return nil }
        return s - e
    }

    /// SOC series for charts: BMS-native when present, otherwise the resolver's percent.
    public var socValues: [Double?] {
        hasBMSSoc ? samples.map { bmsPercent(for: $0) } : samples.map(\.batteryPercent)
    }

    public var socStartPercent: Double? {
        bmsSocStartPercent ?? samples.first(where: { $0.batteryPercent != nil })?.batteryPercent
    }

    public var socEndPercent: Double? {
        bmsSocEndPercent ?? samples.last(where: { $0.batteryPercent != nil })?.batteryPercent
    }

    /// 电量变化所用数据源标签（保护板 / 车辆 / 电压估算）。
    public var socSourceLabel: String {
        if hasBMSSoc { return "保护板" }
        return socEndPercent == nil ? "--" : "车辆/估算"
    }

    // MARK: - 母线电流 / 放电量

    /// 单点母线电流（A）：功率 ÷ 电压，正 = 放电，负 = 回收。
    public func busCurrentAmps(for sample: RideSample) -> Double? {
        guard let p = sample.powerWatts, let v = sample.voltageVolts, v >= 10.0, v <= 130.0 else { return nil }
        return p / v
    }

    /// 母线峰值放电电流（A）。
    public var busPeakDischargeAmps: Double? {
        samples.compactMap { busCurrentAmps(for: $0) }.filter { $0 > 0.2 }.max()
    }

    /// 母线谷值电流（A）：最小瞬时电流，回收/滑行时可能为负。
    public var busValleyAmps: Double? {
        samples.compactMap { busCurrentAmps(for: $0) }.min()
    }

    /// 母线平均电流（A）。
    public var busAvgAmps: Double? {
        let amps = samples.compactMap { busCurrentAmps(for: $0) }
        guard !amps.isEmpty else { return nil }
        return amps.reduce(0, +) / Double(amps.count)
    }

    /// 瞬时母线电流曲线（A），放电为正、回收为负。
    public var busCurrentSeries: [Double?] {
        samples.map { busCurrentAmps(for: $0) }
    }

    /// 单次骑行母线放电量（Ah）：按 I × dt 累计，只算正向放电，回收不抵扣。
    public var busDischargeAh: Double {
        var total = 0.0
        var lastSec: Double?
        for s in samples {
            guard let amps = busCurrentAmps(for: s) else { lastSec = nil; continue }
            if let prev = lastSec {
                let dt = s.offsetSec - prev
                if dt > 0, dt <= 5.0, amps > 0 { total += amps * dt / 3600.0 }
            }
            lastSec = s.offsetSec
        }
        return total
    }

    /// 单次骑行母线回收电量（Ah），正值表示回充进电池。
    public var busRegenAh: Double {
        var total = 0.0
        var lastSec: Double?
        for s in samples {
            guard let amps = busCurrentAmps(for: s) else { lastSec = nil; continue }
            if let prev = lastSec {
                let dt = s.offsetSec - prev
                if dt > 0, dt <= 5.0, amps < 0 { total += -amps * dt / 3600.0 }
            }
            lastSec = s.offsetSec
        }
        return total
    }

    /// 累计放电曲线（Ah），用于「母线放电曲线」；无有效功率/电压的点为 nil。
    public var busDischargeAhSeries: [Double?] {
        var total = 0.0
        var lastSec: Double?
        var series: [Double?] = []
        series.reserveCapacity(samples.count)
        for s in samples {
            guard let amps = busCurrentAmps(for: s) else {
                series.append(lastSec == nil ? nil : total)
                lastSec = nil
                continue
            }
            if let prev = lastSec {
                let dt = s.offsetSec - prev
                if dt > 0, dt <= 5.0, amps > 0 { total += amps * dt / 3600.0 }
            }
            lastSec = s.offsetSec
            series.append(total)
        }
        return series
    }

    public var voltageMin: Double? {
        samples.compactMap(\.voltageVolts).min()
    }

    public var voltageMax: Double? {
        samples.compactMap(\.voltageVolts).max()
    }

    public var avgVoltage: Double? {
        let volts = samples.compactMap(\.voltageVolts)
        guard !volts.isEmpty else { return nil }
        return volts.reduce(0, +) / Double(volts.count)
    }

    /// Sag under load: max voltage minus min voltage.
    public var maxVoltageDrop: Double? {
        guard let mn = voltageMin, let mx = voltageMax else { return nil }
        return max(0, mx - mn)
    }

    /// Percentage points consumed (positive = drained, negative = net charged).
    public var socDropPercent: Double? {
        guard let s = socStartPercent, let e = socEndPercent else { return nil }
        return s - e
    }

    /// Peak instantaneous draw in Wh/km (power / speed, samples above 1 km/h only).
    public var peakInstantWhPerKm: Double {
        var peak: Double = 0
        for sample in samples {
            guard let p = sample.powerWatts, sample.speedKmh > 1, p > 0 else { continue }
            peak = max(peak, p / sample.speedKmh)
        }
        return peak
    }

    public var controllerTempMin: Double? {
        samples.compactMap(\.controllerTempC).min()
    }

    public var controllerTempMax: Double? {
        samples.compactMap(\.controllerTempC).max()
    }

    public var avgControllerTempC: Double? {
        let temps = samples.compactMap(\.controllerTempC)
        guard !temps.isEmpty else { return nil }
        return temps.reduce(0, +) / Double(temps.count)
    }

    public var hasTrack: Bool {
        samples.filter(\.hasCoordinate).count >= 2
    }

    public var trackSamples: [RideSample] {
        samples.filter(\.hasCoordinate)
    }
}

/// Speed buckets shared by the track map and the ride list legend.
public enum RideSpeedBucket: Int, CaseIterable, Sendable {
    case slow = 0
    case cruise = 1
    case fast = 2
    case blast = 3

    public var maxKmh: Double {
        switch self {
        case .slow: return 20
        case .cruise: return 35
        case .fast: return 50
        case .blast: return .infinity
        }
    }

    public var title: String {
        switch self {
        case .slow: return "<20"
        case .cruise: return "20-35"
        case .fast: return "35-50"
        case .blast: return "50+ km/h"
        }
    }

    public static func bucket(for speedKmh: Double) -> RideSpeedBucket {
        if speedKmh < 20 { return .slow }
        if speedKmh < 35 { return .cruise }
        if speedKmh < 50 { return .fast }
        return .blast
    }
}
