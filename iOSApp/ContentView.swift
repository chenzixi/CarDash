// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

#if os(iOS)
import SwiftUI
import UIKit

#if canImport(NinebotDashCore)
import NinebotDashCore
#endif

// MARK: - Phone panel design tokens

enum DS {
    static let bg = Color(light: 0xF3F5FA, dark: 0x0B0E14)
    static let surface = Color(light: 0xFFFFFF, dark: 0x151A23)
    static let surfaceHigh = Color(light: 0xE9EDF7, dark: 0x1D2330)
    static let border = Color(light: 0xD3DAE7, dark: 0x292E37)
    static let separator = Color(light: 0xE0E5EF, dark: 0x252A32)

    private static let nightAccent: UInt32 = 0x22D3EE
    static let accent = Color(light: 0x874EFE, dark: nightAccent)
    static let accentText = Color(light: 0x713BD8, dark: nightAccent)
    static let blue = Color(light: 0x195BA3, dark: 0x60A5FA)
    static let green = Color(light: 0x116342, dark: 0x34D399)
    static let amber = Color(light: 0x814A09, dark: 0xFBBF24)
    static let red = Color(light: 0xA72E34, dark: 0xFA7777)
    static let purple = Color(light: 0x664297, dark: 0xAE98FC)

    static let textPrimary = Color(light: 0x192634, dark: 0xF1F5F9)
    static let textSecondary = Color(light: 0x435469, dark: 0xA1B0C3)
    static let textTertiary = Color(light: 0x536275, dark: 0x8B9BB0)
    static let onAccent = Color(light: 0xFFFFFF, dark: 0x04141A)

    static let cardRadius: CGFloat = 20
    static let innerRadius: CGFloat = 14
    static let smallRadius: CGFloat = 10
}

private extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((rgb >> 16) & 255) / 255,
                           green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255,
                           alpha: 1)
        })
    }
}

private enum PanelAppearance: String, CaseIterable {
    case system, light, dark

    var title: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }

    var interfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .system: return .unspecified
        case .light: return .light
        case .dark: return .dark
        }
    }
}

// Apply the override to the containing window so returning to System also clears it on iOS 18.
private struct PanelWindowAppearance: UIViewRepresentable {
    let style: UIUserInterfaceStyle

    final class AppearanceView: UIView {
        var style: UIUserInterfaceStyle = .unspecified { didSet { applyStyle() } }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            applyStyle()
        }

        private func applyStyle() {
            guard let window, window.overrideUserInterfaceStyle != style else { return }
            window.overrideUserInterfaceStyle = style
        }
    }

    func makeUIView(context: Context) -> AppearanceView { AppearanceView() }
    func updateUIView(_ view: AppearanceView, context: Context) { view.style = style }
}

// MARK: - Home

/// 底部 Tab 三个大模块：CarDash（自绘仪表）、行程（单次骑行记录）与 CarPlay（CarWithin 投屏）。
/// 各模块的设置、主题、按钮都留在自己的模块里，切换 Tab 不干预任何连接。
private enum AppTab: String, CaseIterable, Identifiable {
    case carDash
    case ride
    case carWithin

    var id: String { rawValue }

    var title: String {
        switch self {
        case .carDash: return "CarDash"
        case .ride: return "行程"
        case .carWithin: return "CarPlay"
        }
    }

    var iconName: String {
        switch self {
        case .carDash: return "speedometer"
        case .ride: return "bicycle"
        case .carWithin: return "airplayvideo"
        }
    }
}

/// CarDash 模块内部的顶栏页签（保持原样）。
private enum HomePrimaryTab: String, CaseIterable, Identifiable {
    case dashboard
    case themes

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: return "仪表"
        case .themes: return "主题"
        }
    }

    func iconName(isSelected: Bool) -> String {
        switch self {
        case .dashboard:
            return "speedometer"
        case .themes:
            return isSelected ? "paintpalette.fill" : "paintpalette"
        }
    }
}

struct ContentView: View {
    @Environment(\.openURL) private var openURL
    @StateObject private var controller = DashboardController()
    @AppStorage("nd_panel_appearance") private var panelAppearance = PanelAppearance.system
    @State private var activeTab: AppTab = .carDash
    @State private var primaryTab: HomePrimaryTab = .dashboard
    @State private var hasVisitedThemesTab = false
    @State private var hasVisitedCastTab = false
    @Namespace private var tabNamespace
    @Namespace private var primaryTabNamespace
    @State private var showSettings = false
    @State private var showBLESettings = false
    @State private var showControllerSettings = false
    @State private var showBatterySettings = false
    @State private var showNavigationSheet = false
    @State private var showLogs = false
    @State private var confirmResetTrip = false
    @State private var copiedURLHint = false
    @State private var copiedLogHint = false
    @State private var exportedShareItem: ShareableURL?
    @State private var homeViewportHeight: CGFloat = 0

