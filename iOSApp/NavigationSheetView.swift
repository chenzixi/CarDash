// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

#if os(iOS)
import SwiftUI

#if canImport(NinebotDashCore)
import NinebotDashCore
#endif

struct NavigationSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @ObservedObject var controller: DashboardController

    @State private var searchQuery: String = ""
    @State private var keyInput: String = ""
    @State private var showKeyPlain: Bool = false
    @State private var showKeySection: Bool = false
    @State private var searchDebounceTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            Form {
                if controller.isDemoMode {
                    Section("离线动态插拔演示") {
                        Toggle("模拟导航路线（预览地图展开与改布局）", isOn: $controller.demoNavigationEnabled)
                    }
                }

                if controller.isNavigationActive {
                    activeNavigationSection
                }

                destinationSearchSection

                if !controller.navSearchResults.isEmpty {
                    searchResultsSection
                }

                if !controller.navRecentDestinations.isEmpty && searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    recentDestinationsSection
                }

                travelPreferencesSection
                keyConfigurationSection
            }
            .navigationTitle("\(controller.mapProvider.shortName)骑行导航")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .onAppear {
                showKeySection = !controller.amapKeyConfigured
                controller.clearNavigationMessages()
            }
            .onChange(of: controller.mapProvider) { _ in
                keyInput = ""
                searchQuery = ""
                controller.cancelNavigationSearch(clearResults: true)
                showKeySection = !controller.amapKeyConfigured
            }
            .onDisappear {
                searchDebounceTask?.cancel()
                controller.cancelNavigationSearch(clearResults: false)
            }
        }
    }

    // MARK: - Active Navigation Banner

    private var activeNavigationSection: some View {
        Section("当前骑行导航") {
            let nav = controller.navHUDState
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: nav.status == .arrived ? "flag.checkered.circle.fill" : "location.north.circle.fill")
                        .font(.title3)
                        .foregroundStyle(nav.status == .rerouting ? DS.amber : (nav.status == .arrived ? DS.green : DS.accentText))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(nav.destinationName.isEmpty ? "目的地" : nav.destinationName)
                            .font(.subheadline.weight(.bold))
                        Text(controller.navigationSummaryLine)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                HStack(spacing: 10) {
                    if !controller.selectedTheme.capabilities.supportsNavigation {
                        Button {
                            controller.selectedTheme = .navHud
                            dismiss()
                        } label: {
                            Label("切换到战机导航仪表", systemImage: "map")
                                .font(.caption.weight(.bold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(DS.accent)
                        .foregroundStyle(DS.onAccent)
                    }

                    Button(role: .destructive) {
                        controller.stopNavigation()
                    } label: {
                        Label("结束导航", systemImage: "xmark.circle")
                            .font(.caption.weight(.bold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: - Search Destination

    private var destinationSearchSection: some View {
        Section("搜索目的地") {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("输入目的地名称，如 望京SOHO", text: $searchQuery)
                    .submitLabel(.search)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit {
                        triggerExplicitSearch()
                    }
                    .onChange(of: searchQuery) { newVal in
                        scheduleDebouncedSuggestions(newVal)
                    }
                if !searchQuery.isEmpty {
                    Button {
                        searchDebounceTask?.cancel()
                        searchQuery = ""
                        controller.cancelNavigationSearch(clearResults: true)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            Button {
                triggerExplicitSearch()
            } label: {
                HStack {
                    if controller.isSearchingNavPOI || controller.isPlanningNavRoute {
                        ProgressView()
                            .scaleEffect(0.85)
                    } else {
                        Image(systemName: "magnifyingglass.circle.fill")
                    }
                    Text(controller.isPlanningNavRoute ? "正在规划骑行路线…" : "搜索地点")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
            }
            .disabled(
                !controller.amapKeyConfigured
                    || searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || controller.isSearchingNavPOI
                    || controller.isPlanningNavRoute
            )

            if !controller.amapKeyConfigured {
                Text("请先在下方配置您自己的\(controller.mapProvider.displayName) Key，即可搜索地点并规划骑行路线。")
                    .font(.caption)
                    .foregroundStyle(DS.amber)
            }

            if let err = controller.navErrorMessage {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(DS.red)
            }
            if let info = controller.navInfoMessage {
                Text(info)
                    .font(.caption)
                    .foregroundStyle(DS.green)
            }
        }
    }

    private var searchResultsSection: some View {
        Section("搜索结果（点击开始导航）") {
            ForEach(controller.navSearchResults) { poi in
                Button {
                    controller.startNavigation(to: poi, autoSwitchTheme: true)
                } label: {
                    HStack(alignment: .center, spacing: 10) {
                        Image(systemName: "mappin.circle.fill")
                            .font(.title3)
                            .foregroundStyle(DS.accentText)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(poi.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(poi.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        if let dist = poi.distanceMeters {
                            Text(formatMeters(dist))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(DS.accentText)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .disabled(controller.isPlanningNavRoute)
            }
        }
    }

    private var recentDestinationsSection: some View {
        Section {
            ForEach(controller.navRecentDestinations) { poi in
                Button {
                    controller.startNavigation(to: poi, autoSwitchTheme: true)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "clock.arrow.circlepath")
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(poi.name)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(poi.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
                            .font(.caption)
                            .foregroundStyle(DS.accentText)
                    }
                }
                .disabled(!controller.amapKeyConfigured || controller.isPlanningNavRoute)
            }
        } header: {
            HStack {
                Text("最近目的地")
                Spacer()
                Button("清空") {
                    controller.clearRecentNavDestinations()
                }
                .font(.caption)
            }
        }
    }

    // MARK: - Travel Mode & Map Backdrop

    private var travelPreferencesSection: some View {
        Section("路线与显示偏好") {
            Picker("地图服务", selection: $controller.mapProvider) {
                ForEach(MapServiceProvider.allCases) { provider in
                    Text(provider.displayName).tag(provider)
                }
            }

            Picker("骑行路线类型", selection: $controller.navTravelMode) {
                Text("电动车骑行（推荐）").tag(NavigationTravelMode.electrobike)
                Text("自行车骑行").tag(NavigationTravelMode.bicycling)
            }

            Toggle(isOn: $controller.navSimpleModeEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("简易导航模式")
                    Text("仅显示超大转向箭头与剩余距离，适合小屏或强光下快速查看")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Toggle(isOn: $controller.navDarkMapBackdropEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("显示暗黑街道底图")
                    Text(
                        controller.navSimpleModeEnabled
                            ? "关闭简易导航模式后可显示街道底图"
                            : "联网时加载暗黑风格实时街道底图，断网或信号弱时自动切换为路线图"
                    )
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            }
            .disabled(controller.navSimpleModeEnabled)
        }
    }

    // MARK: - User-Provided Amap Key Setup

    private var keyConfigurationSection: some View {
        Section {
            DisclosureGroup(isExpanded: $showKeySection) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        if showKeyPlain {
                            TextField(controller.mapProvider.keyFieldTitle, text: $keyInput)
                                .font(.footnote.monospaced())
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        } else {
                            SecureField(controller.mapProvider.keyFieldTitle, text: $keyInput)
                                .font(.footnote.monospaced())
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        Button {
                            showKeyPlain.toggle()
                        } label: {
                            Image(systemName: showKeyPlain ? "eye.slash" : "eye")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(spacing: 10) {
                        Button {
                            let toSave = keyInput
                            controller.saveAndValidateAmapKey(toSave) { ok in
                                if ok {
                                    keyInput = ""
                                    showKeySection = false
                                }
                            }
                        } label: {
                            HStack(spacing: 6) {
                                if controller.isValidatingAmapKey {
                                    ProgressView().scaleEffect(0.8)
                                }
                                Text(controller.isValidatingAmapKey ? "验证中…" : "保存并验证 Key")
                                    .font(.caption.weight(.bold))
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(DS.accent)
                        .foregroundStyle(DS.onAccent)
                        .disabled(keyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || controller.isValidatingAmapKey)

                        if controller.amapKeyConfigured {
                            Button(role: .destructive) {
                                controller.clearAmapKey()
                                keyInput = ""
                            } label: {
                                Text("清除")
                                    .font(.caption.weight(.semibold))
                            }
                            .buttonStyle(.bordered)
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("如何准备自己的\(controller.mapProvider.displayName) Key（免费）：")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                        ForEach(Array(controller.mapProvider.keySetupSteps.enumerated()), id: \.offset) { index, step in
                            Text("\(index + 1). \(step)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.top, 2)

                    Button {
                        if let url = URL(string: controller.mapProvider.consoleURL) {
                            openURL(url)
                        }
                    } label: {
                        Label("打开\(controller.mapProvider.shortName)开放平台控制台", systemImage: "arrow.up.right.square")
                            .font(.caption.weight(.semibold))
                    }
                }
                .padding(.vertical, 4)
            } label: {
                HStack {
                    Label("\(controller.mapProvider.shortName)地图 Key", systemImage: "key.fill")
                    Spacer()
                    Text(controller.amapKeyConfigured ? "已配置（\(controller.amapKeyMasked)）" : "未配置")
                        .font(.caption.monospaced())
                        .foregroundStyle(controller.amapKeyConfigured ? DS.green : DS.amber)
                }
            }
        } header: {
            Text("\(controller.mapProvider.shortName)地图配置")
        }
    }

    // MARK: - Helpers

    private func scheduleDebouncedSuggestions(_ text: String) {
        searchDebounceTask?.cancel()
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard controller.amapKeyConfigured, cleaned.count >= 2 else {
            if cleaned.isEmpty {
                controller.cancelNavigationSearch(clearResults: true)
            } else {
                controller.cancelNavigationSearch(clearResults: false)
            }
            return
        }
        searchDebounceTask = Task {
            try? await Task.sleep(nanoseconds: 380_000_000)
            guard !Task.isCancelled else { return }
            controller.searchNavigationSuggestions(cleaned)
        }
    }

    private func triggerExplicitSearch() {
        searchDebounceTask?.cancel()
        let cleaned = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        controller.searchNavigationPlaces(cleaned)
    }

    private func formatMeters(_ meters: Double) -> String {
        if meters < 1000.0 {
            return "\(Int(meters.rounded()))m"
        }
        return String(format: "%.1fkm", meters / 1000.0)
    }
}
#endif
