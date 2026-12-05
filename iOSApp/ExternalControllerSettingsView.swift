// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

#if os(iOS)
import SwiftUI

#if canImport(NinebotDashCore)
import NinebotDashCore
#endif

/// Dedicated settings sheet for external motor controllers (FarDriver, and future Votol/VESC/Lingbo...).
/// Independent from Ninebot vehicle BLE so both connections stay online simultaneously.
struct ExternalControllerSettingsView: View {
    @ObservedObject var controller: DashboardController
    @Environment(\.dismiss) private var dismiss

    @State private var deviceNameDraft: String = ""
    @State private var wheelCircText: String = "1.42"
    @State private var tireSizeSelection: String = ""
    @State private var polePairsText: String = "20"
    @State private var gearRatioText: String = "1.0"
    @State private var calibrationPercent: Double = 100.0
    @State private var feedbackText: String?
    @State private var feedbackIsError: Bool = false
    @State private var showScannerSheet = false
    @State private var showSpeedCalibration = false
    @State private var showGuide = false

    private var cfg: ExternalControllerConfig {
        controller.externalControllerConfig
    }

    var body: some View {
        NavigationStack {
            Form {
                enableAndKindSection
                if cfg.enabled {
                    connectionSection
                    deviceSelectionSection
                    if cfg.kind != .aptLegacy {
                        speedCalibrationSection
                    }
                    guideSection
                }
            }
            .navigationTitle("外接控制器")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .onAppear { syncDraftsFromConfig() }
            .onChange(of: controller.externalControllerConfig) { _ in
                syncDraftsFromConfig()
            }
            .sheet(isPresented: $showScannerSheet) {
                ExternalControllerScannerSheet(controller: controller) { device in
                    controller.selectExternalControllerDevice(device)
                    deviceNameDraft = device.name
                    feedbackText = "已选择控制器：\(device.name)"
                    feedbackIsError = false
                    showScannerSheet = false
                }
            }
        }
    }

