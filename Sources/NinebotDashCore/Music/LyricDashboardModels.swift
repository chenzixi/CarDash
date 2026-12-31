// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// 一行带时间戳的歌词。
public struct LyricLine: Codable, Equatable, Sendable, Identifiable {
    public let time: Double
    public let text: String

    public var id: Double { time }

    public init(time: Double, text: String) {
        self.time = time
        self.text = text
    }
}

/// 解析 QQ 音乐返回的标准 LRC 文本，支持一行多个时间戳与 `[offset:]`。
public enum QQLyricParser {
    public static func parse(_ raw: String) -> [LyricLine] {
        guard !raw.isEmpty else { return [] }

        var offsetSeconds = 0.0
        var collected: [LyricLine] = []

        for rawLine in raw.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }

            // 先取出所有行首的 [..] 标签，剩余部分才是歌词正文。
            var tags: [String] = []
            var cursor = line.startIndex
            while cursor < line.endIndex, line[cursor] == "[" {
                guard let close = line[cursor...].firstIndex(of: "]") else { break }
                let tag = String(line[line.index(after: cursor)..<close])
                // 只有包含冒号的标签才可能是时间戳或元信息；正文中的方括号不处理。
                tags.append(tag)
                cursor = line.index(after: close)
            }
            guard !tags.isEmpty else { continue }
            let body = String(line[cursor...]).trimmingCharacters(in: .whitespacesAndNewlines)

            var timestamps: [Double] = []
            for tag in tags {
                let lower = tag.lowercased()
                if lower.hasPrefix("offset:") {
                    if let ms = Double(tag.dropFirst("offset:".count).trimmingCharacters(in: .whitespaces)) {
                        offsetSeconds = ms / 1000.0
                    }
                    continue
                }
                if let t = parseTimestamp(tag) {
                    timestamps.append(t)
                }
            }

            guard !timestamps.isEmpty else { continue }
            // 空行在 LRC 中常用于间奏，这里不生成空歌词。
            guard !body.isEmpty else { continue }

            for t in timestamps {
                collected.append(LyricLine(time: max(0.0, t + offsetSeconds), text: body))
            }
        }

        // 同一时间点去重（保留文本更长的一条），并按时间排序。
        collected.sort { $0.time < $1.time }
        var merged: [LyricLine] = []
        for line in collected {
            if let last = merged.last, abs(last.time - line.time) < 0.001 {
                if line.text.count > last.text.count {
                    merged[merged.count - 1] = line
                }
            } else {
                merged.append(line)
            }
        }
        return merged
    }

    /// 解析 `mm:ss.xx` / `mm:ss.xxx` / `mm:ss:xx`。
    private static func parseTimestamp(_ tag: String) -> Double? {
        let parts = tag.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, let minutes = Double(parts[0]) else { return nil }
        let secPart = String(parts[1])
        let secPieces = secPart.split(whereSeparator: { $0 == "." || $0 == ":" }, maxSplits: 1, omittingEmptySubsequences: false)
        guard let seconds = Double(secPieces[0]) else { return nil }
        var fraction = 0.0
        if secPieces.count == 2 {
            let fracText = String(secPieces[1])
            guard let fracValue = Double(fracText) else { return nil }
            let scale = pow(10.0, Double(fracText.count))
            fraction = fracValue / scale
        }
        return minutes * 60.0 + seconds + fraction
    }
}

/// 歌词仪表一帧所需的全部展示状态（由 App 层写入，渲染队列只读快照）。
public struct LyricDashboardState: Equatable, Sendable {
    public var enabled: Bool
    public var trackTitle: String
    public var artist: String
    public var album: String
    public var lines: [LyricLine]
    public var activeLineIndex: Int
    public var activeLineProgress: Double
    public var isPlaying: Bool
    public var statusText: String

    public init(
        enabled: Bool = false,
        trackTitle: String = "",
        artist: String = "",
        album: String = "",
        lines: [LyricLine] = [],
        activeLineIndex: Int = -1,
        activeLineProgress: Double = 0.0,
        isPlaying: Bool = false,
        statusText: String = ""
    ) {
        self.enabled = enabled
        self.trackTitle = trackTitle
        self.artist = artist
        self.album = album
        self.lines = lines
        self.activeLineIndex = activeLineIndex
        self.activeLineProgress = activeLineProgress
        self.isPlaying = isPlaying
        self.statusText = statusText
    }

    public func activeLine(at time: Double) -> Int {
        guard !lines.isEmpty else { return -1 }
        var found = -1
        for (index, line) in lines.enumerated() {
            if line.time <= time + 0.04 {
                found = index
            } else {
                break
            }
        }
        return found
    }
}

/// 线程安全的跨队列状态盒：主线程写，投屏渲染队列读。
public final class LyricRendererStateBox: @unchecked Sendable {
    private let lock = NSLock()
    private var state = LyricDashboardState()

    public init() {}

    public func set(_ newState: LyricDashboardState) {
        lock.withLock { state = newState }
    }

    public var snapshot: LyricDashboardState {
        lock.withLock { state }
    }
}

public let lyricRendererStateBox = LyricRendererStateBox()
