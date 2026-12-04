// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Protocol constants for APT (安沛动力 / NeoPolo) legacy BLE controllers,
/// e.g. T300 / T400 / T500 "九号直上 / 极核直插" variants that expose a
/// built-in Bluetooth module and stream fixed 32-byte status frames.
///
/// Read-only by design: the only bytes ever written are the vendor's own
/// passive probe frames (`FD 48 55` with `FD 48 60` as fallback). No parameter,
/// self-learning, OTA or limit write is implemented anywhere in this driver.
public enum APTBLEConstants {
    /// Primary service candidates. APT modules use one of these generic
    /// serial-passthrough services depending on the BLE module batch.
    public static let preferredServiceUUIDs = [
        "0000FFE0-0000-1000-8000-00805F9B34FB"
    ]
    public static let fallbackServiceUUIDs = [
        "0000FFE5-0000-1000-8000-00805F9B34FB",
        "0000FF00-0000-1000-8000-00805F9B34FB",
        "0000FF01-0000-1000-8000-00805F9B34FB"
    ]

    /// Transparent-transfer characteristics commonly paired with the services above.
    public static let candidateDataUUIDs = [
        "0000FFE1-0000-1000-8000-00805F9B34FB",
        "0000FFE2-0000-1000-8000-00805F9B34FB",
        "0000FF01-0000-1000-8000-00805F9B34FB",
        "0000FF02-0000-1000-8000-00805F9B34FB",
        "0000FFF1-0000-1000-8000-00805F9B34FB",
        "0000FFF2-0000-1000-8000-00805F9B34FB",
        "0000FFEC-0000-1000-8000-00805F9B34FB"
    ]

    /// Vendor probe frames (passive request, controller answers with its status stream).
    public static let probePacket = Data([0xFD, 0x48, 0x55])
    public static let probeFallbackPacket = Data([0xFD, 0x48, 0x60])

    public static let frameLength = 32

    /// Known first-byte frame headers. `0xDF` carries live telemetry,
    /// `0xFB` carries model / build info, the rest are passively ignored.
    public static let frameHeaders: Set<UInt8> = [
        0xDF, 0xFB, 0xF0, 0xF2, 0xD2, 0xF6, 0xFE, 0xD5, 0xD6, 0xD7
    ]

    public static let liveFrameHeader: UInt8 = 0xDF
    public static let infoFrameHeader: UInt8 = 0xFB

    /// Advertised-name fingerprints. "ADAPTER"-style names must not match,
    /// so only prefix / explicit-token forms are accepted.
    public static let namePrefixes = ["APT", "APL"]

    public static func matchesName(_ rawName: String) -> Bool {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !name.isEmpty else { return false }
        if name.contains("安沛") { return true }
        if name.hasPrefix("APT") || name.hasPrefix("APL") { return true }
        return name.contains("APT-") || name.contains("APT ")
    }

    public static var bleProfileStatic: ControllerBLEProfile {
        ControllerBLEProfile(
            preferredServiceUUIDs: preferredServiceUUIDs,
            fallbackServiceUUIDs: fallbackServiceUUIDs,
            preferredNotifyUUIDs: candidateDataUUIDs,
            preferredWriteUUIDs: candidateDataUUIDs,
            nameHintPrefixes: ["APT", "APL"],
            skipMtuRequest: true,
            usesRandomAddressPerBoot: false,
            allowAnyNotifyCharacteristicFallback: true
        )
    }
}

/// Resynchronizing extractor for APT's fixed 32-byte notifications.
/// Handles split packets, coalesced multi-frame packets and leading/trailing noise.
public final class APTFrameAccumulator {
    private var buffer: [UInt8] = []
    private let maxBufferBytes: Int

    public init(maxBufferBytes: Int = 512) {
        self.maxBufferBytes = max(64, maxBufferBytes)
    }

    public func reset() {
        buffer.removeAll(keepingCapacity: true)
    }