    /// 切换底部大模块。只切界面，不动任何连接与投屏状态。
    private func selectTab(_ tab: AppTab) {
        guard activeTab != tab else { return }
        if tab == .carWithin {
            hasVisitedCastTab = true
        }
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
            activeTab = tab
        }
    }

    /// CarDash 模块内部顶栏页签切换（沿用原逻辑）。
    private func switchPrimaryTab(_ tab: HomePrimaryTab) {
        let changed = primaryTab != tab
        if tab == .themes {
            hasVisitedThemesTab = true
        }
        if changed {
            UISelectionFeedbackGenerator().selectionChanged()
        }
        withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
            primaryTab = tab
        }
    }

    var body: some View {
        ZStack {
            ZStack {
                // 模块一：CarDash 原样（顶栏 = 仪表 / 主题 + 设置）
                VStack(spacing: 0) {
                    topPrimaryTabBar

                    ZStack {
                        dashboardPage
                            .opacity(primaryTab == .dashboard ? 1 : 0)
                            .allowsHitTesting(primaryTab == .dashboard)
                            .accessibilityHidden(primaryTab != .dashboard)

                        if hasVisitedThemesTab || primaryTab == .themes {
                            ThemeGalleryView(
                                controller: controller,
                                isActiveTab: primaryTab == .themes
                            )
                            .opacity(primaryTab == .themes ? 1 : 0)
                            .allowsHitTesting(primaryTab == .themes)
                            .accessibilityHidden(primaryTab != .themes)
                        }
                    }
                }
                .opacity(activeTab == .carDash ? 1 : 0)
                .allowsHitTesting(activeTab == .carDash)
                .accessibilityHidden(activeTab != .carDash)

                // 模块二：行程（单次骑行记录列表 / 明细 / 轨迹复盘）
                RideHistoryView(controller: controller)
                    .opacity(activeTab == .ride ? 1 : 0)
                    .allowsHitTesting(activeTab == .ride)
                    .accessibilityHidden(activeTab != .ride)

                // 模块三：CarWithin 原样（它自己的设置也在它自己的界面里）
                if hasVisitedCastTab {
                    CarWithinModuleView(onStarted: {
                        // CarPlay 这边手动开始投屏 → 停掉 CarDash 的推流（Fail-safe：只在确实在投时停）
                        if controller.isStreamingToNinebot {
                            controller.stopNinebotStreaming()
                        }
                        // 用户要求：切到 CarPlay 投屏时，外接控制器与蓝牙 BMS 一并断开，别占着蓝牙空转。
                        controller.releaseExternalLinksForProjectionSwitch(reason: "开始 CarPlay 投屏")
                    })
                    .opacity(activeTab == .carWithin ? 1 : 0)
                    .allowsHitTesting(activeTab == .carWithin)
                    .accessibilityHidden(activeTab != .carWithin)
                }
            }
            .background(DS.bg.ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) {
                bottomTabBar
            }
            .confirmationDialog("清零本次里程？", isPresented: $confirmResetTrip, titleVisibility: .visible) {
                Button("清零", role: .destructive) { controller.resetTrip() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("将重置本次行程的里程、极速与功率峰值，此操作无法撤销。")
            }
            .sheet(isPresented: $showSettings) {
                SettingsSheet(
                    controller: controller,
                    appearance: $panelAppearance,
                    onOpenBLESettings: { presentAfterSettings { showBLESettings = true } },
                    onOpenControllerSettings: { presentAfterSettings { showControllerSettings = true } },
                    onOpenBatterySettings: { presentAfterSettings { showBatterySettings = true } },
                    onOpenNavigationSettings: { presentAfterSettings { showNavigationSheet = true } },
                    onOpenWhatsNew: { presentAfterSettings { controller.reopenWhatsNew() } },
                    onOpenWelcomeNotice: { presentAfterSettings { controller.reopenWelcomeNotice() } }
                )
            }
            .sheet(isPresented: $showBLESettings) {
                BLESettingsView(controller: controller)
            }
            .sheet(isPresented: $showControllerSettings) {
                ExternalControllerSettingsView(controller: controller)
            }
            .sheet(isPresented: $showBatterySettings) {
                BatterySettingsView(controller: controller)
            }
            .sheet(isPresented: $showNavigationSheet) {
                NavigationSheetView(controller: controller)
            }
            .sheet(item: $exportedShareItem) { item in
                ActivityShareSheet(items: [item.url]) {
                    exportedShareItem = nil
                }
                .ignoresSafeArea()
            }
            .tint(DS.accent)

            if controller.showWelcomeNotice {
                WelcomeNoticeOverlay {
                    controller.dismissWelcomeNotice()
                }
                .transition(.opacity)
                .zIndex(10)
            } else if controller.showWhatsNew {
                WhatsNewOverlayView(
                    release: WhatsNewCatalog.current,
                    selectedTheme: controller.selectedTheme,
                    onSelectTheme: { theme in
                        controller.selectedTheme = theme
                        controller.dismissWhatsNew()
                    },
                    onDismiss: {
                        controller.dismissWhatsNew()
                    }
                )
                .transition(.opacity)
                .zIndex(10)
            }
        }
        .background(PanelWindowAppearance(style: panelAppearance.interfaceStyle).frame(width: 0, height: 0))
        .animation(.easeInOut(duration: 0.2), value: controller.showWelcomeNotice)
        .animation(.easeInOut(duration: 0.2), value: controller.showWhatsNew)
        .onAppear {
            controller.onHomeAppear()
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-openThemesTab") {
                switchPrimaryTab(.themes)
            }
            if ProcessInfo.processInfo.arguments.contains("-showWhatsNew") {
                controller.reopenWhatsNew()
            }
            #endif
        }
        .onChange(of: controller.dashboardModel) { model in
            if model.brand == .zeeho {
                showBLESettings = false
            }
        }
    }

    /// CarDash 模块自己的顶栏：仪表 / 主题 + 设置（保持原样）。
    private var topPrimaryTabBar: some View {
        HStack(alignment: .center, spacing: 10) {
            HStack(spacing: 4) {
                ForEach(HomePrimaryTab.allCases) { tab in
                    let isSelected = primaryTab == tab
                    Button {
                        switchPrimaryTab(tab)
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: tab.iconName(isSelected: isSelected))
                                .font(.system(size: 15, weight: .semibold))
                            Text(tab.title)
                                .font(.system(size: 16.5, weight: isSelected ? .bold : .semibold))
                        }
                        .foregroundStyle(isSelected ? DS.accentText : DS.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 10.5, style: .continuous)
                                    .fill(DS.surface)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10.5, style: .continuous)
                                            .fill(DS.accent.opacity(0.10))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10.5, style: .continuous)
                                            .stroke(DS.accent.opacity(0.48), lineWidth: 1.2)
                                    )
                                    .shadow(color: Color.black.opacity(0.08), radius: 4, y: 1.5)
                                    .matchedGeometryEffect(id: "primaryTabPill", in: primaryTabNamespace)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(4)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(DS.surfaceHigh)
            .clipShape(RoundedRectangle(cornerRadius: DS.innerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: DS.innerRadius, style: .continuous)
                    .stroke(DS.border, lineWidth: 1)
            )

            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(DS.textPrimary)
                    .frame(width: 44, height: 44)
                    .background(DS.surfaceHigh)
                    .clipShape(RoundedRectangle(cornerRadius: DS.innerRadius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: DS.innerRadius, style: .continuous)
                            .stroke(DS.border, lineWidth: 1)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel("设置")
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 6)
        .background(DS.bg)
    }

    /// 浮动胶囊 Tab 栏：只有两个大模块，选中项展开成实心胶囊 + 文字。
    private var bottomTabBar: some View {
        HStack(spacing: 4) {
            ForEach(AppTab.allCases) { tab in
                let selected = activeTab == tab
                Button {
                    selectTab(tab)
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: tab.iconName)
                            .font(.system(size: 17, weight: .semibold))
                        if selected {
                            Text(tab.title)
                                .font(.system(size: 15, weight: .semibold))
                                .fixedSize()
                                .transition(.opacity.combined(with: .scale(scale: 0.9)))
                        }
                    }
                    .foregroundStyle(selected ? DS.onAccent : DS.textSecondary)
                    .padding(.horizontal, selected ? 16 : 10)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background {
                        if selected {
                            Capsule(style: .continuous)
                                .fill(DS.accent)
                                .matchedGeometryEffect(id: "appTabPill", in: tabNamespace)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(5)
        .background {
            Capsule(style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(Capsule(style: .continuous).fill(DS.surface.opacity(0.55)))
        }
        .overlay(Capsule(style: .continuous).stroke(DS.border.opacity(0.9), lineWidth: 0.8))
        .shadow(color: Color.black.opacity(0.12), radius: 16, y: 6)
        .frame(maxWidth: 340)
        .padding(.horizontal, 24)
        .padding(.top, 4)
        .padding(.bottom, 6)
        .animation(.spring(response: 0.26, dampingFraction: 0.86), value: activeTab)
    }

    private var dashboardPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if controller.isUpdateAvailable && !controller.updateBannerDismissed,
                   let release = controller.latestReleaseInfo {
                    updateNotificationBanner(release: release)
                }
                heroCard
                streamAlerts

                if !controller.favoriteThemes.isEmpty {
                    FavoriteThemeStrip(
                        selected: controller.selectedTheme,
                        favorites: controller.favoriteThemes,
                        onSelect: { controller.selectedTheme = $0 },
                        onOpenGallery: { switchPrimaryTab(.themes) }
                    )
                }

                liveTelemetrySection

                SectionHeader(title: "车辆与导航")
                GroupCard {
                    navigationRow
                    if controller.dashboardModel.brand != .zeeho {
                        RowDivider()
                        bleRow
                    }
                    if controller.externalControllerConfig.enabled {
                        RowDivider()
                        externalControllerRow
                    }
                    RowDivider()
                    batteryRow
                }

                SectionHeader(title: "工具")
                GroupCard {
                    SwitchRow(
                        title: "模拟骑行（驱动投屏）",
                        subtitle: controller.isDemoMode
                            ? "正在用模拟数据驱动实车投屏，上车前请关闭"
                            : "无车桌面测试投屏或网页预览时开启；挑表盘可在顶部「主题」页试看",
                        icon: "gauge.with.dots.needle.67percent",
                        tint: DS.purple,
                        accent: DS.purple,
                        isOn: $controller.isDemoMode
                    )
                    if controller.isDemoMode {
                        RowDivider()
                        SwitchRow(
                            title: "模拟胎压胎温",
                            subtitle: "预览仪表优先显示的 F / R 前后轮胎压与胎温组件",
                            icon: "tirepressure",
                            tint: DS.accent,
                            accent: DS.accent,
                            isOn: $controller.demoTirePressureEnabled
                        )
                        RowDivider()
                        SwitchRow(
                            title: "氮气加速穿梭特效",
                            subtitle: "加速波段自动演示全屏紫色流光穿梭与双侧爆闪灯带",
                            icon: "bolt.horizontal.fill",
                            tint: DS.purple,
                            accent: DS.purple,
                            isOn: $controller.nitroEnabled
                        )
                    }
                    RowDivider()
                    webPreviewRows
                    RowDivider()
                    ListRow(
                        title: "清零 App 行程统计",
                        subtitle: "重置本机行程里程、极速与功率峰值",
                        icon: "arrow.counterclockwise",
                        tint: DS.amber,
                        action: { confirmResetTrip = true }
                    )
                    RowDivider()
                    logsRows
                }

                Text("NinebotDash v\(controller.currentAppShortVersion)　开源免费，谨防倒卖")
                    .font(.caption)
                    .foregroundStyle(DS.textTertiary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
                    .padding(.bottom, 4)
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 12)
        }
        .scrollIndicators(.hidden)
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { homeViewportHeight = geo.size.height }
                    .onChange(of: geo.size.height) { homeViewportHeight = $0 }
            }
        )
        .background(DS.bg.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            streamActionBar
        }
    }

    private func presentAfterSettings(_ action: @escaping () -> Void) {
        showSettings = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: action)
    }

    // MARK: Update banner

    private func updateNotificationBanner(release: AppReleaseInfo) -> some View {
        HStack(spacing: 12) {
            IconTile(systemName: "arrow.down.circle.fill", tint: DS.accentText)
            VStack(alignment: .leading, spacing: 2) {
                Text("发现新版本 \(release.tagName)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(DS.textPrimary)
                Text("当前 v\(controller.currentAppShortVersion)")
                    .font(.caption)
                    .foregroundStyle(DS.textSecondary)
            }
            Spacer(minLength: 4)
            PillButton(title: "更新") {
                if let url = URL(string: AppUpdateChecker.sanitizedReleaseURL(release.releaseURL)) {
                    openURL(url)
                }
            }
            Button {
                controller.dismissUpdateBanner()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(DS.textTertiary)
                    .frame(width: 28, height: 28)
            }
            .accessibilityLabel("关闭更新提示")
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .padding(.vertical, 12)
        .background(DS.surface)
        .clipShape(RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous)
                .stroke(DS.accent.opacity(0.35), lineWidth: 1)
        )
    }

    // MARK: Hero

    private var streamStatusColor: Color {
        if controller.isStreamingToNinebot {
            if controller.streamStats.unsupportedDashboardDetected { return DS.red }
            if controller.streamStats.portConflictDetected { return DS.amber }
            return controller.streamStats.isConnected ? DS.green : DS.amber
        }
        return DS.textTertiary
    }

    private var streamStatusTitle: String {
        controller.isStreamingToNinebot ? controller.streamStats.statusText : "未投屏"
    }

    private var streamStatusDetail: String {
        if controller.isStreamingToNinebot {
            let liveTarget = controller.streamStats.targetIP.isEmpty ? controller.targetIP : controller.streamStats.targetIP
            return "目标仪表：\(liveTarget)"
        }
        if controller.dashboardModel.brand == .zeeho {
            return "连上极核仪表 Wi-Fi 并开启仪表投屏后，直接点击下方按钮即可（支持自动查找 IP）"
        }
        if controller.hasEverConnectedBLE, let detected = controller.detectedDashboardWiFi {
            return "已检测到仪表 Wi-Fi（\(detected.gatewayIP)）"
                + (controller.hasValidBLECredentials ? "，开始投屏时同步连接蓝牙" : "")
        }
        if controller.hasValidBLECredentials && !isBLEKeyInvalid {
            return "已配置蓝牙凭证，开始投屏时会自动连接车辆"
        }
        return "开启仪表投屏后，先上划关闭「九号出行」再点下方按钮"
    }

    private var previewAspectRatio: CGFloat {
        CGFloat(controller.dashboardModel.width) / CGFloat(max(1, controller.dashboardModel.height))
    }

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .top) {
                LiveDashboardPreviewCanvas(store: controller.previewStore, aspectRatio: previewAspectRatio)
                    .aspectRatio(previewAspectRatio, contentMode: .fit)
                HStack(spacing: 6) {
                    if controller.isStreamingToNinebot {
                        OverlayBadge(text: "投屏中", dotColor: streamStatusColor)
                    }
                    OverlayBadge(text: controller.dashboardModel.shortBadge)
                    Spacer()
                    OverlayBadge(text: sourceBadgeTitle, dotColor: sourceBadgeColor)
                }
                .padding(8)
            }
            .environment(\.colorScheme, .dark) // The preview badges sit on a dark scrim over the instrument image.
            // Cap the preview height on wide / short windows so the theme strip below stays
            // visible on the same screen (Issue #20).
            .frame(maxWidth: homeViewportHeight > 0 ? max(200, homeViewportHeight * 0.36 * previewAspectRatio) : .infinity)
            .frame(maxWidth: .infinity)

            HStack(spacing: 10) {
                StatusDot(color: streamStatusColor, size: 9)
                VStack(alignment: .leading, spacing: 2) {
                    Text(streamStatusTitle)
                        .font(.headline)
                        .foregroundStyle(DS.textPrimary)
                        .lineLimit(1)
                    Text(streamStatusDetail)
                        .font(.footnote)
                        .foregroundStyle(DS.textSecondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Button {
                    switchPrimaryTab(.themes)
                } label: {
                    HStack(spacing: 4) {
                        Text(controller.selectedTheme.displayName)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(DS.accentText)
                            .lineLimit(1)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(DS.textTertiary)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(DS.surfaceHigh)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("当前主题：\(controller.selectedTheme.displayName)，点击前往主题页")
            }
            .padding(.horizontal, 6)
            .padding(.top, 12)
            .padding(.bottom, 4)

            if controller.isStreamingToNinebot {
                streamStatsPills
                    .padding(.horizontal, 6)
                    .padding(.top, 6)
                    .padding(.bottom, 4)
            }
        }
        .padding(10)
        .background(DS.surface)
        .clipShape(RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous)
                .stroke(DS.border, lineWidth: 1)
        )
    }

    private var streamStatsPills: some View {
        let s = controller.streamStats
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                PillLabel(text: String(format: "%.1f FPS", s.currentFps), color: DS.textSecondary, monospaced: true)
                PillLabel(text: String(format: "%.0f kbps", s.currentKbps), color: DS.textSecondary, monospaced: true)
                if s.currentRttMs > 0 {
                    PillLabel(text: String(format: "延迟 %.0f ms", s.currentRttMs), color: DS.textSecondary, monospaced: true)
                }
                PillLabel(text: "已发 \(s.framesSent) 帧", color: DS.textSecondary, monospaced: true)
                if s.congestionLevel > 0 {
                    PillLabel(text: "降档排空中", color: DS.amber)
                }
                if s.socketRecoveryCount > 0 {
                    PillLabel(text: "自愈 \(s.socketRecoveryCount) 次", color: DS.amber)
                }
            }
        }
    }

    @ViewBuilder
    private var streamAlerts: some View {
        if controller.isStreamingToNinebot && controller.streamStats.unsupportedDashboardDetected {
            let suggested = controller.streamStats.suggestedDashboardModel
            AlertCard(
                icon: "xmark.octagon.fill",
                color: DS.red,
                title: "仪表尺寸不匹配",
                message: controller.streamStats.unsupportedDashboardMessage ?? "检测到仪表尺寸设置不匹配，请在设置中切换对应尺寸。",
                actionTitle: suggested.map { "切换为\($0.shortActionTitle)并重连" },
                actionIcon: "arrow.left.arrow.right",
                action: suggested.map { model in { controller.switchDashboardModel(model) } }
            )
        }
        if controller.isStreamingToNinebot && controller.streamStats.portConflictDetected {
            let isZeeho = controller.dashboardModel.brand == .zeeho
            AlertCard(
                icon: "exclamationmark.triangle.fill",
                color: DS.amber,
                title: isZeeho ? "官方极核 App 仍在占用投屏端口" : "「九号出行」仍在占用投屏通道",
                message: isZeeho
                    ? (controller.streamStats.portConflictMessage ?? "请在后台彻底划掉官方极核 App 后点击下方按钮重新连接。")
                    : "仪表可能黑屏、卡顿或断联。\n推荐：后台上划关闭「九号出行」，再点下方按钮重新接管。\n若关闭后车机会退出投屏：先停止投屏，启动本 App 占位后再开官方投屏切回，并在设置中开启「防官方投屏抢屏」。",
                actionTitle: isZeeho ? "立即重试连接" : "重新接管投屏",
                actionIcon: "arrow.triangle.2.circlepath",
                action: { controller.retryExclusivePortRebind() }
            )
        }
    }

    // MARK: Live telemetry

    @ViewBuilder
    private var liveTelemetrySection: some View {
        let bleOn = controller.bleState.isConnected
        let ctrlOn = controller.controllerState.isConnected
        if bleOn || ctrlOn {
            SectionHeader(title: "实时数据") {
                PillLabel(
                    text: bleOn ? "车辆蓝牙" : controller.externalControllerConfig.kind.shortBadge,
                    color: DS.accentText
                )
            }
            if bleOn {
                let d = controller.bleTelemetry
                let power = Self.splitPower(d.powerWatts)
                let battery = batteryMetric
                let rangeVal = d.preferredRangeKm(mode: controller.vehicleProfile.rangeMode)
                HStack(spacing: 8) {
                    MetricTile(label: "车速", value: d.speedKmh.map { String(format: "%.1f", $0) } ?? "--", unit: "km/h", accent: DS.accentText)
                    MetricTile(label: "功率", value: power.value, unit: power.unit)
                    MetricTile(label: "电量", value: battery.value, unit: battery.unit, accent: DS.green)
                    MetricTile(label: "续航", value: rangeVal.map { String(format: "%.1f", $0) } ?? "--", unit: "km")
                }
                if d.tirePressure.hasSamples || d.tripDistanceKm != nil || d.tripDurationSec != nil {
                    HStack(spacing: 8) {
                        if d.tirePressure.hasSamples {
                            let fp = d.tirePressure.frontPressureBar.map { String(format: "%.1f", $0) } ?? "--"
                            let ft = d.tirePressure.frontTemperatureC.map { String(format: " · %.0f℃", $0) } ?? ""
                            let rp = d.tirePressure.rearPressureBar.map { String(format: "%.1f", $0) } ?? "--"
                            let rt = d.tirePressure.rearTemperatureC.map { String(format: " · %.0f℃", $0) } ?? ""
                            MetricTile(label: "前轮胎压", value: fp, unit: "bar\(ft)", accent: DS.accentText)
                            MetricTile(label: "后轮胎压", value: rp, unit: "bar\(rt)", accent: DS.accentText)
                        }
                        if let gDist = d.tripDistanceKm {
                            MetricTile(label: "原车里程", value: String(format: "%.1f", gDist), unit: "km", accent: DS.green)
                        }
                        if let gDur = d.tripDurationSec {
                            let sec = max(0, Int(gDur))
                            let durStr = sec >= 3600
                                ? String(format: "%d:%02d:%02d", sec / 3600, (sec % 3600) / 60, sec % 60)
                                : String(format: "%02d:%02d", sec / 60, sec % 60)
                            MetricTile(label: "运行时长", value: durStr, unit: "")
                        }
                    }
                }
                if controller.hasEverConnectedBLE && controller.bleProjectionTriggerEnabled {
                    Text("自动开屏：\(controller.tftProjectionState.statusText)")
                        .font(.caption)
                        .foregroundStyle(controller.tftProjectionState.isActiveOrStarting ? DS.green : DS.textSecondary)
                        .padding(.leading, 4)
                }
            } else {
                let t = controller.controllerTelemetry
                let power = Self.splitPower(t.powerWatts)
                HStack(spacing: 8) {
                    MetricTile(label: "车速", value: t.speedKmh.map { String(format: "%.1f", $0) } ?? "--", unit: "km/h", accent: DS.accentText)
                    MetricTile(label: "功率", value: power.value, unit: power.unit)
                    MetricTile(label: "电压", value: t.packVoltageVolts.map { String(format: "%.1f", $0) } ?? "--", unit: "V", accent: DS.green)
                    MetricTile(
                        label: "控制器温度",
                        value: t.controllerTempC.map { "\($0)" } ?? "--",
                        unit: "℃",
                        accent: Self.temperatureAccent(t.controllerTempC, warn: 75, critical: 90)
                    )
                }
            }
        }
    }

    private var batteryMetric: (value: String, unit: String) {
        let b = controller.resolvedBattery
        if let pct = b.percent { return ("\(b.isEstimated ? "~" : "")\(pct)", "%") }
        if let v = b.voltageVolts { return (String(format: "%.1f", v), "V") }
        return ("--", "%")
    }

    private static func splitPower(_ watts: Double?) -> (value: String, unit: String) {
        guard let watts, watts.isFinite else { return ("--", "W") }
        let rounded = watts.rounded()
        if abs(rounded) >= 1000 { return (String(format: "%.1f", rounded / 1000), "kW") }
        return (String(format: "%.0f", rounded), "W")
    }

    /// 温度配色：正常保持次级文字色，偏高转琥珀，过高转红，便于扫一眼发现过热。
    private static func temperatureAccent(_ celsius: Int?, warn: Int, critical: Int) -> Color {
        guard let celsius else { return DS.textSecondary }
        if celsius >= critical { return DS.red }
        if celsius >= warn { return DS.amber }
        return DS.textSecondary
    }

    // MARK: Vehicle & navigation rows

    private var navTint: Color {
        switch controller.navHUDState.status {
        case .navigating: return DS.accentText
        case .rerouting, .planning: return DS.amber
        case .arrived: return DS.green
        case .error: return DS.red
        case .idle: return controller.amapKeyConfigured ? DS.accentText : DS.textTertiary
        }
    }

    private var navigationRow: some View {
        let active = controller.isNavigationActive
        let subtitle: String = active
            ? "前往 \(controller.navHUDState.destinationName)"
            : (controller.amapKeyConfigured ? "已就绪，搜索目的地即可开始" : "需先填写你自己的\(controller.mapProvider.shortName) Key")
        let buttonTitle = active ? "换地点" : (controller.amapKeyConfigured ? "去哪儿" : "去配置")
        return VStack(alignment: .leading, spacing: 0) {
            ListRow(
                title: "\(controller.mapProvider.shortName)骑行导航",
                subtitle: subtitle,
                subtitleColor: active ? DS.textPrimary : DS.textSecondary,
                subtitleLineLimit: 1,
                icon: "location.north.line.fill",
                tint: navTint,
                badge: controller.navTravelMode.shortLabel,
                action: { showNavigationSheet = true }
            ) {
                PillButton(title: buttonTitle, filled: !active) { showNavigationSheet = true }
            }
            if active {
                VStack(alignment: .leading, spacing: 10) {
                    Text(controller.navigationSummaryLine)
                        .font(.footnote.weight(.medium).monospacedDigit())
                        .foregroundStyle(navTint)
                    HStack(spacing: 8) {
                        if !controller.selectedTheme.capabilities.supportsNavigation {
                            SecondaryButton(title: "切到导航仪表", color: DS.accentText) {
                                controller.selectedTheme = .navHud
                            }
                        }
                        SecondaryButton(title: "结束导航", color: DS.red) {
                            controller.stopNavigation()
                        }
                    }
                }
                .padding(.leading, 64)
                .padding(.trailing, 16)
                .padding(.bottom, 14)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: active)
    }

    private var isBLEKeyInvalid: Bool {
        if case .keyInvalid = controller.bleState { return true }
        return false
    }

    private var bleTint: Color {
        switch controller.bleState {
        case .connected: return DS.green
        case .connecting, .authenticating, .reconnecting: return DS.amber
        case .keyInvalid, .error: return DS.red
        case .disconnected: return DS.blue
        }
    }

    private var bleSubtitleColor: Color {
        switch controller.bleState {
        case .keyInvalid, .error: return DS.red
        case .connected: return DS.green
        default: return DS.textSecondary
        }
    }

    private var bleRow: some View {
        let needsSetup = !controller.hasValidBLECredentials && !controller.isBLEActive
        return ListRow(
            title: "九号车辆蓝牙",
            subtitle: needsSetup ? "未导入凭证，不影响手机测速" : controller.bleState.statusText,
            subtitleColor: bleSubtitleColor,
            icon: "antenna.radiowaves.left.and.right",
            tint: bleTint,
            action: { showBLESettings = true }
        ) {
            if needsSetup {
                PillButton(title: "配置", filled: false) { showBLESettings = true }
            } else if controller.isBLEActive {
                PillButton(title: "断开", color: DS.red, filled: false) { controller.toggleBLEConnection() }
            } else {
                PillButton(title: "连接") { controller.toggleBLEConnection() }
            }
        }
    }

    private var externalControllerRow: some View {
        let cfg = controller.externalControllerConfig
        let tint: Color = {
            switch controller.controllerState {
            case .connected: return DS.green
            case .scanning, .connecting, .reconnecting: return DS.amber
            case .error: return DS.red
            case .disconnected: return DS.purple
            }
        }()
        let subtitleColor: Color = {
            switch controller.controllerState {
            case .connected: return DS.green
            case .error: return DS.red
            default: return DS.textSecondary
            }
        }()
        let subtitle: String = {
            if controller.controllerState.isConnected {
                let t = controller.controllerTelemetry
                if let watts = t.powerWatts {
                    return "\(controller.controllerState.statusText) · 功率 \(TelemetrySnapshot.formatPower(watts))"
                }
                return controller.controllerState.statusText
            }
            if !cfg.isDeviceConfigured { return "尚未选择控制器，点此扫描" }
            if let summary = cfg.lastAutoSyncedSummary, !summary.isEmpty { return "已同步：\(summary)" }
            return controller.controllerState.statusText
        }()
        return ListRow(
            title: "外接控制器",
            subtitle: subtitle,
            subtitleColor: subtitleColor,
            icon: "cpu",
            tint: tint,
            badge: cfg.kind.displayName,
            badgeColor: DS.purple,
            action: { showControllerSettings = true }
        ) {
            if !cfg.isDeviceConfigured && !controller.isControllerActive {
                PillButton(title: "配置", filled: false) { showControllerSettings = true }
            } else if controller.isControllerActive {
                PillButton(title: "断开", color: DS.red, filled: false) { controller.toggleExternalControllerConnection() }
            } else {
                PillButton(title: "连接") { controller.toggleExternalControllerConnection() }
            }
        }
    }

    private var batteryRow: some View {
        let b = controller.resolvedBattery
        let info: (String, Color) = {
            if controller.bmsConfig.enabled {
                if b.sourceKind == .smartBMS { return ("蓝牙 BMS/计量：\(b.summaryText)", DS.green) }
                return ("蓝牙 BMS/计量：\(controller.bmsState.statusText)", controller.bmsState.isConnected ? DS.green : DS.amber)
            }
            if controller.batterySettings.xiaohaEnabled {
                if b.sourceKind == .xiaohaBLE { return ("小哈锂电：\(b.summaryText)", DS.green) }
                return ("小哈锂电：等待电量广播…", DS.amber)
            }
            if controller.bleState.isConnected { return (b.summaryText, DS.green) }
            if b.sourceKind == .none {
                let emptyHint = controller.dashboardModel.brand == .zeeho
                    ? "未接入（可连蓝牙 BMS/计量模块或小哈锂电）"
                    : "未接入（可连车辆蓝牙、BMS/计量模块或小哈锂电）"
                return (emptyHint, DS.textSecondary)
            }
            return (b.summaryText, DS.textSecondary)
        }()
        return ListRow(
            title: "电量与电压",
            subtitle: info.0,
            subtitleColor: info.1,
            icon: "battery.75percent",
            tint: DS.green,
            action: { showBatterySettings = true }
        ) {
            if !controller.bmsConfig.enabled || !controller.bmsConfig.isDeviceConfigured {
                PillButton(title: "配置", filled: false) { showBatterySettings = true }
            } else if controller.isBMSActive {
                PillButton(title: "断开", color: DS.red, filled: false) { controller.toggleBMSConnection() }
            } else {
                PillButton(title: "连接") { controller.toggleBMSConnection() }
            }
        }
    }

    // MARK: Tools

    @ViewBuilder
    private var webPreviewRows: some View {
        SwitchRow(
            title: "网页预览",
            subtitle: controller.isPreviewServerRunning ? "同一局域网的浏览器可查看画面、切主题、下载日志" : "在电脑浏览器查看实时画面与诊断日志",
            icon: "globe",
            tint: DS.accent,
            accent: DS.accent,
            isOn: Binding(
                get: { controller.isPreviewServerRunning },
                set: { _ in controller.togglePreviewServer() }
            )
        )
        if controller.isPreviewServerRunning {
            HStack(spacing: 6) {
                Text(controller.httpPreviewURLString)
                    .font(.footnote.monospaced())
                    .foregroundStyle(DS.accentText)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(DS.bg)
                    .clipShape(RoundedRectangle(cornerRadius: DS.smallRadius, style: .continuous))
                Button {
                    UIPasteboard.general.string = controller.httpPreviewURLString
                    copiedURLHint = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copiedURLHint = false }
                } label: {
                    Image(systemName: copiedURLHint ? "checkmark" : "doc.on.doc")
                        .font(.subheadline)
                        .foregroundStyle(copiedURLHint ? DS.green : DS.textSecondary)
                        .frame(width: 36, height: 36)
                }
                .accessibilityLabel("复制地址")
                if let url = URL(string: "http://127.0.0.1:\(controller.activeHttpPort)") {
                    Link(destination: url) {
                        Image(systemName: "arrow.up.right.square")
                            .font(.subheadline)
                            .foregroundStyle(DS.textSecondary)
                            .frame(width: 36, height: 36)
                    }
                    .accessibilityLabel("本机打开")
                }
            }
            .padding(.leading, 64)
            .padding(.trailing, 10)
            .padding(.bottom, 12)
        }
    }

    @ViewBuilder
    private var logsRows: some View {
        ListRow(
            title: "诊断日志",
            subtitle: "\(controller.logs.count) 条记录，\(controller.redactDiagnosticLogs ? "已默认脱敏，可直接导出提交" : "已关闭脱敏，请勿公开分享")",
            icon: "doc.text.magnifyingglass",
            tint: DS.textSecondary,
            showChevron: false,
            action: { withAnimation(.easeInOut(duration: 0.2)) { showLogs.toggle() } }
        ) {
            Image(systemName: "chevron.down")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(DS.textTertiary)
                .rotationEffect(.degrees(showLogs ? 180 : 0))
        }
        if showLogs {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("隐私脱敏（默认开启）")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(DS.textPrimary)
                        Text(controller.redactDiagnosticLogs ? "自动隐藏 SN / MAC / 目的地 / IP，方便直接提交反馈" : "已关闭脱敏，请勿直接公开分享或提交")
                            .font(.caption2)
                            .foregroundStyle(controller.redactDiagnosticLogs ? DS.textSecondary : DS.amber)
                    }
                    Spacer(minLength: 8)
                    Toggle("", isOn: $controller.redactDiagnosticLogs)
                        .labelsHidden()
                        .tint(DS.accent)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(DS.bg)
                .clipShape(RoundedRectangle(cornerRadius: DS.smallRadius, style: .continuous))
                HStack(spacing: 8) {
                    Button {
                        guard exportedShareItem == nil,
                              let url = controller.exportDiagnosticFileURL() else { return }
                        exportedShareItem = ShareableURL(url: url)
                    } label: {
                        Label("导出", systemImage: "square.and.arrow.up")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .background(DS.accent)
                            .foregroundStyle(DS.onAccent)
                            .clipShape(RoundedRectangle(cornerRadius: DS.smallRadius, style: .continuous))
                    }
                    SecondaryButton(title: copiedLogHint ? "已复制" : "复制", icon: "doc.on.doc", color: DS.textPrimary) {
                        UIPasteboard.general.string = controller.exportDiagnosticText()
                        copiedLogHint = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copiedLogHint = false }
                    }
                    SecondaryButton(title: "清空", icon: "trash", color: DS.red) {
                        controller.clearLogs()
                    }
                }
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            if controller.logs.isEmpty {
                                Text("暂无诊断日志")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(DS.textSecondary)
                            }
                            ForEach(Array(controller.logs.enumerated()), id: \.offset) { idx, line in
                                Text(line)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(DS.textPrimary)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .id(idx)
                            }
                        }
                    }
                    .frame(height: 200)
                    .padding(10)
                    .background(DS.bg)
                    .clipShape(RoundedRectangle(cornerRadius: DS.smallRadius, style: .continuous))
                    .onAppear {
                        if controller.logs.count > 0 { proxy.scrollTo(controller.logs.count - 1, anchor: .bottom) }
                    }
                    .onChange(of: controller.logs.count) { count in
                        if count > 0 {
                            withAnimation(.easeOut(duration: 0.15)) {
                                proxy.scrollTo(count - 1, anchor: .bottom)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
            .transition(.opacity)
        }
    }

    // MARK: Bottom primary action (thumb zone)

    private var streamActionBar: some View {
        let streaming = controller.isStreamingToNinebot
        return Button {
            controller.toggleNinebotStreaming()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: streaming ? "stop.fill" : "play.fill")
                    .font(.body.weight(.bold))
                Text(streaming ? "停止投屏" : "开始投屏到\(controller.dashboardModel.shortActionTitle)")
                    .font(.headline)
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(streaming ? DS.red : DS.accent)
            .foregroundStyle(DS.onAccent)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: (streaming ? DS.red : DS.accent).opacity(0.25), radius: 16, y: 6)
        }
        .buttonStyle(PressableButtonStyle())
        .animation(.easeInOut(duration: 0.2), value: streaming)
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 8)
        .background(
            LinearGradient(
                stops: [
                    .init(color: DS.bg.opacity(0), location: 0),
                    .init(color: DS.bg, location: 0.3),
                    .init(color: DS.bg, location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: .bottom)
        )
    }

    // MARK: Source badge

    private var sourceBadgeTitle: String {
        if controller.isDemoMode { return "模拟骑行" }
        if controller.activeTelemetrySource == .externalController && controller.controllerState.isConnected {
            return controller.externalControllerConfig.kind.shortBadge
        }
        if controller.activeTelemetrySource == .vehicleBLE && controller.bleState.isConnected {
            return "车辆蓝牙"
        }
        return "手机定位"
    }

    private var sourceBadgeColor: Color {
        if controller.isDemoMode { return DS.purple }
        if controller.activeTelemetrySource == .externalController && controller.controllerState.isConnected {
            return DS.accent
        }
        if controller.activeTelemetrySource == .vehicleBLE && controller.bleState.isConnected {
            return DS.accent
        }
        return DS.green
    }
}