    private var enableAndKindSection: some View {
        Section {
            Toggle(isOn: Binding(
                get: { cfg.enabled },
                set: { enabled in
                    var next = cfg
                    next.enabled = enabled
                    controller.updateExternalControllerConfig(next)
                }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("启用外接控制器连接")
                    Text("与九号车辆蓝牙完全独立，可同时连接互不冲突")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            if cfg.enabled {
                Picker("控制器品牌", selection: Binding(
                    get: { cfg.kind },
                    set: { kind in
                        var next = cfg
                        next.kind = kind
                        controller.updateExternalControllerConfig(next)
                    }
                )) {
                    ForEach(ExternalControllerKind.allCases) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                Text(cfg.kind.subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("基础开关")
        } footer: {
            if !cfg.enabled {
                Text("适用于加装或改装第三方控制器（如远驱等）的车辆；关闭后不会扫描或占用蓝牙资源。")
            }
        }
    }

    private var connectionSection: some View {
        Section {
            HStack {
                Circle()
                    .fill(statusColor)
                    .frame(width: 10, height: 10)
                Text(controller.controllerState.statusText)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button(controller.isControllerActive ? "断开" : "连接控制器") {
                    controller.toggleExternalControllerConnection()
                }
                .buttonStyle(.borderedProminent)
                .tint(controller.isControllerActive ? DS.red : DS.accent)
                .foregroundStyle(DS.onAccent)
                .disabled(!cfg.isDeviceConfigured && !controller.isControllerActive)
            }

            if controller.controllerState.isConnected {
                let t = controller.controllerTelemetry
                let spd = t.speedKmh.map { String(format: "%.1f km/h", $0) } ?? "--"
                let pwr = TelemetrySnapshot.formatPower(t.powerWatts)
                let volt = t.packVoltageVolts.map { String(format: "%.1fV", $0) } ?? "--"
                Text("实时车速 \(spd) | 功率 \(pwr) | 电压 \(volt)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(DS.accentText)
            }

            if cfg.kind == .aptLegacy {
                Text("APT 旧版协议目前只解析电压、母线电流、实时功率、控制器/电机温度与档位；车速仍由九号蓝牙或手机测速提供，不接管车速显示。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if cfg.kind == .aptA8 {
                Text("APT NeoPolo（新版）解析电压、母线电流、实时功率、控制器/电机温度、转速与档位；车速按控制器转速结合轮周长/极对数/传动比换算，可在下方开关中选择是否接管车速显示。极对数默认 4（小于 16 时直接按控制器转速换算），无需照抄控制器 App 里显示的数值。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if cfg.kind != .aptLegacy {
                Toggle(isOn: Binding(
                    get: { cfg.useControllerSpeed },
                    set: { v in
                        var next = cfg
                        next.useControllerSpeed = v
                        controller.updateExternalControllerConfig(next)
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("使用控制器实时车速")
                        Text("关闭后车速改用九号蓝牙或手机测速，仍保留实时功率与电压")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                if cfg.useControllerSpeed {
                    Toggle(isOn: Binding(
                        get: { cfg.imuLeadCompensationEnabled },
                        set: { v in
                            var next = cfg
                            next.imuLeadCompensationEnabled = v
                            controller.updateExternalControllerConfig(next)
                        }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("加速防延迟补偿")
                            Text("默认关闭。仅在感觉起步或刹车明显滞后时开启，正常情况下开启可能导致急加速表显偏高")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Toggle("开始投屏时自动连接控制器", isOn: Binding(
                get: { cfg.autoConnectOnStream },
                set: { v in
                    var next = cfg
                    next.autoConnectOnStream = v
                    controller.updateExternalControllerConfig(next)
                }
            ))
        } header: {
            Text("连接状态（仅读取数据，绝不改参数）")
        }
    }

    private var deviceSelectionSection: some View {
        Section {
            HStack {
                Text("控制器名称")
                Spacer()
                TextField("扫描自动填入或输入名称", text: $deviceNameDraft)
                    .multilineTextAlignment(.trailing)
                    .autocorrectionDisabled()
                    .font(.body.monospaced())
            }

            Button {
                showScannerSheet = true
            } label: {
                Label("扫描附近控制器并选择", systemImage: "dot.radiowaves.left.and.right")
            }

            HStack {
                Button("保存设备名") {
                    let trimmed = deviceNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else {
                        feedbackText = "请输入控制器蓝牙名称，或点击上方扫描选择"
                        feedbackIsError = true
                        return
                    }
                    var next = cfg
                    if next.deviceNameHint.caseInsensitiveCompare(trimmed) != .orderedSame {
                        next.preferredDeviceID = nil
                        next.lastAutoSyncedSummary = nil
                    }
                    next.deviceNameHint = trimmed
                    controller.updateExternalControllerConfig(next)
                    feedbackText = "已保存控制器名称：\(trimmed)"
                    feedbackIsError = false
                }
                .buttonStyle(.borderedProminent)
                .tint(DS.accent)
                .foregroundStyle(DS.onAccent)

                Spacer()

                if cfg.isDeviceConfigured {
                    Button("清除设备", role: .destructive) {
                        controller.disconnectExternalController()
                        var next = cfg
                        next.deviceNameHint = ""
                        next.preferredDeviceID = nil
                        next.lastAutoSyncedSummary = nil
                        controller.updateExternalControllerConfig(next)
                        deviceNameDraft = ""
                        feedbackText = "已清除已保存的控制器设备"
                        feedbackIsError = false
                    }
                }
            }
        } header: {
            Text("目标控制器设备")
        } footer: {
            Text("部分控制器每次重新通电都会更换地址，按名称保存即可在通电后自动识别重连。")
        }
    }

    private var speedCalibrationSection: some View {
        Section {
            if cfg.kind.supportsAutoReadParams {
                Toggle(isOn: Binding(
                    get: { cfg.autoSyncParamsOnConnect },
                    set: { v in
                        var next = cfg
                        next.autoSyncParamsOnConnect = v
                        controller.updateExternalControllerConfig(next)
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("连上后自动读取并写入参数")
                        Text("自动从控制器读取电机极对数与轮胎规格并保存，手动微调后不会被覆盖")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                if let summary = cfg.lastAutoSyncedSummary, !summary.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(DS.green)
                        Text("已自动读取：\(summary)")
                            .font(.caption)
                            .foregroundStyle(DS.green)
                    }
                }

                if controller.controllerState.isConnected {
                    Button {
                        controller.requestReSyncControllerParams()
                        feedbackText = "已重新从控制器读取并写入最新参数"
                        feedbackIsError = false
                    } label: {
                        Label("重新读取控制器参数并覆盖", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("常用轮径快捷选择")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    ForEach(ExternalControllerWheelPreset.allCases) { preset in
                        let selected = ExternalControllerWheelPreset.matching(circumferenceMeters: cfg.wheelCircumferenceMeters) == preset
                        Button(preset.displayName) {
                            var next = cfg
                            next.wheelCircumferenceMeters = preset.circumferenceMeters
                            next.manualOverrideWheelCircumference = true
                            next.tireSizeLabel = nil
                            controller.updateExternalControllerConfig(next)
                            wheelCircText = String(format: "%.2f", preset.circumferenceMeters)
                            tireSizeSelection = ""
                            feedbackText = "已设为 \(preset.displayName)（周长 \(String(format: "%.2f", preset.circumferenceMeters)) 米）"
                            feedbackIsError = false
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.bordered)
                        .tint(selected ? DS.accentText : .secondary)
                    }
                }
            }

            Picker(selection: $tireSizeSelection) {
                Text("自定义（下方手填周长）").tag("")
                ForEach(TireSizeCalculator.presetSizes, id: \.self) { size in
                    Text(tireSizeOptionTitle(size)).tag(size)
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("轮胎规格")
                    Text("选好规格后自动换算周长")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .onChange(of: tireSizeSelection) { value in
                applyTireSize(value)
            }

            HStack {
                Text("轮胎周长（米）")
                Spacer()
                TextField("1.42", text: $wheelCircText)
                    .multilineTextAlignment(.trailing)
                    .keyboardType(.decimalPad)
                    .frame(width: 80)
                    .font(.body.monospacedDigit())
            }

            HStack {
                Text("电机极对数")
                Spacer()
                TextField("\(cfg.kind.defaultMotorPolePairs)", text: $polePairsText)
                    .multilineTextAlignment(.trailing)
                    .keyboardType(.numberPad)
                    .frame(width: 80)
                    .font(.body.monospacedDigit())
            }

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("传动比")
                    Text("直驱轮毂电机保持 1.0，中置电机按实际减速比填写")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                TextField("1.0", text: $gearRatioText)
                    .multilineTextAlignment(.trailing)
                    .keyboardType(.decimalPad)
                    .frame(width: 72)
                    .font(.body.monospacedDigit())
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("车速微调比例")
                    Spacer()
                    Text("\(Int(calibrationPercent.rounded()))%")
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                        .foregroundStyle(DS.accentText)
                }
                Slider(value: $calibrationPercent, in: 70...130, step: 1) { editing in
                    if !editing {
                        var next = cfg
                        next.speedCalibrationFactor = calibrationPercent / 100.0
                        controller.updateExternalControllerConfig(next)
                    }
                }
            }

            Button {
                showSpeedCalibration = true
            } label: {
                HStack {
                    Label("GPS 精准校准（推荐）", systemImage: "location.viewfinder")
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .sheet(isPresented: $showSpeedCalibration) {
                SpeedCalibrationView(controller: controller)
            }

            if let fb = feedbackText {
                Text(fb)
                    .font(.caption)
                    .foregroundStyle(feedbackIsError ? DS.red : DS.green)
            }

            Button("保存车速换算参数") {
                applyManualSpeedParams()
            }
            .buttonStyle(.borderedProminent)
            .tint(DS.accent)
            .foregroundStyle(DS.onAccent)
        } header: {
            Text("参数自动同步与车速校准")
        } footer: {
            Text("首次骑行若车速与手机测速有偏差，可按比例微调一次即可精准对齐。")
        }
    }

    private var guideSection: some View {
        Section {
            DisclosureGroup("外接控制器使用说明与安全提示", isExpanded: $showGuide) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("1. 支持与九号蓝牙同时在线：九号蓝牙负责仪表自动开屏与车辆状态，外接控制器负责同步实时车速、实时功率与电池电压。")
                        .font(.caption)
                    Text("2. 严格只读安全保障：本应用仅读取控制器发出的实时运行数据与基础规格，绝不修改任何限流、弱磁或保护参数。")
                        .font(.caption)
                    Text("3. 防抢连提醒：多数控制器同一时间仅允许一台手机连接，骑行使用前请彻底关闭官方控制器 App 后台。")
                        .font(.caption)
                    Text("4. 电量显示说明：若控制器未接电池电量信息，会自动联动「电量与电压」里的实时电压模拟或小哈锂电显示电量。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }
        } header: {
            Text("帮助与安全提示")
        }
    }

    private var statusColor: Color {
        switch controller.controllerState {
        case .connected: return DS.green
        case .scanning, .connecting, .reconnecting: return DS.amber
        case .error: return DS.red
        case .disconnected: return .gray
        }
    }

    private func syncDraftsFromConfig() {
        deviceNameDraft = cfg.deviceNameHint
        wheelCircText = String(format: "%.2f", cfg.wheelCircumferenceMeters)
        tireSizeSelection = cfg.tireSizeLabel ?? ""
        polePairsText = "\(cfg.motorPolePairs)"
        gearRatioText = String(format: "%.2f", cfg.gearRatio)
        calibrationPercent = (cfg.speedCalibrationFactor * 100.0).rounded()
    }

    /// 下拉项标题：`90/90-12 · 1.47 m`。
    private func tireSizeOptionTitle(_ size: String) -> String {
        guard let circumference = TireSizeCalculator.circumferenceMeters(from: size) else { return size }
        return String(format: "%@ · %.2f m", size, circumference)
    }

    /// 选中规格时立即换算周长并写回配置；选“自定义”只清空规格，不动周长。
    private func applyTireSize(_ raw: String) {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !cleaned.isEmpty,
              let circumference = TireSizeCalculator.circumferenceMeters(from: cleaned) else { return }
        let rounded = (circumference * 100).rounded() / 100
        guard abs(rounded - cfg.wheelCircumferenceMeters) >= 0.005 || cfg.tireSizeLabel != cleaned else { return }
        var next = cfg
        next.wheelCircumferenceMeters = rounded
        next.tireSizeLabel = cleaned
        next.manualOverrideWheelCircumference = true
        controller.updateExternalControllerConfig(next)
        wheelCircText = String(format: "%.2f", rounded)
        feedbackText = String(format: "已按 %@ 计算周长 %.2f 米", cleaned, rounded)
        feedbackIsError = false
    }

    private func applyManualSpeedParams() {
        guard let circ = Double(wheelCircText.trimmingCharacters(in: .whitespaces)),
              circ >= 0.50 && circ <= 3.00 else {
            feedbackText = "请输入 0.50 ~ 3.00 米之间的有效轮胎周长"
            feedbackIsError = true
            return
        }
        guard let poles = Int(polePairsText.trimmingCharacters(in: .whitespaces)),
              poles >= 1 && poles <= 64 else {
            feedbackText = "请输入 1 ~ 64 之间的有效电机极对数"
            feedbackIsError = true
            return
        }
        guard let ratio = Double(gearRatioText.trimmingCharacters(in: .whitespaces)),
              ratio >= 0.2 && ratio <= 20.0 else {
            feedbackText = "请输入 0.2 ~ 20.0 之间的有效传动比"
            feedbackIsError = true
            return
        }
        var next = cfg
        if abs(next.wheelCircumferenceMeters - circ) >= 0.005 {
            next.manualOverrideWheelCircumference = true
        }
        if next.motorPolePairs != poles {
            next.manualOverridePolePairs = true
        }
        if abs(next.gearRatio - ratio) >= 0.01 {
            next.manualOverrideGearRatio = true
        }
        next.wheelCircumferenceMeters = circ
        next.motorPolePairs = poles
        next.gearRatio = ratio
        next.speedCalibrationFactor = calibrationPercent / 100.0
        controller.updateExternalControllerConfig(next)
        feedbackText = "车速换算参数已保存并生效"
        feedbackIsError = false
    }
}

private struct ExternalControllerScannerSheet: View {
    @ObservedObject var controller: DashboardController
    let onSelect: (BLEDiscoveredDevice) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if controller.discoveredControllerDevices.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在扫描附近控制器…（请确保车辆已通电，并关闭官方控制器 App）")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 12)
                } else {
                    ForEach(controller.discoveredControllerDevices) { device in
                        let matched = ExternalControllerRegistry.matchedKind(for: device)
                        Button {
                            onSelect(device)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(device.name)
                                            .font(.subheadline.weight(.bold).monospaced())
                                            .foregroundStyle(.primary)
                                        if let kind = matched {
                                            Text(kind.displayName)
                                                .font(.caption2.weight(.bold))
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(DS.accent.opacity(0.12))
                                                .foregroundStyle(DS.accentText)
                                                .clipShape(Capsule())
                                        }
                                    }
                                }
                                Spacer()
                                if device.rssi == 0 {
                                    Text("系统已连")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(DS.accentText)
                                } else {
                                    Text(device.rssi >= -65 ? "信号强" : (device.rssi >= -80 ? "信号中" : "信号弱"))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("扫描附近控制器")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
            .onAppear { controller.startExternalControllerScan() }
            .onDisappear { controller.stopExternalControllerScan() }
        }
    }
}
#endif