    public func feed(_ chunk: Data) -> (frames: [[UInt8]], droppedBytes: Int) {
        guard !chunk.isEmpty else { return ([], 0) }
        buffer.append(contentsOf: chunk)
        if buffer.count > maxBufferBytes {
            buffer.removeFirst(buffer.count - maxBufferBytes)
        }

        var frames: [[UInt8]] = []
        var dropped = 0
        var i = 0
        while buffer.count - i >= APTBLEConstants.frameLength {
            guard APTBLEConstants.frameHeaders.contains(buffer[i]) else {
                dropped += 1
                i += 1
                continue
            }
            frames.append(Array(buffer[i..<(i + APTBLEConstants.frameLength)]))
            i += APTBLEConstants.frameLength
        }
        if i > 0 {
            buffer.removeFirst(i)
        }
        // Trim leading garbage so the next chunk can sync immediately.
        if let firstSync = buffer.firstIndex(where: { APTBLEConstants.frameHeaders.contains($0) }) {
            if firstSync > 0 {
                dropped += firstSync
                buffer.removeFirst(firstSync)
            }
        } else if !buffer.isEmpty {
            dropped += buffer.count
            buffer.removeAll(keepingCapacity: true)
        }
        return (frames, dropped)
    }
}

/// Strictly read-only `ExternalControllerDriver` for APT legacy controllers.
///
/// Field layout follows the vendor status frame family used by the APT mobile app
/// (`0xDF`, 32 bytes, little-endian). Voltage / bus current / RPM / MOS temperature /
/// gear follow the published layout; the driver validates every value into a sane
/// physical range and silently drops anything outside it, so an unexpected firmware
/// layout degrades to "no reading" instead of a wrong one on the dashboard.
public final class APTControllerDriver: ExternalControllerDriver {
    public let kind: ExternalControllerKind = .aptLegacy

    /// Shared profile used by the registry for scanning / candidate service lookup.
    public static let bleProfileStatic: ControllerBLEProfile = APTBLEConstants.bleProfileStatic

    public var bleProfile: ControllerBLEProfile { Self.bleProfileStatic }

    private let accumulator = APTFrameAccumulator()
    private var probeAttempts = 0
    private var didAnnounceProtocol = false

    public init() {}

    public func reset() {
        accumulator.reset()
        probeAttempts = 0
        didAnnounceProtocol = false
    }

    public func matchesDiscoveredDevice(_ device: BLEDiscoveredDevice) -> Bool {
        if device.advertisesNUS || device.looksLikeNinebotSN {
            return false
        }
        // Newer NeoPolo firmware speaks the A8 frame family, handled by APTNeoPoloA8Driver.
        let upper = device.name.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !upper.contains("NEOPOLO"), !upper.contains("I2616E") else { return false }
        if APTBLEConstants.matchesName(device.name) {
            return true
        }
        // Unnamed APT modules: only claim them when the saved name hint matches.
        return false
    }

    public func recomputeDerivedMetrics(
        into telemetry: inout ExternalControllerTelemetry,
        config: ExternalControllerConfig
    ) {
        applyPower(into: &telemetry)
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
        var autoParamsUpdated = false

        for frame in frames {
            if frame[0] == APTBLEConstants.liveFrameHeader {
                let ok = decodeLiveFrame(frame, into: &telemetry, now: now, uptime: uptime)
                telemetryUpdated = telemetryUpdated || ok
            } else if frame[0] == APTBLEConstants.infoFrameHeader {
                let ok = decodeInfoFrame(frame, into: &telemetry)
                autoParamsUpdated = autoParamsUpdated || ok
            }
        }

        var diag: String?
        if (telemetryUpdated || autoParamsUpdated) && !didAnnounceProtocol {
            didAnnounceProtocol = true
            diag = "APT 旧版协议已识别（32 字节 DF 帧）"
        }
        telemetry.detectedProtocolLabel = "APT 旧版(32B)"

        return ControllerDecodeResult(
            validFrames: frames.count,
            droppedBytes: dropped,
            speedUpdated: false,
            telemetryUpdated: telemetryUpdated,
            autoParamsUpdated: autoParamsUpdated,
            protocolLabel: "APT 旧版(32B)",
            diagnosticMessage: diag
        )
    }