// MARK: - Reusable components

private struct SectionHeader<Trailing: View>: View {
    let title: String
    let trailing: Trailing

    init(title: String, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.trailing = trailing()
    }

    var body: some View {
        HStack {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(DS.textSecondary)
                .tracking(0.5)
            Spacer()
            trailing
        }
        .padding(.horizontal, 4)
        .padding(.top, 10)
        .padding(.bottom, 2)
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(title: String) {
        self.init(title: title) { EmptyView() }
    }
}

private struct GroupCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.surface)
        .clipShape(RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous)
                .stroke(DS.border, lineWidth: 1)
        )
    }
}

private struct RowDivider: View {
    var inset: CGFloat = 64

    var body: some View {
        Rectangle()
            .fill(DS.separator)
            .frame(height: 1)
            .padding(.leading, inset)
    }
}

private struct IconTile: View {
    let systemName: String
    let tint: Color
    var size: CGFloat = 34

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.16))
            .clipShape(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
    }
}

private struct StatusDot: View {
    let color: Color
    var size: CGFloat = 8

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .padding(3)
            .background(Circle().fill(color.opacity(0.18)))
            .animation(.easeInOut(duration: 0.25), value: color)
    }
}

private struct PillLabel: View {
    @Environment(\.colorScheme) private var scheme
    let text: String
    let color: Color
    var monospaced: Bool = false

