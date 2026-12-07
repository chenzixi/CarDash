// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

#if os(iOS)
import Foundation

#if canImport(NinebotDashCore)
import NinebotDashCore
#endif

/// 渲染队列（非主线程）侧的骑行记录与速度校准服务。
///
/// `RenderPipeline` 每帧都有最新 `TelemetrySnapshot`，但它是非 MainActor 的；
/// 这个服务自身线程安全，负责 1 Hz 采样、落盘与校准积分，再用 `@MainActor` 回调把
/// 轻量状态推给 `DashboardController` 的 `@Published` 属性。
final class RideTelemetryService: @unchecked Sendable {

    /// 1 Hz 状态回传（骑行中里程 / 校准实时读数）。
    var onPublish: (@MainActor (RideRecorder.Live, SpeedCalibrationSession) -> Void)?
    /// 一条骑行成功落盘。
    var onRideSaved: (@MainActor (RideRecord) -> Void)?

    private let recorder = RideRecorder()
    private let store = RideStore.shared
    private let calibrationLock = NSLock()
    private var mirror = SpeedCalibrationSession()
    private var lastIngestUptime: TimeInterval = 0
    private var lastCalibrationUptime: TimeInterval = 0

    var isRecording: Bool { recorder.isRecording }
    var live: RideRecorder.Live { recorder.live }

    var calibrationSnapshot: SpeedCalibrationSession {
        calibrationLock.lock(); defer { calibrationLock.unlock() }
        return mirror
    }

    // MARK: - Recording

    func startRecording(sourceLabel: String, calibrationFactor: Double?) {
        recorder.start(sourceLabel: sourceLabel, calibrationFactor: calibrationFactor)
        publish()
    }

    func stopRecording() {
        guard recorder.isRecording else { return }
        let record = recorder.stop()
        publish()
        guard let record else { return }
        store.save(record)
        if let onRideSaved {
            Task { @MainActor in onRideSaved(record) }
        }
    }

    func discardRecording() {
        recorder.discard()
        publish()
    }

    func loadRecords() -> [RideRecord] {
        store.loadAll()
    }

    func deleteRecord(_ id: UUID) {
        store.delete(id: id)
    }

    // MARK: - Calibration

    func prepareCalibration(
        mode: SpeedCalibrationSession.Mode,
        baseFactor: Double,
        circumferenceMeters: Double,
        gearRatio: Double
    ) {
        calibrationLock.lock()
        mirror.reset()
        mirror.mode = mode
        mirror.baseFactor = min(max(baseFactor, 0.50), 1.50)
        mirror.baseCircumferenceMeters = circumferenceMeters
        mirror.baseGearRatio = max(0.2, gearRatio)
        let copy = mirror
        calibrationLock.unlock()
        publish(calibration: copy)
    }

    func beginCalibration(
        mode: SpeedCalibrationSession.Mode,
        baseFactor: Double,
        circumferenceMeters: Double,
        gearRatio: Double
    ) {
        calibrationLock.lock()
        mirror.start(
            mode: mode,
            baseFactor: baseFactor,
            baseCircumferenceMeters: circumferenceMeters,
            baseGearRatio: gearRatio
        )
        lastCalibrationUptime = 0
        let copy = mirror
        calibrationLock.unlock()
        publish(calibration: copy)
    }

    func cancelCalibration() {
        calibrationLock.lock()
        mirror.stop()
        let copy = mirror
        calibrationLock.unlock()
        publish(calibration: copy)
    }

    /// 结束采集并返回待写入的车速系数（不改配置，由主线程落库）。
    struct CalibrationResult {
        let factor: Double
        let deviationPercent: Double
        let gpsMeters: Double
    }

    func finishCalibration() -> CalibrationResult? {
        calibrationLock.lock()
        let factor = mirror.projectedFactor
        let deviation = mirror.deviationPercent ?? 0
        let gpsMeters = mirror.gpsDistanceKm * 1000.0
        mirror.stop()
        let copy = mirror
        calibrationLock.unlock()
        publish(calibration: copy)
        guard let factor else { return nil }
        return CalibrationResult(factor: factor, deviationPercent: deviation, gpsMeters: gpsMeters)
    }

    // MARK: - 1 Hz ingest

    func ingest(
        snapshot: TelemetrySnapshot,
        bms: BMSTelemetry? = nil,
        gpsKmh: Double,
        gpsAccuracy: Double,
        latitude: Double?,
        longitude: Double?,
        hasFix: Bool,
        nowUptime: TimeInterval
    ) {
        let recording = recorder.isRecording
        calibrationLock.lock()
        let calibrating = mirror.isRunning
        calibrationLock.unlock()
        guard recording || calibrating else { return }
        guard nowUptime - lastIngestUptime >= 0.95 else { return }
        let dt = max(0.2, min(2.0, nowUptime - lastIngestUptime))
        lastIngestUptime = nowUptime

        let accuracy = gpsAccuracy > 0 ? gpsAccuracy : -1
        let fixOK = hasFix && accuracy > 0 && accuracy <= 30

        if recording {
            recorder.ingest(
                date: Date(),
                speedKmh: snapshot.speedKmh,
                powerWatts: snapshot.vehiclePowerWatts,
                voltageVolts: snapshot.vehicleBatteryVoltage,
                batteryPercent: snapshot.vehicleBatteryPercent.map { Double($0) },
                bmsSocPercent: bms?.socPercent.map { Double($0) },
                bmsRemainingAh: bms?.remainingCapacityAh,
                bmsDesignAh: bms?.designCapacityAh,
                controllerTempC: snapshot.controllerTempC.map { Double($0) },
                latitude: fixOK ? latitude : nil,
                longitude: fixOK ? longitude : nil,
                gpsAccuracyMeters: fixOK ? accuracy : nil
            )
        }

        calibrationLock.lock()
        if mirror.isRunning {
            let ingDt = lastCalibrationUptime > 0 ? (nowUptime - lastCalibrationUptime) : dt
            lastCalibrationUptime = nowUptime
            mirror.ingest(
                bleKmh: snapshot.speedKmh,
                gpsKmh: gpsKmh,
                gpsAccuracy: accuracy,
                hasFix: hasFix,
                bleAvailable: snapshot.telemetrySource.isDirectBLE,
                dt: max(0.2, min(2.0, ingDt))
            )
        } else {
            mirror.lastBleKmh = snapshot.speedKmh
            mirror.lastGpsKmh = gpsKmh
            mirror.lastGpsAccuracy = accuracy
            mirror.hasGPSFix = hasFix
            mirror.hasBLESpeed = snapshot.telemetrySource.isDirectBLE
        }
        let copy = mirror
        calibrationLock.unlock()

        publish(calibration: copy)
    }

    // MARK: - Publish

    private func publish(calibration: SpeedCalibrationSession? = nil) {
        let liveCopy = recorder.live
        let calibCopy: SpeedCalibrationSession
        if let calibration {
            calibCopy = calibration
        } else {
            calibrationLock.lock()
            calibCopy = mirror
            calibrationLock.unlock()
        }
        guard let onPublish else { return }
        Task { @MainActor in
            onPublish(liveCopy, calibCopy)
        }
    }
}
#endif
