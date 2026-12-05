// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// GPS-based speed calibration session.
///
/// The dashboard's speed comes from `rpm × C_eff × 60 / 1000`, i.e. it is only as
/// accurate as the configured wheel circumference / pole pairs / gear ratio.
/// Instead of guessing those, ride a known-distance stretch and compare how far
/// the BLE speed says you went against how far GPS says you went:
///
///     ratio = Σ gpsSpeed·dt / Σ bleSpeed·dt
///     newFactor = oldFactor × ratio
///
/// One scale factor then absorbs every constant error at once.
public struct SpeedCalibrationSession: Sendable, Equatable {

    public enum Mode: String, CaseIterable, Sendable, Identifiable, Codable {
        case gpsRide
        case straight100

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .gpsRide: return "GPS 骑行校准"
            case .straight100: return "100 m 直线标定"
            }
        }

        public var subtitle: String {
            switch self {
            case .gpsRide: return "找一段开阔直路，骑满 500 m，自动比对 GPS 与车速积分"
            case .straight100: return "直路稳住油门骑过 100 m，适合快速复核系数"
            }
        }

        public var targetDistanceKm: Double {
            switch self {
            case .gpsRide: return 0.5
            case .straight100: return 0.1
            }
        }

        /// Below this speed a sample is not informative (GPS noise dominates).
        public var minSpeedKmh: Double {
            switch self {
            case .gpsRide: return 8
            case .straight100: return 12
            }
        }
    }

    public struct Point: Sendable, Equatable {
        public var offsetSec: Double
        public var bleKmh: Double
        public var gpsKmh: Double
    }

    // MARK: - Live state (always updated, even when idle)

    public var lastBleKmh: Double = 0
    public var lastGpsKmh: Double = 0
    public var lastGpsAccuracy: Double = -1
    public var hasGPSFix: Bool = false
    /// True when a real BLE/controller speed (not GPS fallback) is driving the dashboard.
    public var hasBLESpeed: Bool = false

    // MARK: - Session state

    public var mode: Mode = .gpsRide
    public var isRunning: Bool = false
    public var startedAt: Date?
    public var elapsedSec: Double = 0
    public var acceptedSec: Double = 0
    public var rejectedSec: Double = 0
    public var bleDistanceKm: Double = 0
    public var gpsDistanceKm: Double = 0
    public var bleSpeedSum: Double = 0
    public var gpsSpeedSum: Double = 0
    public var points: [Point] = []

    /// Snapshot of the config the factor will be applied on top of.
    public var baseFactor: Double = 1.0
    public var baseCircumferenceMeters: Double = 1.42
    public var baseGearRatio: Double = 1.0

    public init() {}

    // MARK: - Derived

    public var acceptedSpeedKmh: Double {
        guard acceptedSec > 0.1 else { return 0 }
        return gpsSpeedSum / acceptedSec
    }

    public var bleAverageKmh: Double {
        guard acceptedSec > 0.1 else { return 0 }
        return bleSpeedSum / acceptedSec
    }

    public var progress: Double {
        guard mode.targetDistanceKm > 0 else { return 0 }
        return min(1.0, gpsDistanceKm / mode.targetDistanceKm)
    }

    public var distanceRemainingMeters: Double {
        max(0, (mode.targetDistanceKm - gpsDistanceKm) * 1000.0)
    }

    /// GPS / BLE distance ratio; nil until both sides have meaningful distance.
    public var ratio: Double? {
        guard bleDistanceKm >= 0.02, gpsDistanceKm >= 0.02 else { return nil }
        return gpsDistanceKm / bleDistanceKm
    }

    public var deviationPercent: Double? {
        guard let ratio else { return nil }
        return (ratio - 1.0) * 100.0
    }

    public var projectedFactor: Double? {
        guard let ratio else { return nil }
        guard ratio.isFinite, ratio >= 0.60, ratio <= 1.60 else { return nil }
        return min(max(baseFactor * ratio, 0.50), 1.50)
    }

    /// Effective wheel circumference shown to the user (`C_eff` in `v = rpm × C_eff × 60 / 1000`).
    public var equivalentCircumferenceMeters: Double {
        baseCircumferenceMeters / max(0.2, baseGearRatio) * baseFactor
    }

    public var projectedCircumferenceMeters: Double {
        guard let f = projectedFactor else { return equivalentCircumferenceMeters }
        return baseCircumferenceMeters / max(0.2, baseGearRatio) * f
    }

    public var canApply: Bool {
        guard isRunning || gpsDistanceKm > 0 else { return false }
        return gpsDistanceKm >= mode.targetDistanceKm * 0.9
            && acceptedSec >= 8
            && projectedFactor != nil
    }

    // MARK: - Mutations

    public mutating func start(
        mode: Mode,
        baseFactor: Double,
        baseCircumferenceMeters: Double,
        baseGearRatio: Double,
        at date: Date = Date()
    ) {
        self.mode = mode
        self.isRunning = true
        self.startedAt = date
        self.elapsedSec = 0
        self.acceptedSec = 0
        self.rejectedSec = 0
        self.bleDistanceKm = 0
        self.gpsDistanceKm = 0
        self.bleSpeedSum = 0
        self.gpsSpeedSum = 0
        self.points = []
        self.baseFactor = min(max(baseFactor, 0.50), 1.50)
        self.baseCircumferenceMeters = baseCircumferenceMeters
        self.baseGearRatio = max(0.2, baseGearRatio)
    }

    public mutating func stop() {
        isRunning = false
    }

    public mutating func reset() {
        let keepMode = mode
        let keepBaseFactor = baseFactor
        let keepCirc = baseCircumferenceMeters
        let keepGear = baseGearRatio
        let keepBle = lastBleKmh
        let keepGps = lastGpsKmh
        let keepAcc = lastGpsAccuracy
        let keepFix = hasGPSFix
        let keepHasBLE = hasBLESpeed
        self = SpeedCalibrationSession()
        mode = keepMode
        baseFactor = keepBaseFactor
        baseCircumferenceMeters = keepCirc
        baseGearRatio = keepGear
        lastBleKmh = keepBle
        lastGpsKmh = keepGps
        lastGpsAccuracy = keepAcc
        hasGPSFix = keepFix
        hasBLESpeed = keepHasBLE
    }

    /// Feeds one 1 Hz tick. Quality gates: GPS fix, tight accuracy, both speeds above the mode minimum.
    public mutating func ingest(
        bleKmh: Double,
        gpsKmh: Double,
        gpsAccuracy: Double,
        hasFix: Bool,
        bleAvailable: Bool,
        dt: Double
    ) {
        lastBleKmh = max(0, bleKmh)
        lastGpsKmh = max(0, gpsKmh)
        lastGpsAccuracy = gpsAccuracy
        hasGPSFix = hasFix
        hasBLESpeed = bleAvailable

        guard isRunning else { return }
        let step = min(max(dt, 0.2), 2.0)
        elapsedSec += step

        guard hasFix, gpsAccuracy > 0, gpsAccuracy <= 12, bleAvailable,
              bleKmh >= mode.minSpeedKmh, gpsKmh >= mode.minSpeedKmh else {
            rejectedSec += step
            return
        }

        acceptedSec += step
        bleSpeedSum += bleKmh * step
        gpsSpeedSum += gpsKmh * step
        bleDistanceKm += bleKmh * step / 3600.0
        gpsDistanceKm += gpsKmh * step / 3600.0

        points.append(Point(offsetSec: elapsedSec, bleKmh: bleKmh, gpsKmh: gpsKmh))
        if points.count > 240 {
            points.removeFirst(points.count - 240)
        }
    }
}