    var body: some View {
        Text(text)
            .font(monospaced ? .caption2.weight(.semibold).monospacedDigit() : .caption2.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(color)
            .background(color.opacity(scheme == .light ? 0.10 : 0.16))
            .clipShape(Capsule())
    }
}

private struct OverlayBadge: View {
    let text: String
    var dotColor: Color? = nil

    var body: some View {
        HStack(spacing: 5) {
            if let dotColor {
                Circle().fill(dotColor).frame(width: 6, height: 6)
            }
            Text(text)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white.opacity(0.92))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Color.black.opacity(0.55))
        .clipShape(Capsule())
    }
}

private struct PillButton: View {
    let title: String
    var color: Color = DS.accent
    var filled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(minWidth: 64, minHeight: 32)
                .foregroundStyle(filled ? DS.onAccent : color)
                .background(filled ? color : Color.clear)
                .clipShape(Capsule())
                .overlay(
                    Capsule().stroke(filled ? Color.clear : color.opacity(0.55), lineWidth: 1)
                )
        }
        .buttonStyle(PressableButtonStyle())
    }
}

private struct SecondaryButton: View {
    let title: String
    var icon: String? = nil
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon)
                }
                Text(title)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, minHeight: 40)
            .overlay(
                RoundedRectangle(cornerRadius: DS.smallRadius, style: .continuous)
                    .stroke(color.opacity(0.45), lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
    }
}

private struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.75 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Standard list row: icon tile, title (+ badge), status subtitle and trailing accessory.
private struct ListRow<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    var subtitleColor: Color = DS.textSecondary
    var subtitleLineLimit: Int = 2
    let icon: String
    let tint: Color
    var badge: String? = nil
    var badgeColor: Color = DS.accentText
    var showChevron: Bool = true
    var action: (() -> Void)? = nil
    let trailing: Trailing

    init(
        title: String,
        subtitle: String? = nil,
        subtitleColor: Color = DS.textSecondary,
        subtitleLineLimit: Int = 2,
        icon: String,
        tint: Color,
        badge: String? = nil,
        badgeColor: Color = DS.accentText,
        showChevron: Bool = true,
        action: (() -> Void)? = nil,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.subtitle = subtitle
        self.subtitleColor = subtitleColor
        self.subtitleLineLimit = subtitleLineLimit
        self.icon = icon
        self.tint = tint
        self.badge = badge
        self.badgeColor = badgeColor
        self.showChevron = showChevron
        self.action = action
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 14) {
            IconTile(systemName: icon, tint: tint)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(DS.textPrimary)
                        .lineLimit(1)
                    if let badge {
                        PillLabel(text: badge, color: badgeColor)
                    }
                }
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(subtitleColor)
                        .lineLimit(subtitleLineLimit)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 4)
            trailing
            if Trailing.self == EmptyView.self && showChevron && action != nil {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(DS.textTertiary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(minHeight: 60)
        .contentShape(Rectangle())
        .onTapGesture { action?() }
    }
}

