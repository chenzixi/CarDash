// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Protocol constants for the APT NeoPolo "A8" BLE controller family (newer firmware,
/// advertised as `APTNeoPolo` / `i2616e`). This is a different frame family from the
/// legacy 32-byte `0xDF` APT protocol: A8 frames carry a header `0xA8`, a two-byte prefix,
/// type/sequence/length bytes, a payload and a two-byte lookup-table checksum.
///
/// Read-only by design: the only bytes ever written are the vendor realtime request frame.
/// No parameter, self-learning, OTA or limit write is implemented anywhere in this driver.
public enum APTNeoPoloA8Constants {
    /// Primary / fallback serial-passthrough services used by the A8 module batch.
    public static let preferredServiceUUIDs = [
        "0000FFE0-0000-1000-8000-00805F9B34FB"
    ]
    public static let fallbackServiceUUIDs = [
        "0000FF00-0000-1000-8000-00805F9B34FB"
    ]

    /// Transparent-transfer candidates. On A8 the write and notify characteristic are the
    /// same GATT characteristic.
    public static let candidateDataUUIDs = [
        "0000FFE1-0000-1000-8000-00805F9B34FB",
        "0000FFE2-0000-1000-8000-00805F9B34FB",
        "0000FF01-0000-1000-8000-00805F9B34FB",
        "0000FF02-0000-1000-8000-00805F9B34FB"
    ]

    /// Realtime request frame: `A8 02 01 24 01 1F 3E 4F`.
    public static let realtimeRequestFrame = Data([0xA8, 0x02, 0x01, 0x24, 0x01, 0x1F, 0x3E, 0x4F])

    /// Frame header byte.
    public static let frameHeader: UInt8 = 0xA8

