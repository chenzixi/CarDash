// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

public struct QQMusicTrack: Codable, Equatable, Sendable, Identifiable {
    public let id: String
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
    case confirmed(nickname: String, uin: String)
    case expired
    case error(String)
}

public struct QQMusicSessionSummary: Sendable {
    public let isLoggedIn: Bool
    public let nickname: String
    public let uin: String

    public init(isLoggedIn: Bool, nickname: String, uin: String) {
        self.isLoggedIn = isLoggedIn
        self.nickname = nickname
        self.uin = uin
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
