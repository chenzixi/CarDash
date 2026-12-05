// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Supported smart BLE BMS protection board & metering module families (extensible read-only driver registry).
/// All protocol frame layouts reference open-source specs (`patman15/aiobmsble`,
/// `syssi/esphome-*-bms`, `maibms`) and emit strictly read-only status/info query commands.
public enum BMSKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case auto = "auto"
    case jikong = "jikong"
    case jbd = "jbd"
    case ant = "ant"
    case daly = "daly"
    case tianpower = "tianpower"
    case yanyang = "yanyang"
    case lanbao = "lanbao"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .auto: return "自动识别（推荐）"
        case .jikong: return "极空 BMS (JK)"
        case .jbd: return "嘉佰达 / 小象 (JBD)"
        case .ant: return "蚂蚁 BMS (ANT)"
        case .daly: return "达锂 / 百衡 (Daly)"
        case .tianpower: return "天邦达 (TianPower)"
        case .yanyang: return "彦阳 BMS (YYBMS)"
        case .lanbao: return "蓝宝计量板 (Lanbao)"
        }
    }

    public var shortBadge: String {
        switch self {
        case .auto: return "自动"
        case .jikong: return "极空"
        case .jbd: return "嘉佰达"
        case .ant: return "蚂蚁"
        case .daly: return "达锂"
        case .tianpower: return "天邦达"
        case .yanyang: return "彦阳"
        case .lanbao: return "蓝宝"
        }
    }

    public var subtitle: String {
        switch self {
        case .auto: return "建链后自动探测极空 / 嘉佰达 / 蚂蚁 / 达锂 / 天邦达 / 彦阳 / 蓝宝协议（改蓝牙名亦可识别）"
        case .jikong: return "支持极空 JK02 24S 与 32S 主动均衡板（自动识别固件版本偏移）"
        case .jbd: return "支持嘉佰达 / 小象 / LLT Power / Overkill 保护板（兼容 0.01A/0.1A 量纲）"
        case .ant: return "自动兼容新蚂蚁（7E A1）与老蚂蚁（AA 55 AA FF 140B）双代协议"
        case .daly: return "自动兼容达锂/百衡 Modbus（0xD2 / 0x81）与经典 0xA5 三代协议"
        case .tianpower: return "支持天邦达（TP_*）智能锂电保护板"
        case .yanyang: return "支持武汉彦阳 YYBMS / Heltec 智能保护板（BLE Modbus RTU 只读协议）"
        case .lanbao: return "支持蓝宝（BLUEBABE）FA50 双表蓝牙计量模块（兼容中继 BMS 单体/压差，支持自定义匹配码）"
        }
    }

    public static var concreteKinds: [BMSKind] {
        [.jikong, .jbd, .ant, .daly, .tianpower, .yanyang, .lanbao]
    }
}

/// Persisted user configuration for independent Bluetooth Smart BMS / metering module telemetry.
public struct BMSConfig: Codable, Sendable, Equatable {
    public var enabled: Bool
    public var kind: BMSKind
    public var deviceNameHint: String
    public var preferredDeviceID: String?
    public var pollIntervalSec: Double
    public var autoConnectOnStream: Bool
    public var usePowerFallbackWhenNoVehicleOrController: Bool
    public var invertCurrentDirection: Bool
    public var lanbaoMatchCode: String
    /// 满电续航（km）。九号车机不返回 0x25/0xAF（改装车常见）时，按 电量% × 满电续航 估算仪表续航。
    /// 0 表示关闭兜底。
    public var fullRangeKm: Double

    public static let `default` = BMSConfig()

    public init(
        enabled: Bool = false,
        kind: BMSKind = .auto,
        deviceNameHint: String = "",
        preferredDeviceID: String? = nil,
        pollIntervalSec: Double = 3.0,
        autoConnectOnStream: Bool = true,
        usePowerFallbackWhenNoVehicleOrController: Bool = true,
        invertCurrentDirection: Bool = false,
        lanbaoMatchCode: String = "",
        fullRangeKm: Double = 0.0
    ) {
        self.enabled = enabled
        self.kind = kind
        self.deviceNameHint = deviceNameHint.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedID = preferredDeviceID?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.preferredDeviceID = (cleanedID?.isEmpty == false) ? cleanedID : nil
        self.pollIntervalSec = min(max(pollIntervalSec, 1.5), 30.0)
        self.autoConnectOnStream = autoConnectOnStream
        self.usePowerFallbackWhenNoVehicleOrController = usePowerFallbackWhenNoVehicleOrController
        self.invertCurrentDirection = invertCurrentDirection
        self.lanbaoMatchCode = lanbaoMatchCode.trimmingCharacters(in: .whitespacesAndNewlines)
        self.fullRangeKm = min(max(fullRangeKm, 0.0), 600.0)
    }