    /// Checksum lookup tables extracted from the vendor reference implementation.
    /// ck0 = tableL[sum & 0xFF], ck1 = tableM[255 - (sum & 0xFF)].
    private static let checksumL: [UInt8] = [
        0xB3, 0xA5, 0xC4, 0x33, 0x6C, 0x62, 0x0F, 0x0A, 0x05, 0x7F, 0x45, 0x02, 0x8D, 0xD9, 0x9D, 0x0C,
        0x7F, 0x13, 0xFD, 0x00, 0xA2, 0xE8, 0x05, 0x92, 0x2E, 0xBF, 0x4F, 0x83, 0x30, 0x80, 0xF5, 0x14,
        0x2F, 0xA7, 0x54, 0xC0, 0x10, 0x97, 0x10, 0x2A, 0x37, 0x30, 0x59, 0x55, 0xEF, 0xA3, 0x6C, 0x13,
        0x0C, 0x85, 0x5C, 0xC0, 0xCF, 0x23, 0x12, 0x2F, 0x09, 0x16, 0x92, 0xE5, 0x83, 0x17, 0x81, 0x85,
        0x9E, 0x14, 0xE4, 0x8C, 0x37, 0x83, 0x2B, 0x3E, 0xCD, 0xF6, 0x6E, 0xE1, 0xE6, 0xEF, 0xF6, 0x28,
        0xAE, 0xF6, 0xFF, 0xF2, 0xE2, 0xEA, 0xBC, 0x35, 0xEC, 0x95, 0x9C, 0x34, 0x50, 0x82, 0xCC, 0xF9,
        0x46, 0x13, 0xFD, 0xFF, 0xA8, 0xCE, 0x67, 0x2F, 0x0F, 0xF8, 0x0E, 0x0D, 0x3A, 0x65, 0x44, 0x34,
        0xAF, 0x8E, 0x6F, 0x00, 0xA4, 0xE4, 0x0C, 0x8A, 0x1F, 0x64, 0xF4, 0xD9, 0x5D, 0x6C, 0xDE, 0x56,
        0x71, 0xCD, 0x26, 0x81, 0x2D, 0x21, 0xCD, 0xE3, 0x45, 0x5F, 0xC0, 0x43, 0xB2, 0xAC, 0x5D, 0x1D,
        0x55, 0x74, 0x33, 0x50, 0xDD, 0xBA, 0x09, 0x17, 0xEA, 0xAC, 0x22, 0x3A, 0x72, 0x7B, 0xC0, 0x86,
        0x65, 0x69, 0xE7, 0x7A, 0x8C, 0x24, 0x63, 0x43, 0xB7, 0x52, 0x0D, 0xEB, 0x17, 0x6D, 0x49, 0xCD,
        0xE9, 0xD1, 0xD3, 0x4C, 0x54, 0x13, 0xBC, 0xC4, 0x95, 0x95, 0xAF, 0xC1, 0x59, 0x57, 0x79, 0x6F,
        0x6A, 0x10, 0xC8, 0x52, 0x8E, 0x7E, 0x33, 0x37, 0xAD, 0xFA, 0x7B, 0x6B, 0x31, 0x4F, 0x11, 0x2A,
        0xB2, 0xCC, 0xD8, 0x5A, 0xD3, 0x98, 0x2B, 0x7A, 0x67, 0x46, 0x22, 0xD5, 0xD9, 0xA9, 0x11, 0xFB,
        0xCA, 0xEA, 0x52, 0x71, 0xFB, 0xD7, 0x45, 0xA8, 0x6E, 0x7E, 0x94, 0x2C, 0xC8, 0xFB, 0xBC, 0x1E,
        0xFA, 0x8E, 0xC9, 0xE4, 0x20, 0xF1, 0x60, 0x1F, 0xA9, 0xE8, 0x03, 0xDD, 0xB9, 0x19, 0x91, 0x11
    ]
    private static let checksumM: [UInt8] = [
        0x27, 0xCB, 0x05, 0x99, 0x07, 0x6D, 0x96, 0xBC, 0x57, 0x8C, 0x4A, 0xAD, 0xA0, 0x9E, 0x8F, 0xAF,
        0x68, 0x20, 0xBC, 0x4F, 0x56, 0x2D, 0x51, 0x99, 0x97, 0x4F, 0x80, 0x8B, 0x7F, 0x95, 0xED, 0xCA,
        0x74, 0xE6, 0xB3, 0x94, 0x08, 0x94, 0xA7, 0xF6, 0x65, 0x34, 0xE0, 0x3F, 0xEE, 0xAE, 0x77, 0xB4,
        0x23, 0x90, 0x8B, 0x85, 0xC5, 0xA8, 0x88, 0x00, 0x3B, 0xD1, 0xA9, 0x05, 0x35, 0x0D, 0xBC, 0xBA,
        0x8F, 0xD4, 0x26, 0x7F, 0x78, 0xAC, 0x26, 0x25, 0xD3, 0xFA, 0x5E, 0x5A, 0xDD, 0x18, 0x8F, 0x68,
        0x11, 0xA7, 0xA4, 0x20, 0x49, 0x27, 0xF2, 0x10, 0x25, 0xC5, 0xBE, 0xFD, 0xB0, 0x73, 0xFF, 0x8D,
        0x41, 0x3E, 0x66, 0x43, 0xA0, 0xDC, 0x9C, 0xB0, 0x6A, 0x85, 0xCB, 0xE8, 0xB7, 0x05, 0x5F, 0x34,
        0xF9, 0x0E, 0x0E, 0x06, 0x28, 0xD2, 0x15, 0x32, 0x1C, 0xD1, 0xC5, 0x5A, 0x3A, 0xF0, 0x3F, 0xAA,
        0x52, 0xCC, 0x7C, 0xC6, 0xC8, 0x4D, 0x90, 0x01, 0xF2, 0x7E, 0x2F, 0xD0, 0xC2, 0x9C, 0x70, 0x7E,
        0xA5, 0x6D, 0xD1, 0x21, 0xAA, 0xD2, 0x7B, 0xCC, 0xE7, 0xA0, 0xC8, 0x06, 0x19, 0xAC, 0x03, 0x7B,
        0x8A, 0x25, 0x6F, 0xF2, 0x38, 0x27, 0x8A, 0x7F, 0x33, 0x8C, 0x92, 0xFA, 0x47, 0x06, 0x49, 0xAF,
        0xDB, 0x6B, 0xF6, 0x57, 0x19, 0x4F, 0xAC, 0x48, 0x4F, 0xD8, 0xCE, 0xE8, 0x95, 0xCE, 0xD3, 0x67,
        0xB1, 0xF2, 0x47, 0xAE, 0x37, 0x91, 0x12, 0x92, 0xF5, 0x58, 0xFD, 0x4E, 0x8D, 0x6A, 0x72, 0x30,
        0x64, 0xB0, 0x83, 0x92, 0xBB, 0x70, 0x2F, 0x0C, 0x1C, 0x22, 0xE0, 0xE8, 0xF8, 0x7F, 0x37, 0xD6,
        0x8E, 0xDA, 0x0C, 0xE1, 0x0E, 0xB3, 0xB1, 0xA2, 0xFF, 0x8A, 0x77, 0xB4, 0xDE, 0xF1, 0x74, 0x68,
        0x08, 0xE5, 0x83, 0xB9, 0xDA, 0x5E, 0x8B, 0x82, 0x16, 0x25, 0x05, 0xEE, 0x88, 0xE6, 0xB8, 0x30
    ]

