// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import XCTest
@testable import NinebotDashCore

final class APTNeoPoloA8DriverTests: XCTestCase {

    private func makeConfig() -> ExternalControllerConfig {
        ExternalControllerConfig(enabled: true, kind: .aptA8, deviceNameHint: "APTNeoPolo")
    }

    /// 31-byte realtime payload (big-endian), mirrors the A8 `0x24 / 0x01` layout.
    private static func samplePayload() -> [UInt8] {
        var p = [UInt8](repeating: 0, count: 31)
        // 72.4 V (little-endian)
        p[0] = 0xD4; p[1] = 0x02
        // 12.3 A bus current (little-endian)
        p[2] = 0x7B; p[3] = 0x00
        // 300 rpm (little-endian)
        p[4] = 0x2C; p[5] = 0x01
        // controller 45 C -> 100, motor 40 C -> 95
        p[6] = 100; p[7] = 95
        // 20.0 A phase peak (little-endian)
        p[8] = 0xC8; p[9] = 0x00
        // 3.6 V throttle (little-endian)
        p[10] = 0x68; p[11] = 0x01
        // gear 3
        p[12] = 0x03
        return p
    }

    func testRealtimeFrameDecodesVoltageCurrentPowerTempsAndGear() {
        let driver = APTNeoPoloA8Driver()
        var telemetry = ExternalControllerTelemetry()
        let frame = APTNeoPoloA8Constants.frame(type: 0x24, sequence: 0x01, payload: Self.samplePayload())

        let result = driver.ingestNotification(
            frame,
            into: &telemetry,
            config: makeConfig(),
            now: Date(),
            uptime: 10.0
        )

        XCTAssertEqual(result.validFrames, 1)
        XCTAssertTrue(result.telemetryUpdated)
        XCTAssertEqual(telemetry.packVoltageVolts ?? 0, 72.4, accuracy: 0.001)
        XCTAssertEqual(telemetry.lineCurrentAmps ?? 0, 12.3, accuracy: 0.001)
        XCTAssertEqual(telemetry.rawRpm, 300)
        XCTAssertEqual(telemetry.controllerTempC, 45)
        XCTAssertEqual(telemetry.motorTempC, 40)
        XCTAssertEqual(telemetry.gear, 3)
        // 72.4 V * 12.3 A = 890.52 W
        XCTAssertEqual(telemetry.powerWatts ?? 0, 890.52, accuracy: 0.5)
        // Road speed derived from controller RPM: 300 raw -> 60 motor rpm -> ~5.11 km/h
        XCTAssertEqual(telemetry.motorRpm ?? 0, 60.0, accuracy: 0.001)
        XCTAssertEqual(telemetry.speedKmh ?? 0, 5.112, accuracy: 0.01)
        XCTAssertNotNil(telemetry.lastSpeedUpdatedAt)
        XCTAssertNotNil(telemetry.lastSpeedUpdatedUptime)
    }

    func testTamperedChecksumFrameIsDropped() {
        let driver = APTNeoPoloA8Driver()
        var telemetry = ExternalControllerTelemetry()
        var frame = Array(APTNeoPoloA8Constants.frame(
            type: 0x24,
            sequence: 0x01,
            payload: Self.samplePayload()
        ))
        frame[frame.count - 1] ^= 0xFF

        let result = driver.ingestNotification(
            Data(frame),
            into: &telemetry,
            config: makeConfig(),
            now: Date(),
            uptime: 10.0
        )

        XCTAssertEqual(result.validFrames, 0)
        XCTAssertNil(telemetry.packVoltageVolts)
    }

    func testNameMatchingAcceptsNeoPoloAndRejectsLegacyPrefix() {
        let driver = APTNeoPoloA8Driver()
        let neoPolo = BLEDiscoveredDevice(id: "1", name: "APTNeoPolo", rssi: -78, advertisesNUS: false, advertisedServiceUUIDs: ["FFE0"])
        let legacy = BLEDiscoveredDevice(id: "2", name: "APT-6C1F", rssi: -60, advertisesNUS: false, advertisedServiceUUIDs: ["FFE0"])
        XCTAssertTrue(driver.matchesDiscoveredDevice(neoPolo))
        XCTAssertFalse(driver.matchesDiscoveredDevice(legacy))
    }

    func testRegistryResolvesA8DriverAndSharedChannelProfile() {
        let driver = ExternalControllerRegistry.makeDriver(for: .aptA8)
        XCTAssertEqual(driver.kind, .aptA8)
        XCTAssertTrue(driver.bleProfile.writeNotifyCharacteristicShared)
        // A8 owns a single shared channel: no diagnostic mirroring onto the second
        // writable characteristic, and a wider silent-frame window (it skips polls).
        XCTAssertFalse(driver.bleProfile.mirrorWriteToExtraCharacteristics)
        XCTAssertEqual(driver.bleProfile.staleFrameTimeoutOverrideSec, 10.0)
        XCTAssertTrue(ExternalControllerKind.allCases.contains(.aptA8))
    }

    func testLegacyDriverRejectsNeoPoloName() {
        let legacy = APTControllerDriver()
        let neoPolo = BLEDiscoveredDevice(id: "1", name: "APTNeoPolo", rssi: -78, advertisesNUS: false, advertisedServiceUUIDs: ["FFE0"])
        XCTAssertFalse(legacy.matchesDiscoveredDevice(neoPolo))
    }
}