    private enum CodingKeys: String, CodingKey {
        case enabled, kind, deviceNameHint, preferredDeviceID,
             pollIntervalSec, autoConnectOnStream, usePowerFallbackWhenNoVehicleOrController,
             invertCurrentDirection, lanbaoMatchCode, fullRangeKm
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            enabled: try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false,
            kind: try c.decodeIfPresent(BMSKind.self, forKey: .kind) ?? .auto,
            deviceNameHint: try c.decodeIfPresent(String.self, forKey: .deviceNameHint) ?? "",
            preferredDeviceID: try c.decodeIfPresent(String.self, forKey: .preferredDeviceID),
            pollIntervalSec: try c.decodeIfPresent(Double.self, forKey: .pollIntervalSec) ?? 3.0,
            autoConnectOnStream: try c.decodeIfPresent(Bool.self, forKey: .autoConnectOnStream) ?? true,
            usePowerFallbackWhenNoVehicleOrController: try c.decodeIfPresent(Bool.self, forKey: .usePowerFallbackWhenNoVehicleOrController) ?? true,
            invertCurrentDirection: try c.decodeIfPresent(Bool.self, forKey: .invertCurrentDirection) ?? false,
            lanbaoMatchCode: try c.decodeIfPresent(String.self, forKey: .lanbaoMatchCode) ?? "",
            fullRangeKm: try c.decodeIfPresent(Double.self, forKey: .fullRangeKm) ?? 0.0
        )
    }

    public var isDeviceConfigured: Bool {
        !deviceNameHint.isEmpty || preferredDeviceID != nil
    }

    public func normalized() -> BMSConfig {
        BMSConfig(
            enabled: enabled,
            kind: kind,
            deviceNameHint: deviceNameHint,
            preferredDeviceID: preferredDeviceID,
            pollIntervalSec: pollIntervalSec,
            autoConnectOnStream: autoConnectOnStream,
            usePowerFallbackWhenNoVehicleOrController: usePowerFallbackWhenNoVehicleOrController,
            invertCurrentDirection: invertCurrentDirection,
            lanbaoMatchCode: lanbaoMatchCode,
            fullRangeKm: fullRangeKm
        )
    }
}

/// Connection lifecycle state for an independent BLE BMS / metering module link.
public enum BMSConnectionState: Equatable, Sendable {
    case disconnected
    case scanning
    case connecting
    case connected(deviceName: String)
    case reconnecting(attempt: Int, reason: String)
    case error(message: String)

    public var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }

    public var isActive: Bool {
        switch self {
        case .scanning, .connecting, .connected, .reconnecting:
            return true
        case .disconnected, .error:
            return false
        }
    }

    public var statusText: String {
        switch self {
        case .disconnected: return "未连接"
        case .scanning: return "正在搜索附近 BMS / 计量模块…"
        case .connecting: return "正在连接 BMS / 计量模块…"
        case .connected(let name): return name.isEmpty ? "已连接" : "已连接（\(name)）"
        case .reconnecting(let attempt, let reason): return "重连中（第 \(attempt) 次：\(reason)）"
        case .error(let message): return message
        }
    }
}

/// Normalized live battery telemetry emitted by any smart BMS driver.
/// Electrical sign convention:
/// - `currentAmps`: positive = charging / regen, negative = discharging
/// - `dischargePowerWatts`: positive = motor drive draw, negative = regen / charging
public struct BMSTelemetry: Sendable, Equatable {
    public var socPercent: Int?
    public var packVoltageVolts: Double?
    public var currentAmps: Double?
    public var dischargePowerWatts: Double?
    public var peakPowerWatts: Double = 0.0
    public var peakRegenWatts: Double = 0.0
    public var remainingCapacityAh: Double?
    public var designCapacityAh: Double?
    public var cycleCount: Int?