    public static func matchesName(_ rawName: String) -> Bool {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !name.isEmpty else { return false }
        return name.contains("NEOPOLO") || name.contains("I2616E")
    }

    static func verifyChecksum(_ frame: [UInt8]) -> Bool {
        guard frame.count >= 8 else { return false }
        var sum = 0
        for i in 1..<(frame.count - 2) {
            sum = (sum + Int(frame[i])) & 0xFFFF
        }
        let low = sum & 0xFF
        let expected0 = checksumL[low]
        let expected1 = checksumM[255 - low]
        return frame[frame.count - 2] == expected0 && frame[frame.count - 1] == expected1
    }

    /// Builds a checksummed A8 frame (used by tests and any future read-only poll request).
    public static func frame(type: UInt8, sequence: UInt8, payload: [UInt8]) -> Data {
        var body: [UInt8] = [frameHeader, 0x02, 0x01, type, sequence, UInt8(payload.count)] + payload
        var sum = 0
        for i in 1..<body.count {
            sum = (sum + Int(body[i])) & 0xFFFF
        }
        let low = sum & 0xFF
        body.append(checksumL[low])
        body.append(checksumM[255 - low])
        return Data(body)
    }

    public static var bleProfileStatic: ControllerBLEProfile {
        ControllerBLEProfile(
            preferredServiceUUIDs: preferredServiceUUIDs,
            fallbackServiceUUIDs: fallbackServiceUUIDs,
            preferredNotifyUUIDs: candidateDataUUIDs,
            preferredWriteUUIDs: candidateDataUUIDs,
            nameHintPrefixes: ["NeoPolo", "i2616e"],
            skipMtuRequest: true,
            usesRandomAddressPerBoot: false,
            allowAnyNotifyCharacteristicFallback: true,
            writeNotifyCharacteristicShared: true,
            // A8 uses ONE characteristic (FFE1) for both write and notify. Mirroring every
            // poll onto FFE2 is a leftover diagnostic behaviour that the reference
            // implementation never does and that can disturb the controller.
            mirrorWriteToExtraCharacteristics: false,
            // A8 answers only part of the polls; a 5 s window forces a full BLE
            // teardown/reconnect every time a poll is skipped.
            staleFrameTimeoutOverrideSec: 10.0
        )
    }
}

/// Resynchronizing frame extractor for A8 framed notifications.
private final class APTNeoPoloA8Accumulator {
    private var buffer: [UInt8] = []
    private let maxBufferBytes = 512

    func reset() {
        buffer.removeAll(keepingCapacity: true)
    }