extension ListRow where Trailing == EmptyView {
    init(
        title: String,
        subtitle: String? = nil,
        subtitleColor: Color = DS.textSecondary,
        subtitleLineLimit: Int = 2,
        icon: String,
        tint: Color,
        badge: String? = nil,
        badgeColor: Color = DS.accentText,
        showChevron: Bool = true,
        action: (() -> Void)? = nil
    ) {
        self.init(
            title: title,
            subtitle: subtitle,
            subtitleColor: subtitleColor,
            subtitleLineLimit: subtitleLineLimit,
            icon: icon,
            tint: tint,
            badge: badge,
            badgeColor: badgeColor,
            showChevron: showChevron,
            action: action
        ) { EmptyView() }
    }
}

private struct SwitchRow: View {
    let title: String
    var subtitle: String? = nil
    let icon: String
    let tint: Color
    var accent: Color = DS.accent
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 14) {
            IconTile(systemName: icon, tint: tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(DS.textPrimary)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(DS.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 4)
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .tint(accent)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(minHeight: 60)
    }
}

private struct MetricTile: View {
    let label: String
    let value: String
    var unit: String? = nil
    var accent: Color = DS.textPrimary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption)
                .foregroundStyle(DS.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            HStack(alignment: .lastTextBaseline, spacing: 3) {
                Text(value)
                    .font(.title3.weight(.bold).monospacedDigit())
                    .foregroundStyle(accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if let unit {
                    Text(unit)
                        .font(.caption2)
                        .foregroundStyle(DS.textSecondary)
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(DS.surface)
        .clipShape(RoundedRectangle(cornerRadius: DS.innerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DS.innerRadius, style: .continuous)
                .stroke(DS.border, lineWidth: 1)
        )
    }
}

private struct AlertCard: View {
    let icon: String
    let color: Color
    let title: String
    let message: String
    var actionTitle: String? = nil
    var actionIcon: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: icon)
                    .font(.body)
                    .foregroundStyle(color)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(color)
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(DS.textPrimary.opacity(0.86))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let actionTitle, let action {
                Button(action: action) {
                    HStack(spacing: 6) {
                        if let actionIcon { Image(systemName: actionIcon) }
                        Text(actionTitle)
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .background(color)
                    .foregroundStyle(DS.onAccent)
                    .clipShape(RoundedRectangle(cornerRadius: DS.smallRadius, style: .continuous))
                }
                .buttonStyle(PressableButtonStyle())
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous)
                .stroke(color.opacity(0.4), lineWidth: 1)
        )
    }
}

// MARK: - Favorite theme quick strip

private struct FavoriteThemeStrip: View {
    let selected: DashboardTheme
    let favorites: Set<DashboardTheme>
    let onSelect: (DashboardTheme) -> Void
    let onOpenGallery: () -> Void