    public var cellCount: Int?
    public var cellVoltagesVolts: [Double] = []
    public var minCellVolts: Double?
    public var maxCellVolts: Double?
    public var deltaCellMillivolts: Int?

    public var temperaturesC: [Double] = []
    public var mosfetTempC: Double?

    public var chargeMosfetOn: Bool?
    public var dischargeMosfetOn: Bool?
    public var balancingActive: Bool?
    public var faultCode: UInt64 = 0
    public var faultSummary: String?

    public var detectedKind: BMSKind?
    public var detectedProtocolLabel: String?
    public var deviceModel: String?
    public var firmwareVersion: String?

    public var lastUpdatedAt: Date?
    public var lastUpdatedUptime: TimeInterval?

    public init() {}

    public var hasValidBatteryData: Bool {
        socPercent != nil || (packVoltageVolts.map { $0 >= 10.0 && $0 <= 130.0 } ?? false)
    }

    /// Recomputes `dischargePowerWatts`, `minCellVolts`, `maxCellVolts`, and `deltaCellMillivolts`
    /// from raw fields whenever updated.
    public mutating func refreshDerivedMetrics() {
        if let v = packVoltageVolts, let i = currentAmps {
            let p = -(v * i)
            dischargePowerWatts = abs(p) < 0.05 ? 0.0 : p
        }
        if !cellVoltagesVolts.isEmpty {
            let valid = cellVoltagesVolts.filter { $0 > 0.5 && $0 < 5.5 }
            if let lo = valid.min(), let hi = valid.max() {
                minCellVolts = lo
                maxCellVolts = hi
                if deltaCellMillivolts == nil || deltaCellMillivolts == 0 {
                    deltaCellMillivolts = max(0, Int(((hi - lo) * 1000.0).rounded()))
                }
            }
        }
    }

    /// Returns a copy with `currentAmps` and `dischargePowerWatts` flipped when `invert == true`,
    /// without mutating raw driver telemetry (prevents double-inversion across multi-frame protocols).
    public func applyingCurrentPolarity(invert: Bool) -> BMSTelemetry {
        guard invert, let cur = currentAmps else { return self }
        var copy = self
        copy.currentAmps = (cur == 0.0) ? 0.0 : -cur
        copy.refreshDerivedMetrics()
        return copy
    }

    public mutating func clearLiveReadings() {
        socPercent = nil
        packVoltageVolts = nil
        currentAmps = nil
        dischargePowerWatts = nil
        peakPowerWatts = 0.0
        peakRegenWatts = 0.0
        remainingCapacityAh = nil
        designCapacityAh = nil
        cycleCount = nil
        cellCount = nil
        cellVoltagesVolts.removeAll()
        minCellVolts = nil
        maxCellVolts = nil
        deltaCellMillivolts = nil
        temperaturesC.removeAll()
        mosfetTempC = nil
        chargeMosfetOn = nil
        dischargeMosfetOn = nil
        balancingActive = nil
        faultCode = 0
        faultSummary = nil
        lastUpdatedAt = nil
        lastUpdatedUptime = nil
    }
}

/// Declarative GATT profile used to discover and bind a BMS BLE peripheral.
public struct BMSBLEProfile: Sendable, Equatable {
    public let preferredServiceUUIDs: [String]
    public let fallbackServiceUUIDs: [String]
    public let preferredNotifyUUIDs: [String]
    public let preferredWriteUUIDs: [String]
    public let nameHintPrefixes: [String]
    public let manufacturerIDs: [UInt16]
    public let skipMtuRequest: Bool
    public let allowAnyNotifyCharacteristicFallback: Bool

    public init(
        preferredServiceUUIDs: [String],
        fallbackServiceUUIDs: [String] = [],
        preferredNotifyUUIDs: [String],
        preferredWriteUUIDs: [String],
        nameHintPrefixes: [String] = [],
        manufacturerIDs: [UInt16] = [],
        skipMtuRequest: Bool = true,
        allowAnyNotifyCharacteristicFallback: Bool = true
    ) {
        self.preferredServiceUUIDs = preferredServiceUUIDs
        self.fallbackServiceUUIDs = fallbackServiceUUIDs
        self.preferredNotifyUUIDs = preferredNotifyUUIDs
        self.preferredWriteUUIDs = preferredWriteUUIDs
        self.nameHintPrefixes = nameHintPrefixes
        self.manufacturerIDs = manufacturerIDs
        self.skipMtuRequest = skipMtuRequest
        self.allowAnyNotifyCharacteristicFallback = allowAnyNotifyCharacteristicFallback
    }

