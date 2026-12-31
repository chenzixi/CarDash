// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

#if os(iOS)
import SwiftUI
import UIKit

/// 设置 → 歌词仪表：QQ 音乐扫码登录、歌曲搜索、内置播放与歌词投屏开关。
struct LyricMusicSettingsView: View {
    @ObservedObject private var music = LyricDashboardCoordinator.shared

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $music.isDashboardEnabled) {
                    lyricSettingLabel(
                        title: "在主题中启用音乐仪表",
                        subtitle: music.isDashboardEnabled
                            ? "当前投屏画面为「音乐仪表」主题（保留速度、档位、电量与续航）"
                            : "开启后投屏切换为深蓝歌词仪表，也可在「主题」列表直接选择「音乐仪表」",
                        icon: "music.note.list",
                        tint: DS.accent
                    )
                }
            } header: {
                Text("音乐仪表")
            } footer: {
                Text("「音乐仪表」已加入主题列表；在主题页选择其他任意主题会自动退出音乐仪表，也可随时在此关闭。")
            }

            Section("QQ 音乐账号") {
                if music.isLoggedIn {
                    HStack(spacing: 12) {
                        Image(systemName: "person.crop.circle.fill")
                            .font(.system(size: 30))
                            .foregroundStyle(DS.green)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(music.nickname.isEmpty ? "已登录 QQ 音乐" : music.nickname)
                                .font(.headline)
                            if !music.uin.isEmpty {
                                Text("QQ \(music.uin)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button("退出登录", role: .destructive) {
                            music.logout()
                        }
                        .font(.footnote.weight(.semibold))
                    }
                    Text("已保存登录会话；播放权限与音质仍取决于当前 QQ 音乐账号及版权。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if music.isQRLoginActive {
                    VStack(spacing: 12) {
                        if let image = music.qrImage {
                            Image(uiImage: image)
                                .interpolation(.none)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 220, height: 220)
                                .padding(10)
                                .background(Color.white)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        } else {
                            ProgressView()
                                .frame(width: 220, height: 220)
                        }
                        Text(music.qrPrompt.isEmpty ? "正在获取二维码…" : music.qrPrompt)
                            .font(.subheadline.weight(.semibold))
                            .multilineTextAlignment(.center)
                        if !music.qrStatus.isEmpty {
                            Text(music.qrStatus)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Text("单台设备可截屏后在 QQ「扫一扫 → 相册」识别二维码。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        HStack(spacing: 12) {
                            Button("重新获取") {
                                music.beginQRLogin()
                            }
                            .buttonStyle(.bordered)
                            Button("取消", role: .cancel) {
                                music.cancelQRLogin()
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                } else {
                    Button {
                        music.beginQRLogin()
                    } label: {
                        HStack {
                            Label("QQ 扫码登录", systemImage: "qrcode")
                            Spacer()
                            if music.isStartingQR {
                                ProgressView()
                            } else {
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                    .disabled(music.isStartingQR)
                    Text("使用 QQ 扫码授权后换取 QQ 音乐会话，用于搜索歌曲、获取播放地址与歌词。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("发现音乐") {
                NavigationLink {
                    LyricMusicRecommendView()
                } label: {
                    lyricSettingLabel(
                        title: "歌曲推荐",
                        subtitle: "直接读取 QQ 音乐热歌、新歌与飙升榜，点击即播并同步歌词",
                        icon: "sparkles",
                        tint: DS.accent
                    )
                }
            }

            Section("搜索并播放") {
                HStack(spacing: 8) {
                    TextField("歌名 / 歌手", text: $music.searchKeyword)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                        .submitLabel(.search)
                        .onSubmit { music.searchSongs() }
                    Button {
                        music.searchSongs()
                    } label: {
                        if music.isSearching {
                            ProgressView()
                        } else {
                            Text("搜索").fontWeight(.semibold)
                        }
                    }
                    .disabled(music.isSearching)
                }

                if music.searchResults.isEmpty, music.isSearching {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在搜索…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                ForEach(music.searchResults) { track in
                    Button {
                        music.play(track, queue: music.searchResults)
                    } label: {
                        HStack(alignment: .center, spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(track.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text([track.artist, track.album].filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Text(LyricDashboardCoordinator.formatDuration(track.durationSec))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.tertiary)
                            Image(systemName: music.currentTrack?.songMID == track.songMID ? "waveform.circle.fill" : "play.circle.fill")
                                .font(.system(size: 22))
                                .foregroundStyle(music.currentTrack?.songMID == track.songMID ? DS.accent : DS.textTertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                if music.hasMoreSearchResults {
                    Button {
                        music.loadMoreSearchResults()
                    } label: {
                        HStack(spacing: 8) {
                            if music.isLoadingMoreSearch {
                                ProgressView()
                                    .controlSize(.small)
                            }
                            Text(music.isLoadingMoreSearch ? "正在加载更多…" : "加载更多搜索结果")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(DS.accent)
                        }
                        .frame(maxWidth: .infinity, alignment: .center)
                    }
                    .disabled(music.isLoadingMoreSearch)
                }
            }

            if let track = music.currentTrack {
                Section("正在播放") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .center, spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.name)
                                    .font(.headline)
                                    .lineLimit(1)
                                Text([track.artist, track.album].filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button {
                                music.togglePlayPause()
                            } label: {
                                Image(systemName: music.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                    .font(.system(size: 34))
                                    .foregroundStyle(DS.accent)
                            }
                            .buttonStyle(.plain)
                        }

                        ProgressView(value: min(max(music.playbackTime, 0), max(music.duration, 0.1)), total: max(music.duration, 0.1))
                            .tint(DS.accent)
                        HStack {
                            Text(LyricDashboardCoordinator.formatTime(music.playbackTime))
                            Spacer()
                            Text(LyricDashboardCoordinator.formatTime(music.duration))
                        }
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)

                        if !music.lyricStatusText.isEmpty {
                            Text(music.lyricStatusText)
                                .font(.caption)
                                .foregroundStyle(music.lyricStatusText == "播放失败" ? DS.red : Color.secondary)
                        } else if let index = currentLineIndex, index < music.lyricLines.count {
                            Text(music.lyricLines[index].text)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(DS.accentText)
                                .lineLimit(2)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            if let error = music.errorMessage, !error.isEmpty {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(DS.red)
                }
            }
        }
        .navigationTitle("歌词仪表")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var currentLineIndex: Int? {
        guard !music.lyricLines.isEmpty else { return nil }
        var found: Int?
        for (index, line) in music.lyricLines.enumerated() {
            if line.time <= music.playbackTime + 0.04 {
                found = index
            } else {
                break
            }
        }
        return found
    }

    private func lyricSettingLabel(title: String, subtitle: String, icon: String, tint: Color) -> some View {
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
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
#endif
