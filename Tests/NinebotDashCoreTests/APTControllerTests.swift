// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import XCTest
@testable import NinebotDashCore

/// Synthetic APT legacy (32-byte `0xDF`) frame builder used to lock the read-only decoder behaviour.
private enum MockAPTFrameBuilder {
    static func liveFrame(
        voltageDeciVolts: Int = 7210,
        busCurrentDeciAmps: Int = 500,
        rpm: Int = 3200,
        mosTempRaw: UInt8 = 55,
        motorTempRaw: UInt8 = 30,
        gearRaw: UInt8 = 5,
        currentFaults: UInt16 = 0
    ) -> Data {
        var f = [UInt8](repeating: 0, count: 32)
        f[0] = 0xDF
        f[2] = UInt8(voltageDeciVolts & 0xFF)
        f[3] = UInt8((voltageDeciVolts >> 8) & 0xFF)
        let currentRaw = Self.signMagnitude(busCurrentDeciAmps)
        f[4] = UInt8(currentRaw & 0xFF)
        f[5] = UInt8((currentRaw >> 8) & 0xFF)
        let rpmRaw = Self.signMagnitude(rpm)
        f[6] = UInt8(rpmRaw & 0xFF)
        f[7] = UInt8((rpmRaw >> 8) & 0xFF)
        f[8] = mosTempRaw
        f[12] = motorTempRaw
        f[19] = UInt8(currentFaults & 0xFF)
        f[20] = UInt8((currentFaults >> 8) & 0xFF)
        f[30] = gearRaw
        return Data(f)
    }

    static func infoFrame(modelCode: UInt16) -> Data {
        var f = [UInt8](repeating: 0, count: 32)
        f[0] = 0xFB
        f[8] = UInt8(modelCode & 0xFF)
        f[9] = UInt8((modelCode >> 8) & 0xFF)
        return Data(f)
    }

    private static func signMagnitude(_ value: Int) -> Int {
        value < 0 ? ((abs(value) & 0x7FFF) | 0x8000) : value
    }
}

final class APTControllerTests: XCTestCase {

    private func makeConfig() -> ExternalControllerConfig {
        ExternalControllerConfig(enabled: true, kind: .aptLegacy, deviceNameHint: "APT-T400")
    }

    func testLiveFrameDecodesVoltageCurrentPowerAndTemps() {
        let driver = APTControllerDriver()
        var telemetry = ExternalControllerTelemetry()
        let result = driver.ingestNotification(
            MockAPTFrameBuilder.liveFrame(),
            into: &telemetry,
            config: makeConfig(),
            now: Date(),
            uptime: 10.0
        )

        XCTAssertEqual(result.validFrames, 1)
        XCTAssertTrue(result.telemetryUpdated)
        XCTAssertEqual(telemetry.packVoltageVolts ?? 0, 72.10, accuracy: 0.001)
        XCTAssertEqual(telemetry.lineCurrentAmps ?? 0, 50.0, accuracy: 0.001)
        // 72.10 V * 50.0 A = 3605 W
        XCTAssertEqual(telemetry.powerWatts ?? 0, 3605.0, accuracy: 0.5)
        XCTAssertEqual(telemetry.peakPowerWatts, 3605.0, accuracy: 0.5)
        XCTAssertEqual(telemetry.rawRpm, 3200)
        XCTAssertEqual(telemetry.controllerTempC, 45)
        XCTAssertEqual(telemetry.motorTempC, 60)
        XCTAssertEqual(telemetry.gear, 3)
        XCTAssertNil(telemetry.speedKmh, "APT legacy driver must not fabricate a road speed")
    }

    func testNegativeCurrentUsesSignMagnitudeAndTracksRegenPeak() {
        let driver = APTControllerDriver()
        var telemetry = ExternalControllerTelemetry()
        _ = driver.ingestNotification(
            MockAPTFrameBuilder.liveFrame(busCurrentDeciAmps: -125),
            into: &telemetry,
            config: makeConfig(),
            now: Date(),
            uptime: 11.0
        )

        XCTAssertEqual(telemetry.lineCurrentAmps ?? 0, -12.5, accuracy: 0.001)
        XCTAssertEqual(telemetry.powerWatts ?? 0, -901.25, accuracy: 0.5)
        XCTAssertEqual(telemetry.peakRegenWatts, -901.25, accuracy: 0.5)
        XCTAssertEqual(telemetry.peakPowerWatts, 0, accuracy: 0.001)
    }

