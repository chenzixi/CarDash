// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

#if os(iOS)
import Foundation
import SwiftUI
import UIKit

private enum MusicSection: String, CaseIterable, Identifiable {
    case home
    case search
    case library

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "推荐"
        case .search: return "搜索"
        case .library: return "我的"
        }
    }

    var icon: String {
        switch self {
        case .home: return "sparkles"
        case .search: return "magnifyingglass"
        case .library: return "person"
        }
    }
}

/// 底部「音乐」大模块：独立于歌词仪表，可直接浏览推荐、搜索歌曲并在模块内播放。
struct MusicModuleView: View {
    @ObservedObject private var music = LyricDashboardCoordinator.shared
    @State private var section: MusicSection = .home
    @State private var showNowPlaying = false
    @State private var showLogin = false

    var body: some View {
        NavigationStack {
            ZStack {
                DS.bg.ignoresSafeArea()
                VStack(spacing: 0) {
                    header
                    Group {
                        switch section {
                        case .home:
                            MusicHomeContentView(showLogin: { showLogin = true })
                        case .search:
                            MusicSearchContentView(openNowPlaying: { showNowPlaying = true })
                        case .library:
                            MusicLibraryContentView(showLogin: { showLogin = true })
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                MusicMiniPlayerBar(openNowPlaying: { showNowPlaying = true })
            }
            .toolbar(.hidden, for: .navigationBar)
            .fullScreenCover(isPresented: $showNowPlaying) {
                MusicNowPlayingView()
            }
            .onAppear {
                music.loadRecommendationsIfNeeded()
                music.loadRecommendedPlaylistsIfNeeded()
            }
        }
        .sheet(isPresented: $showLogin) {
            QQMusicLoginSheet()
        }
    }

    private var header: some View {
        VStack(spacing: 10) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("音乐")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .foregroundStyle(DS.textPrimary)
                    Text("QQ 音乐 · 发现好歌")
                        .font(.caption)
                        .foregroundStyle(DS.textSecondary)
                }
                Spacer()
                Button {
                    if music.isLoggedIn {
                        withAnimation(.easeInOut(duration: 0.18)) { section = .library }
                    } else {
                        showLogin = true
                    }
                } label: {
                    HStack(spacing: 6) {
                        if music.isLoggedIn {
                            QQMusicAvatarView(urlString: music.avatarURL, name: music.nickname, size: 22)
                        } else {
                            Image(systemName: "person.crop.circle")
                        }
                        Text(music.isLoggedIn ? (music.nickname.isEmpty ? "已登录" : music.nickname) : "登录")
                            .lineLimit(1)
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(music.isLoggedIn ? DS.accentText : DS.onAccent)
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(music.isLoggedIn ? DS.surfaceHigh : DS.accent, in: Capsule())
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                ForEach(MusicSection.allCases) { item in
                    let selected = section == item
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) { section = item }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: item.icon)
                                .font(.system(size: 12, weight: .semibold))
                            Text(item.title)
                        }
                        .font(.subheadline.weight(selected ? .bold : .medium))
                        .foregroundStyle(selected ? DS.onAccent : DS.textSecondary)
                        .padding(.horizontal, 14)
                        .frame(height: 34)
                        .background {
                            if selected {
                                Capsule().fill(DS.accent)
                            } else {
                                Capsule().fill(DS.surfaceHigh.opacity(0.75))
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                Button {
                    music.refreshMusicHome()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(DS.textSecondary)
                        .frame(width: 34, height: 34)
                        .background(DS.surfaceHigh.opacity(0.75), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("刷新音乐推荐")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(DS.bg)
    }
}

// MARK: - Home

private struct MusicHomeContentView: View {
    @ObservedObject private var music = LyricDashboardCoordinator.shared
    let showLogin: () -> Void
    @State private var showAllSongs = false

    private let collapsedSongCount = 12

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                heroCard
                    .padding(.horizontal, 16)
                playlistsSection
                recommendationsSection
                    .padding(.horizontal, 16)
                Color.clear.frame(height: 8)
            }
            .padding(.top, 4)
            .padding(.bottom, 12)
        }
        .scrollIndicators(.hidden)
        .onChange(of: music.recommendCategory) { _ in
            showAllSongs = false
        }
    }

    private var heroCard: some View {
        ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            DS.accent,
                            Color(red: 0.36, green: 0.25, blue: 0.82),
                            Color(red: 0.08, green: 0.25, blue: 0.52)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Circle()
                .fill(Color.white.opacity(0.10))
                .frame(width: 180, height: 180)
                .offset(x: 250, y: -70)
            Circle()
                .fill(Color.white.opacity(0.08))
                .frame(width: 110, height: 110)
                .offset(x: -30, y: 120)

            VStack(alignment: .leading, spacing: 10) {
                Text("QQ 音乐 · 每日发现")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.white.opacity(0.84))
                Text("把喜欢的歌\n装进车里")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineSpacing(2)
                Text("推荐歌单与实时榜单，点击即可播放并同步歌词")
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.82))
                    .lineLimit(2)
                HStack(spacing: 10) {
                    Button {
                        guard let first = music.recommendedTracks.first else { return }
                        music.play(first, queue: music.recommendedTracks)
                    } label: {
                        Label("播放推荐", systemImage: "play.fill")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(DS.accentText)
                            .padding(.horizontal, 16)
                            .frame(height: 38)
                            .background(Color.white, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(music.recommendedTracks.isEmpty)
                    .opacity(music.recommendedTracks.isEmpty ? 0.6 : 1)

                    if !music.isLoggedIn {
                        Button("扫码登录") {
                            showLogin()
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 38)
                        .background(Color.white.opacity(0.16), in: Capsule())
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 2)
            }
            .padding(20)
        }
        .frame(minHeight: 188)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var playlistsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("推荐歌单")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(DS.textPrimary)
                    Text("来自 QQ 音乐编辑精选")
                        .font(.caption)
                        .foregroundStyle(DS.textSecondary)
                }
                Spacer()
                if music.isPlaylistLoading && !music.recommendedPlaylists.isEmpty {
                    ProgressView().controlSize(.small)
                }
            }
            .padding(.horizontal, 16)

            if music.isPlaylistLoading && music.recommendedPlaylists.isEmpty {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("正在整理歌单…")
                        .font(.subheadline)
                        .foregroundStyle(DS.textSecondary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 18)
            } else if let message = music.playlistErrorMessage, music.recommendedPlaylists.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(DS.red)
                    Button("重新加载歌单") {
                        music.loadRecommendedPlaylists(force: true)
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.horizontal, 16)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(music.recommendedPlaylists) { playlist in
                            NavigationLink {
                                MusicPlaylistDetailView(playlist: playlist)
                            } label: {
                                MusicPlaylistCard(playlist: playlist)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
        }
    }

    private var recommendationsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("歌曲推荐")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(DS.textPrimary)
                    Text(music.recommendCategory.subtitle)
                        .font(.caption)
                        .foregroundStyle(DS.textSecondary)
                }
                Spacer()
                if music.isRecommendLoading && !music.recommendedTracks.isEmpty {
                    ProgressView().controlSize(.small)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(QQMusicRecommendCategory.allCases) { category in
                        let selected = music.recommendCategory == category
                        Button {
                            music.recommendCategory = category
                        } label: {
                            Text(category.title)
                                .font(.footnote.weight(selected ? .bold : .medium))
                                .foregroundStyle(selected ? DS.onAccent : DS.textSecondary)
                                .padding(.horizontal, 14)
                                .frame(height: 32)
                                .background {
                                    if selected {
                                        Capsule().fill(DS.accent)
                                    } else {
                                        Capsule().fill(DS.surfaceHigh.opacity(0.75))
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if music.isRecommendLoading && music.recommendedTracks.isEmpty {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("正在获取 QQ 音乐推荐…")
                        .font(.subheadline)
                        .foregroundStyle(DS.textSecondary)
                }
                .padding(.vertical, 18)
            } else if let message = music.recommendErrorMessage, music.recommendedTracks.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(DS.red)
                    Button("重新加载歌曲") {
                        music.refreshRecommendations()
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.vertical, 8)
            } else if music.recommendedTracks.isEmpty {
                Text("暂无推荐歌曲")
                    .font(.subheadline)
                    .foregroundStyle(DS.textSecondary)
                    .padding(.vertical, 12)
            } else {
                let visibleTracks = showAllSongs ? music.recommendedTracks : Array(music.recommendedTracks.prefix(collapsedSongCount))
                LazyVStack(spacing: 0) {
                    ForEach(Array(visibleTracks.enumerated()), id: \.element.id) { index, track in
                        Button {
                            music.play(track, queue: music.recommendedTracks)
                        } label: {
                            MusicSongRow(
                                index: music.recommendCategory.showsRank ? index + 1 : nil,
                                track: track,
                                isCurrent: music.currentTrack?.songMID == track.songMID,
                                isPlaying: music.isPlaying
                            )
                        }
                        .buttonStyle(.plain)
                        Divider().opacity(0.55)
                    }
                }
                if music.recommendedTracks.count > collapsedSongCount {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { showAllSongs.toggle() }
                    } label: {
                        HStack(spacing: 4) {
                            Text(showAllSongs ? "收起" : "查看全部 \(music.recommendedTracks.count) 首")
                            Image(systemName: showAllSongs ? "chevron.up" : "chevron.down")
                                .font(.caption2.weight(.bold))
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(DS.accentText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

// MARK: - Search

private struct MusicSearchContentView: View {
    @ObservedObject private var music = LyricDashboardCoordinator.shared
    let openNowPlaying: () -> Void
    @FocusState private var searchFocused: Bool

    private let hotTerms = ["周杰伦", "林俊杰", "邓紫棋", "陈奕迅", "薛之谦", "五月天"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                searchBar
                    .padding(.horizontal, 16)

                if music.isSearching {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在搜索 QQ 音乐…")
                            .font(.subheadline)
                            .foregroundStyle(DS.textSecondary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 20)
                } else if music.searchResults.isEmpty {
                    hotSearchSection
                        .padding(.horizontal, 16)
                    if let message = music.errorMessage, !message.isEmpty {
                        Label(message, systemImage: "info.circle")
                            .font(.footnote)
                            .foregroundStyle(DS.textSecondary)
                            .padding(.horizontal, 16)
                    }
                } else {
                    HStack(alignment: .center, spacing: 8) {
                        Text("搜索结果")
                            .font(.headline)
                            .foregroundStyle(DS.textPrimary)
                        Text(music.hasMoreSearchResults ? "已显示 \(music.searchResults.count) 首" : "共 \(music.searchResults.count) 首")
                            .font(.caption)
                            .foregroundStyle(DS.textSecondary)
                        Spacer()
                        Button {
                            guard let first = music.searchResults.first else { return }
                            music.play(first, queue: music.searchResults)
                            openNowPlaying()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 10, weight: .bold))
                                Text("播放全部")
                                    .font(.caption.weight(.semibold))
                            }
                            .foregroundStyle(DS.onAccent)
                            .padding(.horizontal, 10)
                            .frame(height: 30)
                            .background(DS.accent, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("播放全部搜索结果")
                    }
                    .padding(.horizontal, 16)

                    LazyVStack(spacing: 0) {
                        ForEach(Array(music.searchResults.enumerated()), id: \.element.id) { _, track in
                            Button {
                                music.play(track, queue: music.searchResults)
                                openNowPlaying()
                            } label: {
                                MusicSongRow(
                                    index: nil,
                                    track: track,
                                    isCurrent: music.currentTrack?.songMID == track.songMID,
                                    isPlaying: music.isPlaying
                                )
                            }
                            .buttonStyle(.plain)
                            Divider().opacity(0.55)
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
                                    Text(music.isLoadingMoreSearch ? "正在加载更多…" : "加载更多")
                                        .font(.subheadline.weight(.semibold))
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .foregroundStyle(DS.accentText)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(music.isLoadingMoreSearch)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                Color.clear.frame(height: 8)
            }
            .padding(.top, 4)
            .padding(.bottom, 12)
        }
        .scrollIndicators(.hidden)
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(DS.textSecondary)
            TextField("搜索歌曲、歌手", text: $music.searchKeyword)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .submitLabel(.search)
                .focused($searchFocused)
                .onSubmit {
                    searchFocused = false
                    music.searchSongs()
                }
            if !music.searchKeyword.isEmpty {
                Button {
                    music.searchKeyword = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(DS.textTertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清空搜索")
            }
            Button {
                searchFocused = false
                music.searchSongs()
            } label: {
                if music.isSearching {
                    ProgressView()
                } else {
                    Text("搜索")
                        .fontWeight(.semibold)
                }
            }
            .disabled(music.isSearching)
        }
        .padding(.horizontal, 12)
        .frame(height: 46)
        .background(DS.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var hotSearchSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("热门搜索")
                .font(.headline)
                .foregroundStyle(DS.textPrimary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], alignment: .leading, spacing: 8) {
                ForEach(hotTerms, id: \.self) { term in
                    Button {
                        music.searchKeyword = term
                        searchFocused = false
                        music.searchSongs()
                    } label: {
                        Text(term)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(DS.textPrimary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 34)
                            .background(DS.surfaceHigh.opacity(0.8), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack(spacing: 8) {
                Image(systemName: "music.note")
                    .foregroundStyle(DS.accentText)
                Text("搜索结果直接来自 QQ 音乐，点击即可播放并加入播放队列。")
                    .font(.caption)
                    .foregroundStyle(DS.textSecondary)
            }
            .padding(.top, 4)
        }
    }
}

// MARK: - Library

private struct MusicLibraryContentView: View {
    @ObservedObject private var music = LyricDashboardCoordinator.shared
    let showLogin: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                accountCard
                queueSection
                moreSection
                Color.clear.frame(height: 8)
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 12)
        }
        .scrollIndicators(.hidden)
    }

    private var accountCard: some View {
        HStack(spacing: 14) {
            QQMusicAvatarView(
                urlString: music.isLoggedIn ? music.avatarURL : "",
                name: music.isLoggedIn ? music.nickname : "",
                size: 54
            )

            VStack(alignment: .leading, spacing: 3) {
                Text(music.isLoggedIn ? (music.nickname.isEmpty ? "QQ 音乐用户" : music.nickname) : "未登录 QQ 音乐")
                    .font(.headline)
                    .foregroundStyle(DS.textPrimary)
                    .lineLimit(1)
                Text(music.isLoggedIn
                     ? (music.uin.isEmpty ? "已连接 QQ 音乐" : "QQ \(music.uin)")
                     : "扫码登录后可播放歌曲、获取歌词")
                    .font(.caption)
                    .foregroundStyle(DS.textSecondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            if music.isLoggedIn {
                Button("退出") {
                    music.logout()
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(DS.red)
                .buttonStyle(.plain)
            } else {
                Button("扫码登录") {
                    showLogin()
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(DS.onAccent)
                .padding(.horizontal, 12)
                .frame(height: 34)
                .background(DS.accent, in: Capsule())
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(DS.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var queueSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("播放队列")
                    .font(.headline)
                    .foregroundStyle(DS.textPrimary)
                Spacer()
                if !music.playQueue.isEmpty {
                    Text("\(min(music.playQueueIndex + 1, music.playQueue.count)) / \(music.playQueue.count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(DS.textSecondary)
                }
            }
            if music.playQueue.isEmpty {
                Text("从推荐或搜索中选一首歌，播放队列会出现在这里。")
                    .font(.footnote)
                    .foregroundStyle(DS.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(DS.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(music.playQueue.enumerated()), id: \.offset) { index, track in
                        Button {
                            music.play(track, queue: music.playQueue)
                        } label: {
                            MusicSongRow(
                                index: index + 1,
                                track: track,
                                isCurrent: music.currentTrack?.songMID == track.songMID,
                                isPlaying: music.isPlaying
                            )
                        }
                        .buttonStyle(.plain)
                        if index < music.playQueue.count - 1 {
                            Divider().opacity(0.55)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .background(DS.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    private var moreSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("更多")
                .font(.headline)
                .foregroundStyle(DS.textPrimary)
            NavigationLink {
                LyricMusicSettingsView()
                    .toolbar(.visible, for: .navigationBar)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "music.note.list")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(DS.accentText)
                        .frame(width: 36, height: 36)
                        .background(DS.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("歌词仪表设置")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DS.textPrimary)
                        Text("投屏歌词主题、QQ 扫码登录与搜索播放")
                            .font(.caption)
                            .foregroundStyle(DS.textSecondary)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 6)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(DS.textTertiary)
                }
                .padding(14)
                .background(DS.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - Playlist detail

private struct MusicPlaylistDetailView: View {
    let playlist: QQMusicPlaylist
    @ObservedObject private var music = LyricDashboardCoordinator.shared
    @State private var tracks: [QQMusicTrack] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if isLoading {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在读取歌单…")
                            .font(.subheadline)
                            .foregroundStyle(DS.textSecondary)
                    }
                    .padding(.vertical, 20)
                } else if let message = errorMessage {
                    VStack(alignment: .leading, spacing: 10) {
                        Label(message, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(DS.red)
                        Button("重新加载") {
                            Task { await loadTracks() }
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(.vertical, 12)
                } else if tracks.isEmpty {
                    Text("歌单暂无歌曲")
                        .font(.subheadline)
                        .foregroundStyle(DS.textSecondary)
                        .padding(.vertical, 20)
                } else {
                    Button {
                        guard let first = tracks.first else { return }
                        music.play(first, queue: tracks)
                    } label: {
                        Label("播放全部", systemImage: "play.fill")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(DS.onAccent)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(DS.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    LazyVStack(spacing: 0) {
                        ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                            Button {
                                music.play(track, queue: tracks)
                            } label: {
                                MusicSongRow(
                                    index: index + 1,
                                    track: track,
                                    isCurrent: music.currentTrack?.songMID == track.songMID,
                                    isPlaying: music.isPlaying
                                )
                            }
                            .buttonStyle(.plain)
                            Divider().opacity(0.55)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(DS.bg.ignoresSafeArea())
        .navigationTitle(playlist.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task(id: playlist.id) {
            await loadTracks()
        }
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: 14) {
            MusicArtworkView(urlString: playlist.coverURL, size: 132, cornerRadius: 18)
            VStack(alignment: .leading, spacing: 6) {
                Text(playlist.title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(DS.textPrimary)
                    .lineLimit(3)
                if !playlist.creator.isEmpty {
                    Text(playlist.creator)
                        .font(.caption)
                        .foregroundStyle(DS.textSecondary)
                        .lineLimit(1)
                }
                HStack(spacing: 10) {
                    if playlist.trackCount > 0 {
                        Label("\(playlist.trackCount) 首", systemImage: "music.note")
                    }
                    if playlist.playCount > 0 {
                        Label(Self.formatPlayCount(playlist.playCount), systemImage: "headphones")
                    }
                }
                .font(.caption2)
                .foregroundStyle(DS.textTertiary)
            }
            Spacer(minLength: 0)
        }
    }

    @MainActor
    private func loadTracks() async {
        isLoading = true
        errorMessage = nil
        do {
            tracks = try await music.playlistTracks(for: playlist)
            isLoading = false
        } catch {
            tracks = []
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            isLoading = false
        }
    }

    private static func formatPlayCount(_ count: Int64) -> String {
        if count >= 100_000_000 {
            return String(format: "%.1f亿", Double(count) / 100_000_000)
        }
        if count >= 10_000 {
            return String(format: "%.1f万", Double(count) / 10_000)
        }
        return "\(count)"
    }
}

// MARK: - Mini player

private struct MusicMiniPlayerBar: View {
    @ObservedObject private var music = LyricDashboardCoordinator.shared
    let openNowPlaying: () -> Void

    var body: some View {
        if let track = music.currentTrack {
            HStack(spacing: 10) {
                Button(action: openNowPlaying) {
                    HStack(spacing: 10) {
                        MusicArtworkView(urlString: track.coverURL, size: 44, cornerRadius: 10)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.name)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(DS.textPrimary)
                                .lineLimit(1)
                            Text(music.lyricStatusText == "正在获取播放地址…"
                                 ? "正在加载…"
                                 : [track.artist, track.album].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption2)
                                .foregroundStyle(DS.textSecondary)
                                .lineLimit(1)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer(minLength: 4)

                Button {
                    music.playPrevious()
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(DS.textPrimary)
                        .frame(width: 34, height: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("上一首")

                Button {
                    music.togglePlayPause()
                } label: {
                    Image(systemName: music.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(DS.textPrimary)
                        .frame(width: 38, height: 42)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(music.isPlaying ? "暂停" : "播放")

                Button {
                    music.playNext()
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(DS.textPrimary.opacity(music.canPlayNext ? 1.0 : 0.32))
                        .frame(width: 34, height: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!music.canPlayNext)
                .accessibilityLabel("下一首")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .adaptiveGlassSurface(
                Capsule(style: .continuous),
                accent: DS.accent,
                depth: 0.95,
                interactive: true
            )
            .padding(.horizontal, 14)
            .padding(.top, 6)
            .padding(.bottom, 8)
        }
    }
}

// MARK: - Now Playing

private struct MusicNowPlayingView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var music = LyricDashboardCoordinator.shared

    private var activeLineIndex: Int {
        guard !music.lyricLines.isEmpty else { return -1 }
        var found = -1
        for (index, line) in music.lyricLines.enumerated() {
            if line.time <= music.playbackTime + 0.04 {
                found = index
            } else {
                break
            }
        }
        return found
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.12, green: 0.11, blue: 0.28),
                    Color(red: 0.05, green: 0.07, blue: 0.13)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                if let track = music.currentTrack {
                    ScrollView {
                        VStack(spacing: 16) {
                            MusicArtworkView(urlString: track.coverURL, size: 260, cornerRadius: 24)
                                .shadow(color: Color.black.opacity(0.38), radius: 24, x: 0, y: 14)
                                .padding(.top, 6)

                            VStack(spacing: 4) {
                                Text(track.name)
                                    .font(.title2.weight(.bold))
                                    .foregroundStyle(.white)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(2)
                                Text(track.artist)
                                    .font(.subheadline)
                                    .foregroundStyle(Color.white.opacity(0.75))
                                    .lineLimit(1)
                                if !track.album.isEmpty {
                                    Text(track.album)
                                        .font(.caption)
                                        .foregroundStyle(Color.white.opacity(0.5))
                                        .lineLimit(1)
                                }
                            }

                            VStack(spacing: 4) {
                                Slider(
                                    value: Binding(
                                        get: { min(max(music.playbackTime, 0), max(music.duration, 0.1)) },
                                        set: { music.seek(to: $0) }
                                    ),
                                    in: 0...max(music.duration, 0.1)
                                )
                                .tint(.white)
                                HStack {
                                    Text(LyricDashboardCoordinator.formatTime(music.playbackTime))
                                    Spacer()
                                    Text(LyricDashboardCoordinator.formatTime(max(music.duration, 0)))
                                }
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(Color.white.opacity(0.6))
                            }

                            controls

                            lyricsView
                        }
                        .padding(.horizontal, 24)
                        .padding(.bottom, 24)
                    }
                    .scrollIndicators(.hidden)
                } else {
                    Spacer()
                    Text("还没有正在播放的歌曲")
                        .font(.subheadline)
                        .foregroundStyle(Color.white.opacity(0.65))
                    Spacer()
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var topBar: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Color.white.opacity(0.12), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭正在播放")

            Spacer()
            VStack(spacing: 1) {
                Text("正在播放")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.white.opacity(0.72))
                if !music.playQueue.isEmpty {
                    Text("\(min(music.playQueueIndex + 1, music.playQueue.count)) / \(music.playQueue.count)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.45))
                }
            }
            Spacer()
            Color.clear.frame(width: 36, height: 36)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    private var controls: some View {
        HStack(spacing: 18) {
            Button {
                music.toggleShuffle()
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(music.isShuffleEnabled ? Color(red: 0.55, green: 0.82, blue: 1.0) : Color.white.opacity(0.45))
                    .frame(width: 42, height: 46)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("随机播放")
            .accessibilityValue(music.isShuffleEnabled ? "已开启" : "已关闭")

            Button {
                music.playPrevious()
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(Color.white.opacity(0.9))
                    .frame(width: 46, height: 46)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("上一首")

            Button {
                music.togglePlayPause()
            } label: {
                Image(systemName: music.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 25, weight: .bold))
                    .foregroundStyle(Color.black)
                    .frame(width: 64, height: 64)
                    .background(Color.white, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(music.isPlaying ? "暂停" : "播放")

            Button {
                music.playNext()
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(Color.white.opacity(music.canPlayNext ? 0.9 : 0.3))
                    .frame(width: 46, height: 46)
            }
            .buttonStyle(.plain)
            .disabled(!music.canPlayNext)
            .accessibilityLabel("下一首")

            Button {
                music.cycleRepeatMode()
            } label: {
                Image(systemName: music.repeatMode == .one ? "repeat.1" : "repeat")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(music.repeatMode == .off ? Color.white.opacity(0.45) : Color(red: 0.55, green: 0.82, blue: 1.0))
                    .frame(width: 42, height: 46)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("循环模式")
            .accessibilityValue(music.repeatMode.title)
        }
        .padding(.top, 2)
        .overlay(alignment: .bottom) {
            if music.repeatMode != .off {
                Text(music.repeatMode.title)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Color(red: 0.55, green: 0.82, blue: 1.0).opacity(0.9))
                    .offset(y: 11)
            }
        }
        .padding(.bottom, music.repeatMode == .off ? 0 : 10)
    }

    @ViewBuilder
    private var lyricsView: some View {
        if music.lyricLines.isEmpty {
            VStack(spacing: 8) {
                if music.lyricStatusText == "正在获取播放地址…" {
                    ProgressView().tint(.white)
                }
                Text(music.lyricStatusText.isEmpty ? "暂无歌词" : music.lyricStatusText)
                    .font(.footnote)
                    .foregroundStyle(Color.white.opacity(0.6))
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 14) {
                        ForEach(Array(music.lyricLines.enumerated()), id: \.offset) { index, line in
                            let active = index == activeLineIndex
                            Button {
                                music.seek(to: line.time)
                            } label: {
                                Text(line.text.isEmpty ? " " : line.text)
                                    .font(.system(size: active ? 20 : 15, weight: active ? .bold : .medium))
                                    .foregroundStyle(Color.white.opacity(active ? 1.0 : 0.45))
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 2)
                            }
                            .buttonStyle(.plain)
                            .id(index)
                        }
                    }
                    .padding(.vertical, 10)
                }
                .frame(maxHeight: 280)
                .onChange(of: activeLineIndex) { newIndex in
                    guard newIndex >= 0 else { return }
                    withAnimation(.easeInOut(duration: 0.25)) {
                        proxy.scrollTo(newIndex, anchor: .center)
                    }
                }
                .onAppear {
                    if activeLineIndex >= 0 {
                        proxy.scrollTo(activeLineIndex, anchor: .center)
                    }
                }
            }
        }
    }
}

// MARK: - Login sheet

private struct QQMusicLoginSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var music = LyricDashboardCoordinator.shared

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if music.isLoggedIn {
                        loggedInContent
                    } else if music.isQRLoginActive {
                        qrLoginContent
                    } else {
                        startContent
                    }
                } header: {
                    Text("QQ 音乐账号")
                } footer: {
                    Text("扫码授权用于换取 QQ 音乐播放会话；登录后即可在音乐模块中听歌与同步歌词。")
                }
            }
            .navigationTitle("QQ 音乐登录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        music.cancelQRLogin()
                        dismiss()
                    }
                }
            }
        }
        .onAppear {
            if !music.isLoggedIn && !music.isQRLoginActive && !music.isStartingQR {
                music.beginQRLogin()
            }
        }
        .onChange(of: music.isLoggedIn) { loggedIn in
            if loggedIn {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    dismiss()
                }
            }
        }
    }

    private var loggedInContent: some View {
        HStack(spacing: 12) {
            QQMusicAvatarView(urlString: music.avatarURL, name: music.nickname, size: 44)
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
            Button("完成") {
                dismiss()
            }
            .font(.footnote.weight(.semibold))
        }
    }

    private var qrLoginContent: some View {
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
            Text("用手机 QQ 扫一扫，或截屏后在 QQ「扫一扫 → 相册」中识别。")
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
    }

    private var startContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                music.beginQRLogin()
            } label: {
                HStack {
                    Label("获取 QQ 登录二维码", systemImage: "qrcode")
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
            Text("使用 QQ 扫码并确认登录，授权完成后会自动返回音乐模块。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Shared song views

private struct MusicSongRow: View {
    let index: Int?
    let track: QQMusicTrack
    let isCurrent: Bool
    let isPlaying: Bool

    var body: some View {
        HStack(spacing: 10) {
            if let index {
                Text("\(index)")
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .foregroundStyle(index <= 3 ? DS.accentText : DS.textTertiary)
                    .frame(width: 24, alignment: .center)
            }
            MusicArtworkView(urlString: track.coverURL, size: 50, cornerRadius: 10)
            VStack(alignment: .leading, spacing: 3) {
                Text(track.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isCurrent ? DS.accentText : DS.textPrimary)
                    .lineLimit(1)
                Text(track.artist)
                    .font(.caption)
                    .foregroundStyle(DS.textSecondary)
                    .lineLimit(1)
                if !track.album.isEmpty {
                    Text(track.album)
                        .font(.caption2)
                        .foregroundStyle(DS.textTertiary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            Text(LyricDashboardCoordinator.formatDuration(track.durationSec))
                .font(.caption.monospacedDigit())
                .foregroundStyle(DS.textTertiary)
            Image(systemName: isCurrent ? (isPlaying ? "waveform.circle.fill" : "pause.circle.fill") : "play.circle.fill")
                .font(.system(size: 24))
                .foregroundStyle(isCurrent ? DS.accent : DS.textTertiary)
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
    }
}

private struct MusicPlaylistCard: View {
    let playlist: QQMusicPlaylist

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ZStack(alignment: .bottomLeading) {
                MusicArtworkView(urlString: playlist.coverURL, size: 142, cornerRadius: 16)
                LinearGradient(
                    colors: [Color.clear, Color.black.opacity(0.55)],
                    startPoint: .center,
                    endPoint: .bottom
                )
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                HStack(spacing: 4) {
                    Image(systemName: "headphones")
                    Text(Self.formatPlayCount(playlist.playCount))
                }
                .font(.caption2.weight(.medium).monospacedDigit())
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
            }
            .frame(width: 142, height: 142)

            Text(playlist.title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(DS.textPrimary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(width: 142, alignment: .leading)
            if !playlist.creator.isEmpty {
                Text(playlist.creator)
                    .font(.caption2)
                    .foregroundStyle(DS.textSecondary)
                    .lineLimit(1)
                    .frame(width: 142, alignment: .leading)
            }
        }
        .frame(width: 142, alignment: .leading)
    }

    private static func formatPlayCount(_ count: Int64) -> String {
        if count >= 100_000_000 {
            return String(format: "%.1f亿", Double(count) / 100_000_000)
        }
        if count >= 10_000 {
            return String(format: "%.1f万", Double(count) / 10_000)
        }
        return "\(count)"
    }
}

private struct QQMusicAvatarView: View {
    let urlString: String
    let name: String
    let size: CGFloat

    var body: some View {
        Group {
            if let url = URL(string: urlString), !urlString.isEmpty {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        fallback
                    }
                }
            } else {
                fallback
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
    }

    @ViewBuilder
    private var fallback: some View {
        ZStack {
            LinearGradient(
                colors: [DS.accent, DS.purple],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if let first = name.trimmingCharacters(in: .whitespacesAndNewlines).first {
                Text(String(first))
                    .font(.system(size: size * 0.4, weight: .bold))
                    .foregroundStyle(.white)
            } else {
                Image(systemName: "person.fill")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
    }
}

private struct MusicArtworkView: View {
    let urlString: String?
    let size: CGFloat
    let cornerRadius: CGFloat

    var body: some View {
        Group {
            if let urlString, let url = URL(string: urlString) {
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
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(
                colors: [DS.accent.opacity(0.28), DS.purple.opacity(0.22)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: "music.note")
                .font(.system(size: size * 0.32, weight: .semibold))
                .foregroundStyle(DS.textSecondary)
        }
    }
}
#endif