    public var allCandidateServiceUUIDs: [String] {
        preferredServiceUUIDs + fallbackServiceUUIDs
    }
}

/// Independent BLE transport channel dedicated to the smart BMS slot so it stays online
/// simultaneously alongside Ninebot vehicle NUS BLE and external motor controller BLE.
public protocol BMSBLETransport: AnyObject {
    var adapterState: BLEAdapterState { get }
    var onDiscoveredDevice: ((BLEDiscoveredDevice) -> Void)? { get set }
    /// Invoked once notify/write GATT characteristics are ready.
    /// Parameters: `(deviceName, deviceID, activeServiceUUID)`
    var onConnected: ((String, String, String?) -> Void)? { get set }
    var onDisconnected: ((String?) -> Void)? { get set }
    var onNotification: ((Data) -> Void)? { get set }
    var onLog: ((String) -> Void)? { get set }

    func startScan()
    func stopScan()
    func connect(deviceID: String?, nameHint: String, profile: BMSBLEProfile)
    func disconnect()
    func write(_ data: Data, preferWithResponse: Bool)
}

/// Deterministic offline mock transport for BMS driver/client unit testing and read-only auditing.
public final class MockBMSBLETransport: BMSBLETransport {
    public var adapterState: BLEAdapterState = .poweredOn
    public var onDiscoveredDevice: ((BLEDiscoveredDevice) -> Void)?
    public var onConnected: ((String, String, String?) -> Void)?
    public var onDisconnected: ((String?) -> Void)?
    public var onNotification: ((Data) -> Void)?
    public var onLog: ((String) -> Void)?

    private let lock = NSLock()
    public private(set) var writtenFrames: [Data] = []
    public private(set) var writtenModes: [Bool] = [] // preferWithResponse flags
    public private(set) var connectCount: Int = 0
    public private(set) var disconnectCount: Int = 0
    public private(set) var isConnected: Bool = false
    public private(set) var lastConnectedProfile: BMSBLEProfile?
    public var simulatedDeviceName: String = "JK-BMS-72V"
    public var simulatedDeviceID: String = "MOCK-BMS-01"
    public var simulatedServiceUUID: String? = "FFE0"
    public var onWriteHook: ((Data, Bool) -> Void)?

    public init() {}

    public func startScan() {}
    public func stopScan() {}

    public func connect(deviceID: String?, nameHint: String, profile: BMSBLEProfile) {
        let (devName, devID, svcUUID): (String, String, String?) = lock.withLock {
            connectCount += 1
            isConnected = true
            lastConnectedProfile = profile
            return (
                nameHint.isEmpty ? simulatedDeviceName : nameHint,
                deviceID ?? simulatedDeviceID,
                simulatedServiceUUID
            )
        }
        onConnected?(devName, devID, svcUUID)
    }

    public func disconnect() {
        let wasConnected: Bool = lock.withLock {
            let prev = isConnected
            isConnected = false
            disconnectCount += 1
            return prev
        }
        if wasConnected {
            onDisconnected?("主动断开")
        }
    }

    public func write(_ data: Data, preferWithResponse: Bool) {
        lock.withLock {
            writtenFrames.append(data)
            writtenModes.append(preferWithResponse)
        }
        onWriteHook?(data, preferWithResponse)
    }

    public func simulateNotification(_ chunk: Data) {
        onNotification?(chunk)
    }

    public func simulateUnexpectedDisconnect(reason: String = "模拟 BMS 断链") {
        lock.withLock { isConnected = false }
        onDisconnected?(reason)
    }

    public func clearRecordedWrites() {
        lock.withLock {
            writtenFrames.removeAll()
            writtenModes.removeAll()
        }
    }
}