    func testOutOfRangeValuesAreDroppedInsteadOfShown() {
        let driver = APTControllerDriver()
        var telemetry = ExternalControllerTelemetry()
        // 250.00 V is physically impossible on these controllers; must not reach the dashboard.
        _ = driver.ingestNotification(
            MockAPTFrameBuilder.liveFrame(voltageDeciVolts: 25000),
            into: &telemetry,
            config: makeConfig(),
            now: Date(),
            uptime: 12.0
        )

        XCTAssertNil(telemetry.packVoltageVolts)
        XCTAssertNil(telemetry.powerWatts)
    }

    func testAccumulatorResyncsGarbageSplitAndCoalescedFrames() {
        let accumulator = APTFrameAccumulator()
        let frame = MockAPTFrameBuilder.liveFrame()
        var stream = Data([0x00, 0x11, 0x22])
        stream.append(frame)
        stream.append(MockAPTFrameBuilder.infoFrame(modelCode: 400))

        let r1 = accumulator.feed(stream.prefix(7))
        let r2 = accumulator.feed(stream.subdata(in: 7..<40))
        let r3 = accumulator.feed(stream.subdata(in: 40..<stream.count))
        let frames = r1.frames + r2.frames + r3.frames

        XCTAssertEqual(frames.count, 2)
        XCTAssertEqual(frames[0][0], 0xDF)
        XCTAssertEqual(frames[1][0], 0xFB)
        XCTAssertGreaterThan(r1.droppedBytes + r2.droppedBytes + r3.droppedBytes, 0)
    }

    func testInfoFrameExposesModelWithoutTouchingConfig() {
        let driver = APTControllerDriver()
        var telemetry = ExternalControllerTelemetry()
        let result = driver.ingestNotification(
            MockAPTFrameBuilder.infoFrame(modelCode: 400),
            into: &telemetry,
            config: makeConfig(),
            now: Date(),
            uptime: 13.0
        )

        XCTAssertTrue(result.autoParamsUpdated)
        XCTAssertEqual(telemetry.autoParams.controllerModel, "APT 400")
    }

    func testNameMatchingAcceptsAPTAndRejectsLookalikes() {
        let driver = APTControllerDriver()
        let apt = BLEDiscoveredDevice(
            id: "1", name: "APT-6C1F", rssi: -50, advertisesNUS: false, advertisedServiceUUIDs: []
        )
        let chinese = BLEDiscoveredDevice(
            id: "2", name: "APT安沛动力", rssi: -60, advertisesNUS: false, advertisedServiceUUIDs: []
        )
        let lookalike = BLEDiscoveredDevice(
            id: "3", name: "ADAPTER-DMX", rssi: -60, advertisesNUS: false, advertisedServiceUUIDs: []
        )

        XCTAssertTrue(driver.matchesDiscoveredDevice(apt))
        XCTAssertTrue(driver.matchesDiscoveredDevice(chinese))
        XCTAssertFalse(driver.matchesDiscoveredDevice(lookalike))
    }

    func testRegistryResolvesAPTDriverAndProfile() {
        let driver = ExternalControllerRegistry.makeDriver(for: .aptLegacy)
        XCTAssertEqual(driver.kind, .aptLegacy)
        XCTAssertTrue(driver.bleProfile.allCandidateServiceUUIDs.contains("0000FFE0-0000-1000-8000-00805F9B34FB"))
        XCTAssertTrue(ExternalControllerKind.allCases.contains(.aptLegacy))
    }

    func testKeepaliveSendsVendorProbeOnlyWhenStreamIsSilent() {
        let driver = APTControllerDriver()

        // Right after connect: stay quiet, give the module a chance to stream on its own.
        XCTAssertNil(driver.makeReadOnlyKeepaliveIfNeeded(
            uptime: 0.7, connectedAtUptime: 0.5, lastValidFrameUptime: nil, lastKeepaliveUptime: nil
        ))
        // Still silent: send the vendor probe frame.
        XCTAssertEqual(
            driver.makeReadOnlyKeepaliveIfNeeded(
                uptime: 1.0, connectedAtUptime: 0.5, lastValidFrameUptime: nil, lastKeepaliveUptime: nil
            ),
            APTBLEConstants.probePacket
        )
        // Streaming healthily: no writes at all.
        XCTAssertNil(driver.makeReadOnlyKeepaliveIfNeeded(
            uptime: 5.0, connectedAtUptime: 0.5, lastValidFrameUptime: 4.8, lastKeepaliveUptime: 2.0
        ))
    }
}
