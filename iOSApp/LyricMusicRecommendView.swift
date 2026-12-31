// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

#if os(iOS)
import SwiftUI

/// 设置 → 歌词仪表 → 歌曲推荐：直接读取 QQ 音乐榜单数据的推荐歌曲列表。
struct LyricMusicRecommendView: View {
    @ObservedObject private var music = LyricDashboardCoordinator.shared

    var body: some View {
        List {
            Section {
                Picker("推荐来源", selection: $music.recommendCategory) {
                    ForEach(QQMusicRecommendCategory.allCases) { category in
                        Text(category.title).tag(category)
                    }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("发现音乐")
            } footer: {
                Text("数据来自 QQ 音乐实时榜单，点击歌曲即可播放并同步到歌词仪表。")
            }

            Section {
                if music.isRecommendLoading && music.recommendedTracks.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在获取 QQ 音乐推荐…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                } else if let message = music.recommendErrorMessage, music.recommendedTracks.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Label(message, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(DS.red)
                        Button("重新加载") {
                            music.refreshRecommendations()
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(.vertical, 4)
                } else if music.recommendedTracks.isEmpty {
                    Text("暂无推荐歌曲")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                } else {
                    ForEach(Array(music.recommendedTracks.enumerated()), id: \.element.id) { index, track in
                        Button {
                            music.play(track, queue: music.recommendedTracks)
                        } label: {
                            RecommendTrackRow(
                                rank: music.recommendCategory.showsRank ? index + 1 : nil,
                                track: track,
                                isCurrent: music.currentTrack?.songMID == track.songMID,
                                isPlaying: music.isPlaying
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            } header: {
                HStack(spacing: 8) {
                    Text(music.recommendCategory.subtitle)
                    Spacer()
                    if music.isRecommendLoading && !music.recommendedTracks.isEmpty {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("歌曲推荐")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    music.refreshRecommendations()
                } label: {
                    if music.isRecommendLoading {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .disabled(music.isRecommendLoading)
                .accessibilityLabel("刷新推荐")
            }
        }
        .safeAreaInset(edge: .bottom) {
            nowPlayingBar
        }
        .onAppear {
            music.loadRecommendationsIfNeeded()
        }
    }

    @ViewBuilder
    private var nowPlayingBar: some View {
        if let track = music.currentTrack {
            VStack(spacing: 0) {
                Divider()
                HStack(spacing: 12) {
                    RecommendCover(track: track, size: 42)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.name)
                            .font(.footnote.weight(.semibold))
                            .lineLimit(1)
                        Text(track.artist)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Button {
                        music.togglePlayPause()
                    } label: {
                        Image(systemName: music.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 32))
                            .foregroundStyle(DS.accent)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(music.isPlaying ? "暂停" : "继续播放")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .background(.ultraThinMaterial)
        }
    }
}

private struct RecommendTrackRow: View {
    let rank: Int?
    let track: QQMusicTrack
    let isCurrent: Bool
    let isPlaying: Bool

    var body: some View {
        HStack(spacing: 10) {
            if let rank {
                Text("\(rank)")
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .foregroundStyle(rank <= 3 ? DS.accent : Color.secondary)
                    .frame(width: 24, alignment: .center)
            }
            RecommendCover(track: track, size: 50)
            VStack(alignment: .leading, spacing: 3) {
                Text(track.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isCurrent ? DS.accentText : Color.primary)
                    .lineLimit(1)
                Text(track.artist)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if !track.album.isEmpty {
                    Text(track.album)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            Text(LyricDashboardCoordinator.formatDuration(track.durationSec))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.tertiary)
            Image(systemName: isCurrent ? (isPlaying ? "waveform.circle.fill" : "pause.circle.fill") : "play.circle.fill")
                .font(.system(size: 24))
                .foregroundStyle(isCurrent ? DS.accent : DS.textTertiary)
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }
}

private struct RecommendCover: View {
    let track: QQMusicTrack
    let size: CGFloat

    var body: some View {
        Group {
            if let coverURL = track.coverURL, let url = URL(string: coverURL) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    case .failure:
                        placeholder
                    default:
                        ZStack {
                            placeholder
                            ProgressView().controlSize(.small)
                        }
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: size > 44 ? 12 : 8, style: .continuous))
    }

    private var placeholder: some View {
        ZStack {
            Color.secondary.opacity(0.14)
            Image(systemName: "music.note")
                .font(.system(size: size * 0.32, weight: .semibold))
                .foregroundStyle(.secondary)
        }
    }
}
#endif