    func feed(_ chunk: Data) -> (frames: [[UInt8]], dropped: Int) {
        buffer.append(contentsOf: chunk)
        if buffer.count > maxBufferBytes {
            buffer.removeFirst(buffer.count - maxBufferBytes)
        }

        var frames: [[UInt8]] = []
        var dropped = 0
        var i = 0
        while i < buffer.count {
            guard buffer[i] == APTNeoPoloA8Constants.frameHeader else {
                dropped += 1
                i += 1
                continue
            }
            guard i + 5 < buffer.count else { break }
            let p0 = buffer[i + 1]
            let p1 = buffer[i + 2]
            let prefixOK = (p0 == 2 && p1 == 1) || (p0 == 1 && p1 == 2)
            guard prefixOK else {
                dropped += 1
                i += 1
                continue
            }
            let length = Int(buffer[i + 5])
            guard length > 0, length <= 96 else {
                dropped += 1
                i += 1
                continue
            }
            let total = length + 8
            guard buffer.count - i >= total else { break }
            let frame = Array(buffer[i..<(i + total)])
            guard APTNeoPoloA8Constants.verifyChecksum(frame) else {
                dropped += 1
                i += 1
                continue
            }
            frames.append(frame)
            i += total
        }
        if i > 0 {
            buffer.removeFirst(i)
        }
        return (frames, dropped)
    }
}

/// Strictly read-only driver for APT NeoPolo A8 (newer) controllers.
public final class APTNeoPoloA8Driver: ExternalControllerDriver {
    public let kind: ExternalControllerKind = .aptA8

    public static let bleProfileStatic: ControllerBLEProfile = APTNeoPoloA8Constants.bleProfileStatic

    public var bleProfile: ControllerBLEProfile { Self.bleProfileStatic }

    private let accumulator = APTNeoPoloA8Accumulator()
    private var didAnnounceProtocol = false

    public init() {}

    public func reset() {
        accumulator.reset()
        didAnnounceProtocol = false
    }

    public func matchesDiscoveredDevice(_ device: BLEDiscoveredDevice) -> Bool {
        if device.advertisesNUS || device.looksLikeNinebotSN {
            return false
        }
        return APTNeoPoloA8Constants.matchesName(device.name)
    }

    public func recomputeDerivedMetrics(
        into telemetry: inout ExternalControllerTelemetry,
        config: ExternalControllerConfig
    ) {
        applyPower(into: &telemetry)
        applySpeed(into: &telemetry, config: config)
    }

    public func ingestNotification(
        _ chunk: Data,
        into telemetry: inout ExternalControllerTelemetry,
        config: ExternalControllerConfig,
        now: Date,
        uptime: TimeInterval
    ) -> ControllerDecodeResult {
        let (frames, dropped) = accumulator.feed(chunk)
        guard !frames.isEmpty else {
            return ControllerDecodeResult(validFrames: 0, droppedBytes: dropped)
        }

        var telemetryUpdated = false
        for frame in frames {
            let type = frame[3]
            let seq = frame[4]
            let length = Int(frame[5])
            let payload = Array(frame[6..<(6 + length)])
            // 0x24 / 0x01 carries the realtime status payload. 0x22 is a parameter-group response.
            guard type == 0x24, seq == 0x01 else { continue }
            if decodeRealtime(payload, into: &telemetry, now: now) {
                telemetryUpdated = true
            }
        }

        var diag: String?
        if telemetryUpdated && !didAnnounceProtocol {
            didAnnounceProtocol = true
            diag = "APT NeoPolo A8 协议已识别（A8 帧族）"
        }
        applySpeed(into: &telemetry, config: config)
        if telemetry.speedKmh != nil {
            telemetry.lastSpeedUpdatedAt = now
            telemetry.lastSpeedUpdatedUptime = uptime
        }
        telemetry.detectedProtocolLabel = "APT NeoPolo(A8)"

        return ControllerDecodeResult(
            validFrames: frames.count,
            droppedBytes: dropped,
            speedUpdated: telemetry.speedKmh != nil,
            telemetryUpdated: telemetryUpdated,
            autoParamsUpdated: false,
            protocolLabel: "APT NeoPolo(A8)",
            diagnosticMessage: diag
        )
    }