/// Shared pure-Swift checksum & binary helpers for all BMS protocols.
public enum BMSChecksum {
    /// Reflected LSB-first CRC-16 with configurable polynomial (init `0xFFFF`).
    /// Standard Modbus uses `0xA001`; Lanbao FA50 metering protocol uses `0xC328`.
    public static func crc16Reflected(_ bytes: ArraySlice<UInt8>, polynomial: UInt16) -> UInt16 {
        var crc: UInt16 = 0xFFFF
        for b in bytes {
            crc ^= UInt16(b)
            for _ in 0..<8 {
                if (crc & 0x0001) != 0 {
                    crc = (crc >> 1) ^ polynomial
                } else {
                    crc >>= 1
                }
            }
        }
        return crc
    }

    /// CRC-16/MODBUS (poly 0xA001, init 0xFFFF).
    public static func crc16Modbus(_ bytes: ArraySlice<UInt8>) -> UInt16 {
        crc16Reflected(bytes, polynomial: 0xA001)
    }

    public static func crc16Modbus(_ data: Data) -> UInt16 {
        let arr = [UInt8](data)
        return crc16Modbus(arr[...])
    }

    /// Low 8-bit sum of bytes (`sum & 0xFF`).
    public static func sum8(_ bytes: ArraySlice<UInt8>) -> UInt8 {
        var acc: UInt32 = 0
        for b in bytes { acc &+= UInt32(b) }
        return UInt8(acc & 0xFF)
    }

    /// Low 16-bit sum of bytes (`sum & 0xFFFF`).
    public static func sum16(_ bytes: ArraySlice<UInt8>) -> UInt16 {
        var acc: UInt32 = 0
        for b in bytes { acc &+= UInt32(b) }
        return UInt16(acc & 0xFFFF)
    }

    /// JBD 16-bit two's complement checksum (`(0x10000 - sum) & 0xFFFF`).
    public static func jbdChecksum(_ bytes: ArraySlice<UInt8>) -> UInt16 {
        var acc: UInt32 = 0
        for b in bytes { acc &+= UInt32(b) }
        return UInt16((0x10000 &- (acc & 0xFFFF)) & 0xFFFF)
    }

    public static func readUInt16BE(_ b: [UInt8], at i: Int) -> UInt16 {
        (UInt16(b[i]) << 8) | UInt16(b[i + 1])
    }

    public static func readInt16BE(_ b: [UInt8], at i: Int) -> Int16 {
        Int16(bitPattern: readUInt16BE(b, at: i))
    }

    public static func readUInt32BE(_ b: [UInt8], at i: Int) -> UInt32 {
        (UInt32(b[i]) << 24) | (UInt32(b[i + 1]) << 16) | (UInt32(b[i + 2]) << 8) | UInt32(b[i + 3])
    }

    public static func readInt32BE(_ b: [UInt8], at i: Int) -> Int32 {
        Int32(bitPattern: readUInt32BE(b, at: i))
    }

    public static func readUInt16LE(_ b: [UInt8], at i: Int) -> UInt16 {
        UInt16(b[i]) | (UInt16(b[i + 1]) << 8)
    }

    public static func readInt16LE(_ b: [UInt8], at i: Int) -> Int16 {
        Int16(bitPattern: readUInt16LE(b, at: i))
    }

    public static func readUInt32LE(_ b: [UInt8], at i: Int) -> UInt32 {
        UInt32(b[i]) | (UInt32(b[i + 1]) << 8) | (UInt32(b[i + 2]) << 16) | (UInt32(b[i + 3]) << 24)
    }

    public static func readInt32LE(_ b: [UInt8], at i: Int) -> Int32 {
        Int32(bitPattern: readUInt32LE(b, at: i))
    }

    public static func asciiPrintable(_ b: [UInt8], range: Range<Int>) -> String {
        guard range.lowerBound >= 0, range.upperBound <= b.count else { return "" }
        var chars: [Character] = []
        for idx in range {
            let v = b[idx]
            if v < 0x20 || v > 0x7E { break }
            chars.append(Character(UnicodeScalar(v)))
        }
        return String(chars).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func uuidMatches(_ actual: String, expected: String) -> Bool {
        let a = normalizeUUID(actual)
        let e = normalizeUUID(expected)
        return !a.isEmpty && a == e
    }

    public static func normalizeUUID(_ raw: String) -> String {
        let u = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if u.count == 4 { return "0000\(u)-0000-1000-8000-00805F9B34FB" }
        if u.count == 8 { return "\(u)-0000-1000-8000-00805F9B34FB" }
        return u
    }
}