    public func makeReadOnlyKeepaliveIfNeeded(
        uptime: TimeInterval,
        connectedAtUptime: TimeInterval,
        lastValidFrameUptime: TimeInterval?,
        lastKeepaliveUptime: TimeInterval?
    ) -> Data? {
        // Strictly read-only probe cadence: never touch controller parameters.
        let silent = lastValidFrameUptime == nil
        let minGap: TimeInterval = silent ? 0.45 : 1.5
        if let lastTx = lastKeepaliveUptime, (uptime - lastTx) < minGap {
            return nil
        }
        if let lastRx = lastValidFrameUptime, (uptime - lastRx) < 2.0 {
            return nil
        }

        if silent {
            // Bidirectional probe: the module normally only answers a vendor request,
            // so alternate both known frames if the first one stays unanswered.
            guard (uptime - connectedAtUptime) >= 0.4 else { return nil }
            probeAttempts += 1
            return probeAttempts % 2 == 1
                ? APTBLEConstants.probePacket
                : APTBLEConstants.probeFallbackPacket
        }

        probeAttempts += 1
        return probeAttempts % 3 == 0
            ? APTBLEConstants.probeFallbackPacket
            : APTBLEConstants.probePacket
    }

    // MARK: - Decoding

    private func decodeLiveFrame(
        _ f: [UInt8],
        into t: inout ExternalControllerTelemetry,
        now: Date,
        uptime: TimeInterval
    ) -> Bool {
        guard f.count >= APTBLEConstants.frameLength else { return false }
        var updated = false

        let volts = Double(u16LE(f, 2)) / 100.0
        if volts >= 15.0 && volts <= 135.0 {
            t.packVoltageVolts = volts
            updated = true
        }

        let amps = Double(signMagnitude16LE(f, 4)) / 10.0
        if amps >= -350.0 && amps <= 650.0 {
            t.lineCurrentAmps = amps
            updated = true
        }

        let rpm = signMagnitude16LE(f, 6)
        if abs(rpm) <= 20_000 {
            t.rawRpm = rpm
            t.motorRpm = Double(rpm)
            updated = true
        }

        let mosTemp = Int(f[8]) - 10
        if mosTemp >= -40 && mosTemp <= 160 {
            t.controllerTempC = mosTemp
            updated = true
        }

        let motorTemp = Int(f[12]) * 2
        if motorTemp >= 0 && motorTemp <= 250 {
            t.motorTempC = motorTemp
            updated = true
        }

        let gear = Int(f[30]) - 2
        if gear >= -2 && gear <= 6 {
            t.gear = gear
            updated = true
        }

        let currentFaults = u16LE(f, 19)
        t.faultFlags = UInt16(truncatingIfNeeded: currentFaults)

        if updated {
            applyPower(into: &t)
            t.lastUpdatedAt = now
        }
        return updated
    }

    /// `0xFB` carries the controller's model / build identity. We surface it as a
    /// display-only model string and never write it back into the user's config.
    private func decodeInfoFrame(
        _ f: [UInt8],
        into t: inout ExternalControllerTelemetry
    ) -> Bool {
        guard f.count >= APTBLEConstants.frameLength else { return false }
        let code = u16LE(f, 8)
        guard code != 0 else { return false }
        var params = t.autoParams
        params.controllerModel = "APT \(code)"
        t.autoParams = params
        return true
    }

    private func applyPower(into t: inout ExternalControllerTelemetry) {
        guard let v = t.packVoltageVolts, let a = t.lineCurrentAmps else { return }
        let watts = v * a
        t.powerWatts = watts
        if watts > t.peakPowerWatts { t.peakPowerWatts = watts }
        if watts < t.peakRegenWatts { t.peakRegenWatts = watts }
    }

    // MARK: - Byte helpers

    private func u16LE(_ b: [UInt8], _ i: Int) -> Int {
        guard b.count > i + 1 else { return 0 }
        return Int(b[i]) | (Int(b[i + 1]) << 8)
    }

    /// APT status frames encode signed values as sign-magnitude (bit 15 = sign),
    /// not two's complement.
    private func signMagnitude16LE(_ b: [UInt8], _ i: Int) -> Int {
        let raw = u16LE(b, i)
        if (raw & 0x8000) != 0 {
            return -(raw & 0x7FFF)
        }
        return raw
    }
}