    public func makeReadOnlyKeepaliveIfNeeded(
        uptime: TimeInterval,
        connectedAtUptime: TimeInterval,
        lastValidFrameUptime: TimeInterval?,
        lastKeepaliveUptime: TimeInterval?
    ) -> Data? {
        let silent = lastValidFrameUptime == nil
        let minGap: TimeInterval = silent ? 0.45 : 1.5
        if let lastTx = lastKeepaliveUptime, (uptime - lastTx) < minGap {
            return nil
        }
        if let lastRx = lastValidFrameUptime, (uptime - lastRx) < 2.0 {
            return nil
        }
        guard (uptime - connectedAtUptime) >= 0.4 else { return nil }
        return APTNeoPoloA8Constants.realtimeRequestFrame
    }

    // MARK: - Decoding

    private func decodeRealtime(
        _ p: [UInt8],
        into t: inout ExternalControllerTelemetry,
        now: Date
    ) -> Bool {
        guard p.count >= 16 else { return false }
        var updated = false

        let volts = Double(Self.leU16(p, 0)) / 10.0
        if volts >= 15.0 && volts <= 135.0 {
            t.packVoltageVolts = volts
            updated = true
        }

        let amps = Double(Self.leS16(p, 2)) / 10.0
        if amps >= -350.0 && amps <= 650.0 {
            t.lineCurrentAmps = amps
            updated = true
        }

        let rpm = Self.leS16(p, 4)
        if abs(rpm) <= 20_000 {
            t.rawRpm = rpm
            t.motorRpm = Double(rpm)
            updated = true
        }

        let ctrlTemp = Int(p[6]) - 55
        if ctrlTemp >= -40 && ctrlTemp <= 160 {
            t.controllerTempC = ctrlTemp
            updated = true
        }

        let motorTemp = Int(p[7]) - 55
        if motorTemp >= 0 && motorTemp <= 250 {
            t.motorTempC = motorTemp
            updated = true
        }

        if p.count >= 9 {
            let phasePeak = Double(Self.leU16(p, 8)) / 10.0
            if phasePeak >= 0 && phasePeak <= 650.0 {
                t.phaseACurrentAmps = phasePeak
                updated = true
            }
        }

        if p.count >= 13 {
            let gear = Int(p[12] & 0x0F)
            if gear >= 0 && gear <= 6 {
                t.gear = gear
                updated = true
            }
        }

        if p.count >= 17 {
            t.faultFlags = UInt16(truncatingIfNeeded: Self.leU16(p, 15))
        }

        if updated {
            applyPower(into: &t)
            t.lastUpdatedAt = now
        }
        return updated
    }

    private func applyPower(into t: inout ExternalControllerTelemetry) {
        guard let v = t.packVoltageVolts, let a = t.lineCurrentAmps else { return }
        let watts = v * a
        t.powerWatts = watts
        if watts > t.peakPowerWatts { t.peakPowerWatts = watts }
        if watts < t.peakRegenWatts { t.peakRegenWatts = watts }
    }

    /// Converts the motor RPM reported by the controller into road speed (same
    /// pole-pair / gear-ratio / circumference formula as the FarDriver driver).
    private func applySpeed(into t: inout ExternalControllerTelemetry, config: ExternalControllerConfig) {
        guard let raw = t.rawRpm else { return }
        let (motorRpm, speedKmh) = FarDriverControllerDriver.computeSpeed(rawRpm: raw, config: config)
        t.motorRpm = motorRpm
        t.speedKmh = speedKmh
    }

    // MARK: - Byte helpers (little-endian, matching the captured A8 realtime frames)

    private static func leU16(_ b: [UInt8], _ i: Int) -> Int {
        guard b.count > i + 1 else { return 0 }
        return Int(b[i]) | (Int(b[i + 1]) << 8)
    }

    private static func leS16(_ b: [UInt8], _ i: Int) -> Int {
        let v = leU16(b, i)
        return v >= 0x8000 ? v - 0x10000 : v
    }
}
