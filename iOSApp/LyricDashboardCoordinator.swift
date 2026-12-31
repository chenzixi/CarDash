// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

#if os(iOS)
import AVFoundation
import Combine
import Foundation
import MediaPlayer
import SwiftUI
import UIKit

enum MusicRepeatMode: String {
    case off
    case all
    case one

    var title: String {
        switch self {
        case .off: return "顺序播放"
        case .all: return "列表循环"
        case .one: return "单曲循环"
        }
    }

    var next: MusicRepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }
}

/// 歌词仪表与 QQ 音乐播放的 App 层状态中心。
/// 负责：扫码登录会话、搜索、取流播放、歌词同步，以及把只读状态写入投屏渲染器的线程安全状态盒。
@MainActor
final class LyricDashboardCoordinator: ObservableObject {
    static let shared = LyricDashboardCoordinator()

    private static let enabledKey = "nd_lyric_dashboard_enabled"
    private static let audioHeaders = [
        "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:80.0) Gecko/20100101 Firefox/80.0",
        "Referer": "https://y.qq.com/"
    ]

    @Published var isDashboardEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isDashboardEnabled, forKey: Self.enabledKey)
            publishRendererState()
        }
    }
    @Published var isShuffleEnabled: Bool = UserDefaults.standard.bool(forKey: "nd_music_shuffle") {
        didSet {
            UserDefaults.standard.set(isShuffleEnabled, forKey: "nd_music_shuffle")
        }
    }
    @Published var repeatMode: MusicRepeatMode = MusicRepeatMode(
        rawValue: UserDefaults.standard.string(forKey: "nd_music_repeat_mode") ?? ""
    ) ?? .off {
        didSet {
            UserDefaults.standard.set(repeatMode.rawValue, forKey: "nd_music_repeat_mode")
        }
    }
    @Published var searchKeyword: String = ""
    @Published var recommendCategory: QQMusicRecommendCategory = .forYou {
        didSet {
            guard oldValue != recommendCategory else { return }
            loadRecommendations(category: recommendCategory)
        }
    }
    @Published private(set) var recommendedTracks: [QQMusicTrack] = []
    @Published private(set) var isRecommendLoading: Bool = false
    @Published private(set) var recommendErrorMessage: String?
    @Published private(set) var recommendedPlaylists: [QQMusicPlaylist] = []
    @Published private(set) var isPlaylistLoading: Bool = false
    @Published private(set) var playlistErrorMessage: String?
    @Published private(set) var isLoggedIn: Bool = false
    @Published private(set) var nickname: String = ""
    @Published private(set) var uin: String = ""
    @Published private(set) var avatarURL: String = ""
    @Published private(set) var qrImage: UIImage?
    @Published private(set) var qrPrompt: String = ""
    @Published private(set) var qrStatus: String = ""
    @Published private(set) var isStartingQR: Bool = false
    @Published private(set) var isQRLoginActive: Bool = false
    @Published private(set) var searchResults: [QQMusicTrack] = []
    @Published private(set) var isSearching: Bool = false
    @Published private(set) var isLoadingMoreSearch: Bool = false
    @Published private(set) var hasMoreSearchResults: Bool = false
    @Published private(set) var currentTrack: QQMusicTrack?
    @Published private(set) var playQueue: [QQMusicTrack] = []
    @Published private(set) var playQueueIndex: Int = 0
    @Published private(set) var lyricLines: [LyricLine] = []
    @Published private(set) var lyricStatusText: String = ""
    @Published private(set) var isPlaying: Bool = false
    @Published private(set) var playbackTime: Double = 0
    @Published private(set) var duration: Double = 0
    @Published var errorMessage: String?

    private let service = QQMusicService()
    private var player: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var itemStatusObservation: NSKeyValueObservation?
    private var playbackStatusObservation: NSKeyValueObservation?
    private var playbackAnchorUptime: Double = ProcessInfo.processInfo.systemUptime
    private var timelineRate: Double = 0
    private var nowPlayingArtwork: UIImage?
    private var nowPlayingArtworkURL: String?
    private var nowPlayingArtworkTask: Task<Void, Never>?
    private var lastNowPlayingElapsedSync: Double = -1
    private var candidateURLs: [URL] = []
    private var candidateIndex: Int = 0
    private var qrTask: Task<Void, Never>?
    private var qrKey: String?
    private var loadTask: Task<Void, Never>?
    private var recommendTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?
    private var activeSearchKeyword: String = ""
    private var searchPage: Int = 0
    private let searchPageSize = 30
    private var recommendCache: [QQMusicRecommendCategory: [QQMusicTrack]] = [:]
    private var playlistTask: Task<Void, Never>?
    private var profileTask: Task<Void, Never>?
    private var shufflePool: [Int] = []
    private var shuffleHistory: [Int] = []

    private init() {
        self.isDashboardEnabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        configureRemoteCommands()
        publishRendererState()
        Task { [weak self] in
            guard let self else { return }
            let summary = await self.service.sessionSummary()
            self.isLoggedIn = summary.isLoggedIn
            self.nickname = summary.nickname
            self.uin = summary.uin
            self.avatarURL = summary.avatarURL
            if summary.isLoggedIn {
                self.refreshAccountProfile()
            }
        }
    }

    private func refreshAccountProfile() {
        profileTask?.cancel()
        profileTask = Task { [weak self] in
            guard let self else { return }
            let summary = await self.service.loadSessionSummary()
            guard !Task.isCancelled, self.isLoggedIn, summary.isLoggedIn else { return }
            if !summary.nickname.isEmpty {
                self.nickname = summary.nickname
            }
            if !summary.avatarURL.isEmpty {
                self.avatarURL = summary.avatarURL
            }
        }
    }

    // MARK: - Account

    func beginQRLogin() {
        qrTask?.cancel()
        qrTask = nil
        if let old = qrKey {
            Task { await service.cancelQRLogin(key: old) }
        }
        qrKey = nil
        isStartingQR = true
        isQRLoginActive = true
        qrImage = nil
        qrPrompt = ""
        qrStatus = "正在获取二维码…"
        errorMessage = nil

        Task { [weak self] in
            guard let self else { return }
            do {
                let qr = try await self.service.startQRLogin()
                guard self.isQRLoginActive else {
                    await self.service.cancelQRLogin(key: qr.key)
                    return
                }
                self.qrKey = qr.key
                self.qrImage = UIImage(data: qr.imageData)
                self.qrPrompt = qr.prompt
                self.qrStatus = "等待扫码"
                self.isStartingQR = false
                self.startQRPolling(key: qr.key)
            } catch {
                self.isStartingQR = false
                self.isQRLoginActive = false
                self.qrStatus = ""
                self.errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    private func startQRPolling(key: String) {
        qrTask?.cancel()
        qrTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled && self.isQRLoginActive {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if Task.isCancelled { return }
                let result = await self.service.pollQRLogin(key: key)
                if Task.isCancelled { return }
                switch result {
                case .waiting:
                    if self.qrStatus.isEmpty { self.qrStatus = "等待扫码" }
                case .scanned:
                    self.qrStatus = "已扫码，请在 QQ 中确认登录"
                case .confirmed(let nickname, let uin, let avatarURL):
                    self.isLoggedIn = true
                    self.nickname = nickname
                    self.uin = uin
                    self.avatarURL = avatarURL
                    self.refreshAccountProfile()
                    self.isQRLoginActive = false
                    self.isStartingQR = false
                    self.qrImage = nil
                    self.qrPrompt = ""
                    self.qrStatus = ""
                    self.qrKey = nil
                    self.errorMessage = nil
                    return
                case .expired:
                    self.qrStatus = "二维码已过期，请重新获取"
                    self.isQRLoginActive = false
                    self.isStartingQR = false
                    self.qrImage = nil
                    self.qrKey = nil
                    return
                case .error(let message):
                    self.qrStatus = ""
                    self.errorMessage = message
                    self.isQRLoginActive = false
                    self.isStartingQR = false
                    self.qrImage = nil
                    self.qrKey = nil
                    return
                }
            }
        }
    }

    func cancelQRLogin() {
        qrTask?.cancel()
        qrTask = nil
        if let key = qrKey {
            Task { await service.cancelQRLogin(key: key) }
        }
        qrKey = nil
        isQRLoginActive = false
        isStartingQR = false
        qrImage = nil
        qrPrompt = ""
        qrStatus = ""
    }

    func logout() {
        cancelQRLogin()
        profileTask?.cancel()
        loadTask?.cancel()
        stopPlayback()
        currentTrack = nil
        lyricLines = []
        lyricStatusText = ""
        searchResults = []
        playQueue = []
        playQueueIndex = 0
        playbackTime = 0
        duration = 0
        isLoggedIn = false
        nickname = ""
        uin = ""
        avatarURL = ""
        errorMessage = nil
        clearNowPlayingMetadata()
        Task { await service.logout() }
        publishRendererState()
    }

    // MARK: - Search & Playback

    func loadRecommendationsIfNeeded() {
        if recommendedTracks.isEmpty || recommendCache[recommendCategory] == nil {
            loadRecommendations(category: recommendCategory)
        }
    }

    func refreshRecommendations() {
        loadRecommendations(category: recommendCategory, force: true)
    }

    func loadRecommendedPlaylistsIfNeeded() {
        guard recommendedPlaylists.isEmpty, !isPlaylistLoading else { return }
        loadRecommendedPlaylists()
    }

    func loadRecommendedPlaylists(force: Bool = false) {
        if !force, !recommendedPlaylists.isEmpty { return }
        playlistTask?.cancel()
        isPlaylistLoading = true
        playlistErrorMessage = nil
        playlistTask = Task { [weak self] in
            guard let self else { return }
            do {
                let playlists = try await self.service.fetchRecommendedPlaylists(limit: 12)
                guard !Task.isCancelled else { return }
                self.recommendedPlaylists = playlists
                self.isPlaylistLoading = false
                if playlists.isEmpty {
                    self.playlistErrorMessage = "暂时没有获取到推荐歌单"
                }
            } catch {
                guard !Task.isCancelled else { return }
                self.recommendedPlaylists = []
                self.playlistErrorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                self.isPlaylistLoading = false
            }
        }
    }

    func refreshMusicHome() {
        loadRecommendations(category: recommendCategory, force: true)
        loadRecommendedPlaylists(force: true)
    }

    func playlistTracks(for playlist: QQMusicPlaylist) async throws -> [QQMusicTrack] {
        try await service.fetchPlaylistTracks(id: playlist.id, limit: 120)
    }

    func loadRecommendations(category: QQMusicRecommendCategory, force: Bool = false) {
        if !force, let cached = recommendCache[category], !cached.isEmpty {
            if recommendCategory == category {
                recommendedTracks = cached
                recommendErrorMessage = nil
                isRecommendLoading = false
            }
            return
        }
        recommendTask?.cancel()
        isRecommendLoading = true
        recommendErrorMessage = nil
        if recommendCategory == category, recommendCache[category] == nil {
            recommendedTracks = []
        }
        recommendTask = Task { [weak self] in
            guard let self else { return }
            do {
                let tracks = try await self.service.fetchRecommendedSongs(category: category, limit: 30)
                guard !Task.isCancelled else { return }
                self.recommendCache[category] = tracks
                guard self.recommendCategory == category else { return }
                self.recommendedTracks = tracks
                self.isRecommendLoading = false
                self.recommendErrorMessage = nil
            } catch {
                guard !Task.isCancelled, self.recommendCategory == category else { return }
                self.recommendedTracks = []
                self.recommendErrorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                self.isRecommendLoading = false
            }
        }
    }

    func searchSongs() {
        let keyword = searchKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
        searchTask?.cancel()
        searchTask = nil
        isLoadingMoreSearch = false
        if keyword.isEmpty {
            activeSearchKeyword = ""
            searchResults = []
            hasMoreSearchResults = false
            searchPage = 0
            isSearching = false
            errorMessage = "请输入歌名或歌手"
            return
        }
        activeSearchKeyword = keyword
        searchPage = 0
        hasMoreSearchResults = false
        searchResults = []
        isSearching = true
        errorMessage = nil
        searchTask = Task { [weak self] in
            await self?.loadSearchPage(page: 1, append: false)
        }
    }

    func loadMoreSearchResults() {
        guard !isSearching, !isLoadingMoreSearch, hasMoreSearchResults, !activeSearchKeyword.isEmpty else { return }
        isLoadingMoreSearch = true
        let nextPage = searchPage + 1
        searchTask = Task { [weak self] in
            await self?.loadSearchPage(page: nextPage, append: true)
        }
    }

    private func loadSearchPage(page: Int, append: Bool) async {
        let keyword = activeSearchKeyword
        guard !keyword.isEmpty else { return }
        do {
            let results = try await service.searchSongs(keyword: keyword, limit: searchPageSize, page: page)
            guard !Task.isCancelled else { return }
            searchPage = page
            if append {
                var seen = Set(searchResults.map(\.songMID))
                for track in results where seen.insert(track.songMID).inserted {
                    searchResults.append(track)
                }
            } else {
                var seen = Set<String>()
                searchResults = results.filter { seen.insert($0.songMID).inserted }
            }
            hasMoreSearchResults = results.count >= searchPageSize
            isSearching = false
            isLoadingMoreSearch = false
            if searchResults.isEmpty, !append {
                errorMessage = "没有搜索到相关歌曲"
            }
        } catch {
            guard !Task.isCancelled else { return }
            isSearching = false
            isLoadingMoreSearch = false
            if !append {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    var canPlayNext: Bool {
        guard !playQueue.isEmpty else { return false }
        if isShuffleEnabled {
            if !shufflePool.isEmpty { return true }
            return repeatMode == .all
        }
        if playQueueIndex + 1 < playQueue.count { return true }
        return repeatMode == .all
    }

    var canPlayPrevious: Bool {
        if isShuffleEnabled, !shuffleHistory.isEmpty { return true }
        return playQueueIndex > 0
    }

    func toggleShuffle() {
        isShuffleEnabled.toggle()
        shuffleHistory = []
        if isShuffleEnabled {
            shufflePool = playQueue.indices.filter { $0 != playQueueIndex }.shuffled()
        } else {
            shufflePool = []
        }
    }

    func cycleRepeatMode() {
        repeatMode = repeatMode.next
    }

    func play(_ track: QQMusicTrack, queue: [QQMusicTrack]? = nil) {
        if let queue, !queue.isEmpty {
            playQueue = queue
            playQueueIndex = queue.firstIndex(where: { $0.songMID == track.songMID }) ?? 0
        } else {
            playQueue = [track]
            playQueueIndex = 0
        }
        shuffleHistory = []
        shufflePool = isShuffleEnabled ? playQueue.indices.filter { $0 != playQueueIndex }.shuffled() : []
        loadAndPlay(track)
    }

    func playNext() {
        guard !playQueue.isEmpty else { return }
        if isShuffleEnabled {
            if shufflePool.isEmpty {
                guard repeatMode == .all else { return }
                shufflePool = playQueue.indices.filter { $0 != playQueueIndex }.shuffled()
                if shufflePool.isEmpty { shufflePool = [playQueueIndex] }
            }
            guard let nextIndex = shufflePool.popLast(), playQueue.indices.contains(nextIndex) else { return }
            if playQueue.indices.contains(playQueueIndex) {
                shuffleHistory.append(playQueueIndex)
            }
            playQueueIndex = nextIndex
            loadAndPlay(playQueue[nextIndex])
            return
        }
        if playQueueIndex + 1 < playQueue.count {
            playQueueIndex += 1
        } else if repeatMode == .all {
            playQueueIndex = 0
        } else {
            return
        }
        loadAndPlay(playQueue[playQueueIndex])
    }

    func playPrevious() {
        if playbackTime > 3.0, currentTrack != nil {
            seek(to: 0)
            return
        }
        if isShuffleEnabled, let previousIndex = shuffleHistory.popLast(), playQueue.indices.contains(previousIndex) {
            if playQueue.indices.contains(playQueueIndex) {
                shufflePool.append(playQueueIndex)
            }
            playQueueIndex = previousIndex
            loadAndPlay(playQueue[previousIndex])
            return
        }
        if playQueueIndex > 0 {
            playQueueIndex -= 1
        } else if repeatMode == .all, let lastIndex = playQueue.indices.last {
            playQueueIndex = lastIndex
        } else {
            seek(to: 0)
            return
        }
        loadAndPlay(playQueue[playQueueIndex])
    }

    private func loadAndPlay(_ track: QQMusicTrack) {
        loadTask?.cancel()
        stopPlayback()
        currentTrack = track
        lyricLines = []
        lyricStatusText = "正在获取播放地址…"
        playbackTime = 0
        playbackAnchorUptime = ProcessInfo.processInfo.systemUptime
        timelineRate = 0
        duration = Double(track.durationSec)
        isPlaying = false
        errorMessage = nil
        nowPlayingArtworkTask?.cancel()
        nowPlayingArtwork = nil
        nowPlayingArtworkURL = track.coverURL
        lastNowPlayingElapsedSync = -1
        refreshNowPlayingMetadata()
        publishRendererState()

        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let urls = try await self.service.playURLs(for: track)
                if Task.isCancelled { return }
                let lines = (try? await self.service.fetchLyrics(for: track)) ?? []
                if Task.isCancelled { return }
                guard self.currentTrack?.songMID == track.songMID else { return }
                self.lyricLines = lines
                self.lyricStatusText = lines.isEmpty ? "暂无歌词" : ""
                self.startPlayer(urls: urls)
                self.publishRendererState()
            } catch {
                guard self.currentTrack?.songMID == track.songMID else { return }
                self.isPlaying = false
                self.timelineRate = 0
                self.lyricStatusText = "播放失败"
                self.errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                self.refreshNowPlayingMetadata()
                self.publishRendererState()
            }
        }
    }

    func togglePlayPause() {
        guard let player else {
            if let track = currentTrack { loadAndPlay(track) }
            return
        }
        if player.timeControlStatus == .playing || isPlaying {
            player.pause()
            let current = player.currentTime().seconds
            if current.isFinite {
                playbackTime = max(0, current)
            }
            timelineRate = 0
            isPlaying = false
        } else {
            if duration > 0, playbackTime >= duration - 0.25 {
                player.seek(to: .zero)
                playbackTime = 0
            }
            playbackAnchorUptime = ProcessInfo.processInfo.systemUptime
            player.play()
            timelineRate = player.timeControlStatus == .playing ? 1 : 0
            isPlaying = true
        }
        refreshNowPlayingMetadata()
        publishRendererState()
    }

    func seek(to time: Double) {
        guard let player else { return }
        let upper = duration > 0 ? duration : time
        let clamped = min(max(time, 0), max(upper, 0))
        player.seek(to: CMTime(seconds: clamped, preferredTimescale: 600))
        playbackTime = clamped
        playbackAnchorUptime = ProcessInfo.processInfo.systemUptime
        timelineRate = player.timeControlStatus == .playing ? 1 : 0
        refreshNowPlayingMetadata()
        publishRendererState()
    }

    // MARK: - AVPlayer

    private func startPlayer(urls: [URL]) {
        guard !urls.isEmpty else {
            lyricStatusText = "播放地址无效"
            publishRendererState()
            return
        }
        candidateURLs = urls
        candidateIndex = 0
        tryPlayCurrentCandidate()
    }

    private func tryPlayCurrentCandidate() {
        guard candidateIndex < candidateURLs.count else {
            stopPlayback()
            lyricStatusText = "音频加载失败"
            errorMessage = "音频加载失败，可能是播放地址过期或网络受限，请重试"
            publishRendererState()
            return
        }
        if let old = endObserver {
            NotificationCenter.default.removeObserver(old)
            endObserver = nil
        }
        if let token = timeObserver, let player {
            player.removeTimeObserver(token)
            timeObserver = nil
        }
        itemStatusObservation = nil
        playbackStatusObservation = nil
        player?.pause()

        let url = candidateURLs[candidateIndex]
        let options: [String: Any] = ["AVURLAssetHTTPHeaderFieldsKey": Self.audioHeaders]
        let asset = AVURLAsset(url: url, options: options)
        let item = AVPlayerItem(asset: asset)
        itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            guard item.status == .failed else { return }
            Task { @MainActor [weak self] in
                self?.handleCandidateFailure()
            }
        }
        let newPlayer = AVPlayer(playerItem: item)
        newPlayer.automaticallyWaitsToMinimizeStalling = true
        player = newPlayer
        playbackStatusObservation = newPlayer.observe(\.timeControlStatus, options: [.new]) { [weak self] observedPlayer, _ in
            let status = observedPlayer.timeControlStatus
            Task { @MainActor [weak self] in
                self?.handlePlaybackStatus(status)
            }
        }

        let token = newPlayer.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.1, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            Task { @MainActor [weak self] in
                self?.handleTick(time.seconds)
            }
        }
        timeObserver = token

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.repeatMode == .one {
                    self.replayCurrentTrack()
                } else if self.canPlayNext {
                    self.playNext()
                } else {
                    self.isPlaying = false
                    self.timelineRate = 0
                    self.refreshNowPlayingMetadata()
                    self.publishRendererState()
                }
            }
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
        } catch {
            // 音频会话配置失败不阻断播放，AVPlayer 仍可尝试输出。
        }

        playbackAnchorUptime = ProcessInfo.processInfo.systemUptime
        timelineRate = 0
        newPlayer.play()
        isPlaying = true
    }

    private func replayCurrentTrack() {
        guard let track = currentTrack else { return }
        guard let player else {
            loadAndPlay(track)
            return
        }
        playbackTime = 0
        playbackAnchorUptime = ProcessInfo.processInfo.systemUptime
        timelineRate = 0
        player.seek(to: .zero)
        player.play()
        isPlaying = true
        publishRendererState()
    }

    private func handleCandidateFailure() {
        guard candidateIndex < candidateURLs.count else { return }
        candidateIndex += 1
        tryPlayCurrentCandidate()
    }

    private func stopPlayback() {
        itemStatusObservation = nil
        playbackStatusObservation = nil
        if let token = timeObserver, let player {
            player.removeTimeObserver(token)
        }
        timeObserver = nil
        if let old = endObserver {
            NotificationCenter.default.removeObserver(old)
        }
        endObserver = nil
        player?.pause()
        player = nil
        isPlaying = false
        timelineRate = 0
        candidateURLs = []
        candidateIndex = 0
    }

    private func handleTick(_ seconds: Double) {
        let currentSeconds = player?.currentTime().seconds ?? seconds
        let resolvedSeconds = currentSeconds.isFinite ? currentSeconds : seconds
        guard resolvedSeconds.isFinite else { return }

        playbackTime = max(0, resolvedSeconds)
        var didUpdateDuration = false
        if let item = player?.currentItem {
            let itemDuration = item.duration.seconds
            if itemDuration.isFinite, itemDuration > 0, abs(itemDuration - duration) > 0.5 {
                duration = itemDuration
                didUpdateDuration = true
            }
        }

        let nowUptime = ProcessInfo.processInfo.systemUptime
        if let player {
            let playing = player.timeControlStatus == .playing
            timelineRate = playing ? 1 : 0
            if playing {
                isPlaying = true
                playbackAnchorUptime = nowUptime
            } else if player.timeControlStatus == .paused, isPlaying {
                isPlaying = false
            }
        }
        if didUpdateDuration || abs(playbackTime - lastNowPlayingElapsedSync) >= 5.0 {
            lastNowPlayingElapsedSync = playbackTime
            refreshNowPlayingMetadata()
        }
        publishRendererState()
    }

    private func handlePlaybackStatus(_ status: AVPlayer.TimeControlStatus) {
        if status == .playing {
            let currentSeconds = player?.currentTime().seconds ?? playbackTime
            if currentSeconds.isFinite {
                playbackTime = max(0, currentSeconds)
            }
            playbackAnchorUptime = ProcessInfo.processInfo.systemUptime
            timelineRate = 1
            if !isPlaying { isPlaying = true }
        } else if status == .paused {
            let currentSeconds = player?.currentTime().seconds ?? playbackTime
            if currentSeconds.isFinite {
                playbackTime = max(0, currentSeconds)
            }
            timelineRate = 0
            if isPlaying { isPlaying = false }
        } else {
            // waitingToPlayAtSpecifiedRate 多为 seek/缓冲瞬间：冻结歌词时钟，但保留播放 UI 态。
            timelineRate = 0
        }
        refreshNowPlayingMetadata()
        publishRendererState()
    }

    // MARK: - Lock Screen / Control Center

    private func configureRemoteCommands() {
        let commands = MPRemoteCommandCenter.shared()

        commands.playCommand.isEnabled = true
        commands.pauseCommand.isEnabled = true
        commands.togglePlayPauseCommand.isEnabled = true
        commands.nextTrackCommand.isEnabled = true
        commands.previousTrackCommand.isEnabled = true
        commands.changePlaybackPositionCommand.isEnabled = true

        commands.playCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.handleRemotePlay() }
            return .success
        }
        commands.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.handleRemotePause() }
            return .success
        }
        commands.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.togglePlayPause() }
            return .success
        }
        commands.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.playNext() }
            return .success
        }
        commands.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.playPrevious() }
            return .success
        }
        commands.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let positionEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let position = positionEvent.positionTime
            Task { @MainActor [weak self] in self?.seek(to: position) }
            return .success
        }
    }

    private func handleRemotePlay() {
        if player == nil {
            if let track = currentTrack {
                loadAndPlay(track)
            }
        } else if !isPlaying {
            togglePlayPause()
        }
    }

    private func handleRemotePause() {
        if isPlaying {
            togglePlayPause()
        }
    }

    private func refreshNowPlayingMetadata() {
        guard let track = currentTrack else { return }

        let safeDuration = max(duration > 0 ? duration : Double(track.durationSec), 0.1)
        let safeElapsed = min(max(playbackTime, 0), safeDuration)
        var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
        info[MPMediaItemPropertyTitle] = track.name
        info[MPMediaItemPropertyArtist] = track.artist
        info[MPMediaItemPropertyAlbumTitle] = track.album
        info[MPMediaItemPropertyPlaybackDuration] = safeDuration
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = safeElapsed
        info[MPNowPlayingInfoPropertyPlaybackRate] = timelineRate > 0 ? 1.0 : 0.0
        info[MPNowPlayingInfoPropertyDefaultPlaybackRate] = 1.0
        info[MPNowPlayingInfoPropertyMediaType] = MPNowPlayingInfoMediaType.audio.rawValue

        if let image = nowPlayingArtwork, nowPlayingArtworkURL == track.coverURL {
            let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            info[MPMediaItemPropertyArtwork] = artwork
        }

        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        loadNowPlayingArtworkIfNeeded(for: track)
    }

    private func clearNowPlayingMetadata() {
        nowPlayingArtworkTask?.cancel()
        nowPlayingArtworkTask = nil
        nowPlayingArtwork = nil
        nowPlayingArtworkURL = nil
        lastNowPlayingElapsedSync = -1
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func loadNowPlayingArtworkIfNeeded(for track: QQMusicTrack) {
        guard let rawURL = track.coverURL,
              let url = highResolutionArtworkURL(from: rawURL) else { return }
        guard nowPlayingArtworkURL != rawURL || nowPlayingArtwork == nil else { return }

        nowPlayingArtworkURL = rawURL
        nowPlayingArtworkTask?.cancel()
        nowPlayingArtworkTask = Task { [weak self] in
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                guard !Task.isCancelled, let image = UIImage(data: data) else { return }
                guard let self, self.currentTrack?.coverURL == rawURL else { return }
                self.nowPlayingArtwork = image
                self.refreshNowPlayingMetadata()
            } catch {
                // 封面加载失败不影响播放和控制中心基础信息。
            }
        }
    }

    private func highResolutionArtworkURL(from rawValue: String) -> URL? {
        let upgraded = rawValue.replacingOccurrences(
            of: #"T002R\d+x\d+M000"#,
            with: "T002R800x800M000",
            options: .regularExpression
        )
        guard var components = URLComponents(string: upgraded) else { return URL(string: rawValue) }
        if components.scheme?.lowercased() == "http" {
            components.scheme = "https"
        }
        return components.url ?? URL(string: upgraded)
    }

    // MARK: - Renderer snapshot

    private func publishRendererState() {
        let index = currentLyricIndex(at: playbackTime)
        var progress = 0.0
        if index >= 0, index < lyricLines.count {
            let start = lyricLines[index].time
            let end: Double
            if index + 1 < lyricLines.count {
                end = lyricLines[index + 1].time
            } else {
                end = max(start + 1.0, duration)
            }
            if end > start {
                progress = min(max((playbackTime - start) / (end - start), 0.0), 1.0)
            }
        }
        let state = LyricDashboardState(
            enabled: isDashboardEnabled,
            trackTitle: currentTrack?.name ?? "",
            artist: currentTrack?.artist ?? "",
            album: currentTrack?.album ?? "",
            artworkURL: currentTrack?.coverURL,
            lines: lyricLines,
            activeLineIndex: index,
            activeLineProgress: progress,
            isPlaying: isPlaying,
            statusText: lyricStatusText,
            playbackTime: playbackTime,
            timelineAnchorUptime: playbackAnchorUptime,
            timelineRate: timelineRate
        )
        lyricRendererStateBox.set(state)
    }

    private func currentLyricIndex(at time: Double) -> Int {
        guard !lyricLines.isEmpty else { return -1 }
        var found = -1
        for (index, line) in lyricLines.enumerated() {
            if line.time <= time + 0.04 {
                found = index
            } else {
                break
            }
        }
        return found
    }

    static func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    static func formatDuration(_ seconds: Int) -> String {
        let clamped = max(0, seconds)
        return String(format: "%d:%02d", clamped / 60, clamped % 60)
    }
}
#endif
