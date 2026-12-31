// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

public struct QQMusicTrack: Codable, Equatable, Sendable, Identifiable {    public let id: String
    public let songID: Int64
    public let songMID: String
    public let name: String
    public let artist: String
    public let album: String
    public let albumMID: String?
    public let mediaMID: String?
    public let durationSec: Int
    public let coverURL: String?

    public init(
        songID: Int64,
        songMID: String,
        name: String,
        artist: String,
        album: String,
        albumMID: String? = nil,
        mediaMID: String? = nil,
        durationSec: Int = 0,
        coverURL: String? = nil
    ) {
        self.id = songMID
        self.songID = songID
        self.songMID = songMID
        self.name = name
        self.artist = artist
        self.album = album
        self.albumMID = albumMID
        self.mediaMID = mediaMID
        self.durationSec = durationSec
        self.coverURL = coverURL
    }
}

public struct QQMusicPlaylist: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let coverURL: String?
    public let creator: String
    public let playCount: Int64
    public let trackCount: Int

    public init(
        id: String,
        title: String,
        coverURL: String? = nil,
        creator: String = "",
        playCount: Int64 = 0,
        trackCount: Int = 0
    ) {
        self.id = id
        self.title = title
        self.coverURL = coverURL
        self.creator = creator
        self.playCount = playCount
        self.trackCount = trackCount
    }
}

public enum QQMusicRecommendCategory: String, CaseIterable, Identifiable, Sendable {
    case forYou = "forYou"
    case hot = "hot"
    case newSongs = "new"
    case rising = "rising"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .forYou: return "推荐"
        case .hot: return "热歌榜"
        case .newSongs: return "新歌榜"
        case .rising: return "飙升榜"
        }
    }

    public var subtitle: String {
        switch self {
        case .forYou: return "综合 QQ 音乐热歌、新歌与飙升榜"
        case .hot: return "QQ 音乐巅峰榜 · 热歌"
        case .newSongs: return "QQ 音乐巅峰榜 · 新歌"
        case .rising: return "QQ 音乐飙升榜"
        }
    }

    public var topListID: Int? {
        switch self {
        case .forYou: return nil
        case .hot: return 26
        case .newSongs: return 27
        case .rising: return 62
        }
    }

    public var showsRank: Bool {
        self != .forYou
    }
}

public struct QQMusicQRLogin: Sendable {
    public let key: String
    public let imageData: Data
    public let prompt: String

    public init(key: String, imageData: Data, prompt: String) {
        self.key = key
        self.imageData = imageData
        self.prompt = prompt
    }
}

public enum QQMusicQRPollResult: Sendable {
    case waiting
    case scanned
    case confirmed(nickname: String, uin: String, avatarURL: String)
    case expired
    case error(String)
}

public struct QQMusicSessionSummary: Sendable {
    public let isLoggedIn: Bool
    public let nickname: String
    public let uin: String
    public let avatarURL: String

    public init(isLoggedIn: Bool, nickname: String, uin: String, avatarURL: String = "") {
        self.isLoggedIn = isLoggedIn
        self.nickname = nickname
        self.uin = uin
        self.avatarURL = avatarURL
    }
}

public enum QQMusicError: LocalizedError, Sendable {
    case notLoggedIn
    case authInvalid(String)
    case server(String)
    case invalidResponse(String)
    case noStream(String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .notLoggedIn:
            return "请先登录 QQ 音乐"
        case .authInvalid(let message):
            return message
        case .server(let message):
            return message
        case .invalidResponse(let message):
            return message
        case .noStream(let message):
            return message
        case .cancelled:
            return "已取消"
        }
    }
}
