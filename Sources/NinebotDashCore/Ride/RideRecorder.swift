// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Throttled 1 Hz ride recorder. Ingest is called from the dashboard render queue,
/// so everything is guarded by a lock and never touches UIKit.
public final class RideRecorder: @unchecked Sendable {

    public struct Live: Sendable, Equatable {
        public var isRecording: Bool
        public var startedAt: Date?
        public var distanceKm: Double
        public var durationSec: Double
        public var sampleCount: Int

        public init(
            isRecording: Bool = false,
            startedAt: Date? = nil,
            distanceKm: Double = 0,
            durationSec: Double = 0,
            sampleCount: Int = 0
        ) {
            self.isRecording = isRecording
            self.startedAt = startedAt
            self.distanceKm = distanceKm
            self.durationSec = durationSec
            self.sampleCount = sampleCount
        }
    }

    /// Rides shorter than this are treated as accidental taps and discarded.
    public static let minDurationSec: Double = 20
    public static let minDistanceKm: Double = 0.03
    /// Sampling interval for persisted samples.
    public static let sampleIntervalSec: Double = 1.0

    private let lock = NSLock()
    private var startedAt: Date?
    private var lastSampleAt: Date?
    private var distanceKm: Double = 0
    /// 最近一次有效的（>0.2 km/h）速度，用于链路中断期间的回填。
    private var lastValidSpeedKmh: Double = 0
    private var samples: [RideSample] = []
    private var sourceLabel: String = ""
    private var calibrationFactor: Double?

    public init() {}

    public var isRecording: Bool {
        lock.lock(); defer { lock.unlock() }
        return startedAt != nil
    }

    public var live: Live {
        lock.lock(); defer { lock.unlock() }
        return Live(
            isRecording: startedAt != nil,
            startedAt: startedAt,
            distanceKm: distanceKm,
            durationSec: startedAt.map { Date().timeIntervalSince($0) } ?? 0,
            sampleCount: samples.count
        )
    }

    public func start(at date: Date = Date(), sourceLabel: String, calibrationFactor: Double?) {
        lock.lock(); defer { lock.unlock() }
        self.startedAt = date
        self.lastSampleAt = date
        self.distanceKm = 0
        self.lastValidSpeedKmh = 0
        self.samples = []
        self.sourceLabel = sourceLabel
        self.calibrationFactor = calibrationFactor
    }

    /// Stops the ride and returns it, or nil when the ride was too short to keep.
    public func stop(at date: Date = Date()) -> RideRecord? {
        lock.lock(); defer { lock.unlock() }
        guard let started = startedAt else { return nil }
        let duration = date.timeIntervalSince(started)
        let record = RideRecord(
            startedAt: started,
            endedAt: date,
            sourceLabel: sourceLabel,
            samples: samples,
            calibrationFactor: calibrationFactor
        )
        resetLocked()
        guard duration >= RideRecorder.minDurationSec,
              record.distanceKm >= RideRecorder.minDistanceKm,
              record.samples.count >= 5 else {
            return nil
        }
        return record
    }

    /// Aborts without producing a record.
    public func discard() {
        lock.lock(); defer { lock.unlock() }
        resetLocked()
    }

    /// Appends a 1 Hz sample; `date` drives both dt and the sample offset.
    @discardableResult
    public func ingest(
        date: Date,
        speedKmh: Double,
        powerWatts: Double?,
        voltageVolts: Double?,
        batteryPercent: Double?,
        bmsSocPercent: Double? = nil,
        bmsRemainingAh: Double? = nil,
        bmsDesignAh: Double? = nil,
        controllerTempC: Double? = nil,
        latitude: Double?,
        longitude: Double?,
        gpsAccuracyMeters: Double?
    ) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard let started = startedAt else { return false }
        let dt: TimeInterval
        if let last = lastSampleAt {
            dt = date.timeIntervalSince(last)
        } else {
            dt = 0
        }
        guard dt >= 0.2 else { return false }
        // 链路中断 / App 被系统降频时 dt 可能几十秒；放宽容忍到 30 s，
        // 并且空档期用「上一有效速度」回填，避免整段距离按 0 或仅按 5 s 计入。
        let clampedDt = min(dt, 30.0)
        var effectiveSpeed = max(0, speedKmh)
        if effectiveSpeed < 0.2, lastValidSpeedKmh > 1.0, dt > 2.0 {
            effectiveSpeed = lastValidSpeedKmh
        }
        if speedKmh > 0.2 { lastValidSpeedKmh = speedKmh }
        let distanceDelta = effectiveSpeed * clampedDt / 3600.0
        distanceKm += distanceDelta
        lastSampleAt = date

        let sample = RideSample(
            offsetSec: date.timeIntervalSince(started),
            latitude: latitude,
            longitude: longitude,
            speedKmh: effectiveSpeed,
            powerWatts: powerWatts,
            voltageVolts: voltageVolts,
            batteryPercent: batteryPercent,
            bmsSocPercent: bmsSocPercent,
            bmsRemainingAh: bmsRemainingAh,
            bmsDesignAh: bmsDesignAh,
            controllerTempC: controllerTempC,
            distanceKm: distanceKm,
            gpsAccuracyMeters: gpsAccuracyMeters
        )
        samples.append(sample)

        // Keep one sample every >= 0.9 s; ingest itself is already throttled by the caller.
        return true
    }

    private func resetLocked() {
        startedAt = nil
        lastSampleAt = nil
        distanceKm = 0
        lastValidSpeedKmh = 0
        samples = []
        sourceLabel = ""
        calibrationFactor = nil
    }
}