    var body: some View {
        let ordered = ThemeFavorites.ordered(favorites)
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Image(systemName: "star.fill")
                        .font(.caption2)
                        .foregroundStyle(DS.amber)
                    Text("收藏")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(DS.textSecondary)
                }
                .padding(.leading, 2)

                ForEach(ordered) { theme in
                    let isSelected = theme == selected
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) { onSelect(theme) }
                    } label: {
                        HStack(spacing: 5) {
                            if isSelected {
                                Circle()
                                    .fill(DS.accent)
                                    .frame(width: 6, height: 6)
                            }
                            Text(theme.displayName)
                                .font(.caption.weight(isSelected ? .bold : .medium))
                                .foregroundStyle(isSelected ? DS.accentText : DS.textPrimary)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(isSelected ? DS.accent.opacity(0.12) : DS.surface)
                        .clipShape(Capsule())
                        .overlay(
                            Capsule()
                                .stroke(isSelected ? DS.accent : DS.border, lineWidth: isSelected ? 1.3 : 1)
                        )
                    }
                    .buttonStyle(.plain)
                }

                Button(action: onOpenGallery) {
                    HStack(spacing: 3) {
                        Text("全部")
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(DS.textTertiary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 1)
        }
        .padding(.horizontal, -16)
    }
}

// MARK: - Preview canvas

private struct LiveDashboardPreviewCanvas: View {
    @ObservedObject var store: DashboardPreviewStore
    var aspectRatio: CGFloat = 848.0 / 480.0

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: DS.innerRadius, style: .continuous)
                .fill(Color.black)
            if let img = store.image {
                Image(decorative: img, scale: 1.0)
                    .resizable()
                    .aspectRatio(aspectRatio, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: DS.innerRadius, style: .continuous))
            } else {
                ProgressView()
                    .tint(DS.accent)
            }
        }
    }
}

private struct ShareableURL: Identifiable, Equatable {
    let url: URL
    var id: String { url.path }
}

private struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    let onComplete: () -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in
            DispatchQueue.main.async {
                onComplete()
            }
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

// MARK: - Welcome notice

private struct WelcomeNoticeOverlay: View {
    let onConfirm: () -> Void

    private let steps: [(number: String, title: String, detail: String)] = [
        ("1", "连接仪表 Wi-Fi", "手机先连上九号仪表发出的 Wi-Fi 热点。"),
        ("2", "先打开 NinebotDash", "保持官方「九号出行」处于完全关闭状态，先打开本 App。"),
        ("3", "打开九号出行进投屏", "再打开「九号出行」进入仪表投屏，等待仪表屏幕出现画面。"),
        ("4", "划掉九号出行并投屏", "仪表出画后，立即在后台彻底划掉「九号出行」，切回本 App 点击「开始投屏」。")
    ]

    var body: some View {
        ZStack {
            Color.black.opacity(0.72)
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) {
                        IconTile(systemName: "checkmark.shield.fill", tint: DS.accent, size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("欢迎使用 NinebotDash")
                                .font(.headline.weight(.bold))
                                .foregroundStyle(DS.textPrimary)
                            Text("开源免费，首次使用请花 30 秒看完")
                                .font(.footnote)
                                .foregroundStyle(DS.textSecondary)
                        }
                    }

                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(DS.amber)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("免费声明，谨防被骗")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(DS.amber)
                            Text("本软件完全免费开源，不收取任何费用！如您通过付费购买或他人倒卖渠道获取，请提高警惕谨防被骗。")
                                .font(.footnote)
                                .foregroundStyle(DS.textPrimary.opacity(0.9))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(DS.amber.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: DS.innerRadius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: DS.innerRadius, style: .continuous)
                            .stroke(DS.amber.opacity(0.4), lineWidth: 1)
                    )

                    Text("推荐投屏步骤")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(DS.textPrimary)

                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(steps, id: \.number) { step in
                            HStack(alignment: .top, spacing: 12) {
                                Text(step.number)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(DS.accentText)
                                    .frame(width: 24, height: 24)
                                    .background(DS.accent.opacity(0.16))
                                    .clipShape(Circle())

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(step.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(DS.textPrimary)
                                    Text(step.detail)
                                        .font(.footnote)
                                        .foregroundStyle(DS.textSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }

                    Text("模拟骑行默认关闭，如需在家预览仪表效果，可在首页「工具」中开启。")
                        .font(.caption)
                        .foregroundStyle(DS.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)

                    Button(action: onConfirm) {
                        Text("我已知晓，开始使用")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(DS.accent)
                            .foregroundStyle(DS.onAccent)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(PressableButtonStyle())
                }
                .padding(20)
                .background(DS.surface)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(DS.border, lineWidth: 1)
                )
                .padding(.horizontal, 20)
                .padding(.vertical, 36)
            }
            .scrollIndicators(.hidden)
        }
    }
}

// MARK: - Settings

/// Native grouped `Form` with system-style colored icon tiles.
private struct SettingsLabel: View {
    let title: String
    var subtitle: String? = nil
    let icon: String
    let tint: Color

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(DS.onAccent)
                .frame(width: 29, height: 29)
                .background(tint)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .foregroundStyle(.primary)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

private struct SettingsNavRow: View {
    let title: String
    var subtitle: String? = nil
    let icon: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                SettingsLabel(title: title, subtitle: subtitle, icon: icon, tint: tint)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .tint(.primary)
    }
}

private struct SettingsSheet: View {
    @Environment(\.openURL) private var openURL
    @ObservedObject var controller: DashboardController
    @Binding var appearance: PanelAppearance
    let onOpenBLESettings: () -> Void
    let onOpenControllerSettings: () -> Void
    let onOpenBatterySettings: () -> Void
    let onOpenNavigationSettings: () -> Void
    let onOpenWhatsNew: () -> Void
    let onOpenWelcomeNotice: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("面板外观") {
                    Picker("面板外观", selection: $appearance) {
                        ForEach(PanelAppearance.allCases, id: \.self) { choice in
                            Text(choice.title).tag(choice)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section("功能") {
                    SettingsNavRow(
                        title: "\(controller.mapProvider.shortName)骑行导航",
                        subtitle: controller.amapKeyConfigured
                            ? "已配置 \(controller.mapProvider.shortName) Key，\(controller.navTravelMode.displayName)"
                            : "尚未配置\(controller.mapProvider.shortName) Key",
                        icon: "location.north.line.fill",
                        tint: DS.accent,
                        action: onOpenNavigationSettings
                    )
                    SettingsNavRow(
                        title: "电量与电压",
                        subtitle: controller.resolvedBattery.summaryText,
                        icon: "battery.75percent",
                        tint: DS.green,
                        action: onOpenBatterySettings
                    )
                    if controller.dashboardModel.brand != .zeeho {
                        SettingsNavRow(
                            title: "九号车辆蓝牙",
                            subtitle: controller.hasValidBLECredentials
                                ? "已导入凭证，\(controller.bleState.statusText)"
                                : "车辆 SN、离线凭证与车型",
                            icon: "antenna.radiowaves.left.and.right",
                            tint: DS.blue,
                            action: onOpenBLESettings
                        )
                    }
                    SettingsNavRow(
                        title: "外接控制器",
                        subtitle: controller.externalControllerConfig.enabled
                            ? "\(controller.externalControllerConfig.kind.displayName)，\(controller.controllerState.statusText)"
                            : (controller.dashboardModel.brand == .zeeho ? "未启用" : "未启用（可与九号蓝牙同时连接）"),
                        icon: "cpu",
                        tint: DS.purple,
                        action: onOpenControllerSettings
                    )
                }

                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("仪表尺寸")
                        Picker("仪表尺寸", selection: $controller.dashboardModel) {
                            ForEach(NinebotDashboardModel.allCases) { model in
                                Text(model.shortBadge).tag(model)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        Text(controller.dashboardModel.specSummary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 4)

                    HStack {
                        Text("仪表地址")
                        Spacer()
                        TextField(
                            controller.dashboardModel.brand == .zeeho
                                ? "自动查找（默认 \(controller.dashboardModel.defaultIP)）"
                                : controller.dashboardModel.defaultIP,
                            text: $controller.targetIP
                        )
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.decimalPad)
                            .font(.body.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("画面帧率")
                        Picker("画面帧率", selection: $controller.targetFps) {
                            ForEach(controller.dashboardModel.availableFpsOptions, id: \.self) { fps in
                                Text("\(fps)").tag(fps)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        Text(fpsHint)
                            .font(.caption)
                            .foregroundStyle(fpsHintIsWarning ? DS.amber : Color.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 4)

                    Toggle(isOn: $controller.keepAliveEnabled) {
                        SettingsLabel(title: "锁屏后台保活", subtitle: "息屏装兜骑行时保持仪表画面不断连", icon: "lock.iphone", tint: DS.accent)
                    }
                    if controller.dashboardModel.brand != .zeeho && controller.hasEverConnectedBLE {
                        Toggle(isOn: $controller.autoConnectAndCastOnDashboardWiFi) {
                            SettingsLabel(
                                title: "连上仪表 Wi-Fi 自动投屏",
                                subtitle: "需已保存有效蓝牙凭证；确认车辆在线后自动连蓝牙并开播（防家用路由误触）",
                                icon: "play.circle.fill",
                                tint: DS.green
                            )
                        }
                        if let detected = controller.detectedDashboardWiFi {
                            LabeledContent("已检测到仪表 Wi-Fi", value: detected.gatewayIP)
                                .font(.caption.monospacedDigit())
                        }
                    }
                    Toggle(isOn: $controller.antiPreemptKeepalive) {
                        SettingsLabel(title: "防官方投屏抢屏", subtitle: "停车时保持画面持续刷新，避免后台「九号出行」抢回画面", icon: "shield.lefthalf.filled", tint: DS.amber)
                    }
                    Toggle(isOn: $controller.autoConnectOnLaunch) {
                        SettingsLabel(
                            title: "打开 App 自动连接车机",
                            subtitle: "启动后自动寻找仪表并开始投屏，省掉手动点「开始投屏」",
                            icon: "bolt.badge.clock.fill",
                            tint: DS.green
                        )
                    }
                } header: {
                    Text("仪表与投屏")
                }

                Section("测速与表盘") {
                    if controller.dashboardModel.brand != .zeeho {
                        Toggle(isOn: $controller.preferBLETelemetry) {
                            SettingsLabel(title: "优先使用车辆蓝牙数据", subtitle: "连上车辆蓝牙后，用车辆车速与电量替代手机测速", icon: "antenna.radiowaves.left.and.right", tint: DS.blue)
                        }
                    }
                    Toggle(isOn: $controller.weatherAlertEnabled) {
                        SettingsLabel(title: "下雨天气提醒", subtitle: "填了高德 Key 时，每 15 分钟用当前位置查一次高德天气，要下雨时仪表顶部弹提示", icon: "cloud.rain", tint: DS.accent)
                    }
                    Toggle(isOn: $controller.nitroEnabled) {
                        SettingsLabel(
                            title: "氮气加速特效",
                            subtitle: "触发原厂氮气或满把爆发加速时，全表盘叠加紫色线条穿梭与双侧爆闪",
                            icon: "bolt.horizontal.fill",
                            tint: DS.purple
                        )
                    }
                    if controller.nitroEnabled {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("氮气触发方式")
                            Picker("氮气触发方式", selection: $controller.nitroMode) {
                                ForEach(NitroTriggerMode.allCases) { mode in
                                    Text(mode.shortLabel).tag(mode)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            Text(controller.nitroMode.displayName)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)

                        if controller.nitroMode != .factoryOnly {
                            Toggle(isOn: $controller.nitroAlgorithmCooldownEnabled) {
                                SettingsLabel(
                                    title: "算法氮气蓄力冷却",
                                    subtitle: controller.nitroAlgorithmCooldownEnabled
                                        ? "满管约喷 5 秒，巡航/回收自动回充（耗尽冷却）"
                                        : "已关闭冷却：每次猛加速即刻无限触发紫色穿梭",
                                    icon: "flame.fill",
                                    tint: DS.purple
                                )
                            }
                            VStack(alignment: .leading, spacing: 8) {
                                Text("算法触发灵敏度")
                                Picker("算法触发灵敏度", selection: $controller.nitroSensitivity) {
                                    ForEach(NitroSensitivity.allCases) { sens in
                                        Text(sens.shortLabel).tag(sens)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .labelsHidden()
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    Toggle(isOn: $controller.imuFusionEnabled) {
                        SettingsLabel(title: "车速灵敏度优化", subtitle: "融合手机惯导，让起步、刹车时车速更跟手（推荐）", icon: "gyroscope", tint: DS.accent)
                    }
                    if controller.imuFusionEnabled {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("加速跟手度")
                            Picker("加速跟手度", selection: $controller.gpsLagCompensationSec) {
                                Text("轻度").tag(0.8)
                                Text("标准").tag(1.4)
                                Text("激进").tag(2.0)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }
                        .padding(.vertical, 4)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("速度表满刻度（km/h）")
                        Picker("速度表满刻度", selection: $controller.maxScaleKmh) {
                            Text("60").tag(60.0)
                            Text("80").tag(80.0)
                            Text("100").tag(100.0)
                            Text("120").tag(120.0)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }
                    .padding(.vertical, 4)
                }

                Section("网页预览服务") {
                    HStack {
                        Text("服务端口")
                        Spacer()
                        TextField("9888", value: $controller.httpPort, format: .number.grouping(.never))
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.numberPad)
                            .font(.body.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Button("应用端口并重启预览服务") {
                        controller.startPreviewServer()
                    }
                }

                Section("关于") {
                    LabeledContent("版本", value: controller.appVersionLabel)
                    Button {
                        if controller.isUpdateAvailable {
                            let target = AppUpdateChecker.sanitizedReleaseURL(controller.latestReleaseInfo?.releaseURL)
                            if let url = URL(string: target) { openURL(url) }
                        } else {
                            controller.checkForUpdates(manual: true)
                        }
                    } label: {
                        HStack {
                            SettingsLabel(
                                title: controller.isUpdateAvailable ? "下载新版本" : "检查更新",
                                subtitle: controller.updateStatusText,
                                icon: "arrow.triangle.2.circlepath",
                                tint: DS.accent
                            )
                            Spacer()
                            if controller.isCheckingForUpdates {
                                ProgressView()
                            }
                        }
                    }
                    .tint(.primary)
                    .disabled(controller.isCheckingForUpdates)

                    SettingsNavRow(title: "GitHub 发布页", icon: "arrow.up.right.square", tint: DS.textTertiary) {
                        let target = AppUpdateChecker.sanitizedReleaseURL(controller.latestReleaseInfo?.releaseURL)
                        if let url = URL(string: target) { openURL(url) }
                    }
                    SettingsNavRow(
                        title: "本次更新内容",
                        subtitle: "\(WhatsNewCatalog.current.versionBadge) 社区致谢与新功能",
                        icon: "sparkles",
                        tint: DS.purple,
                        action: onOpenWhatsNew
                    )
                    SettingsNavRow(title: "免费声明与使用步骤", icon: "info.circle", tint: DS.amber, action: onOpenWelcomeNotice)
                    LabeledContent("本机地址", value: controller.localIP)
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .tint(DS.accent)
    }

    private var fpsHintIsWarning: Bool {
        if controller.dashboardModel == .zeehoSixTwoInch {
            return controller.targetFps >= 60
        }
        return controller.targetFps > 15
    }

    private var fpsHint: String {
        switch controller.dashboardModel {
        case .zeehoSixTwoInch:
            if controller.targetFps >= 60 {
                return "60 FPS 为极核实验高帧率，实际帧率取决于仪表拉帧上限与 Wi-Fi 稳定性。"
            }
            return "极核 6.2 寸支持最高 60 FPS（常用 25 / 30 FPS，可切换 60 FPS 测试）。"
        case .fourThreeInch:
            if controller.targetFps > 15 {
                return "高于 15 FPS 会明显增加仪表画面与车速显示延迟；4.3 寸仪表最高自动限制为 10 FPS。"
            }
            return "4.3 寸仪表最高自动限制为 10 FPS。"
        case .sevenInch:
            if controller.targetFps > 15 {
                return "高于 15 FPS 会明显增加仪表画面与车速显示延迟；7 寸仪表最高自动限制为 25 FPS。"
            }
            return "7 寸仪表最高自动限制为 25 FPS，画面自动等比适配。"
        case .fiveInch:
            if controller.targetFps > 15 {
                return "高于 15 FPS 会明显增加仪表画面与车速显示延迟，建议切回 15。"
            }
            return "推荐 15 FPS，延迟最低。"
        }
    }
}
#endif
