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
        let secPieces = secPart.split(maxSplits: 1, omittingEmptySubsequences: false) { $0 == "." || $0 == ":" }
        guard let seconds = Double(secPieces[0]) else { return nil }
        var fraction: Double = 0.0
        if secPieces.count == 2 {
            let fracText = String(secPieces[1])
            guard let fracValue = Double(fracText) else { return nil }
            let scale: Double = pow(10.0, Double(fracText.count))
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
    /// 当前歌曲封面 URL（QQ 音乐等在线源）；为空时渲染器使用内置星球封面。
    public var artworkURL: String?
    public var lines: [LyricLine]
    public var activeLineIndex: Int
    public var activeLineProgress: Double
    public var isPlaying: Bool
    public var statusText: String
    /// 最近一次播放器回调的音频时间；与 `timelineAnchorUptime` 配合在渲染线程做时钟插值。
    public var playbackTime: Double?
    /// 写入 `playbackTime` 时的 `ProcessInfo.systemUptime`，跨线程使用同一单调时钟。
    public var timelineAnchorUptime: Double?
    /// 播放时钟速率：正常播放为 1，暂停、seek 后缓冲或网络卡顿时为 0。
    public var timelineRate: Double?

    public init(
        enabled: Bool = false,
        trackTitle: String = "",
        artist: String = "",
        album: String = "",
        artworkURL: String? = nil,
        lines: [LyricLine] = [],
        activeLineIndex: Int = -1,
        activeLineProgress: Double = 0.0,
        isPlaying: Bool = false,
        statusText: String = "",
        playbackTime: Double? = nil,
        timelineAnchorUptime: Double? = nil,
        timelineRate: Double? = nil
    ) {
        self.enabled = enabled
        self.trackTitle = trackTitle
        self.artist = artist
        self.album = album
        self.artworkURL = artworkURL
        self.lines = lines
        self.activeLineIndex = activeLineIndex
        self.activeLineProgress = activeLineProgress
        self.isPlaying = isPlaying
        self.statusText = statusText
        self.playbackTime = playbackTime
        self.timelineAnchorUptime = timelineAnchorUptime
        self.timelineRate = timelineRate
    }

    /// 主题列表预览「音乐仪表」主题时使用的示例状态（不影响真实播放）。
    public static let galleryPreviewSample = LyricDashboardState(
        enabled: true,
        trackTitle: "晴天",
        artist: "周杰伦",
        album: "叶惠美",
        lines: [
            LyricLine(time: 0, text: "故事的小黄花"),
            LyricLine(time: 5, text: "从出生那年就飘着"),
            LyricLine(time: 10, text: "童年的荡秋千"),
            LyricLine(time: 15, text: "随记忆一直晃到现在"),
            LyricLine(time: 20, text: "吹着前奏望着天空"),
            LyricLine(time: 25, text: "我想起花瓣试着掉落")
        ],
        activeLineIndex: 3,
        activeLineProgress: 0.46,
        isPlaying: true,
        statusText: "正在播放"
    )

    /// 主题列表「模拟骑行」时随时间推进的歌词示例状态，让歌词滚动与逐字进度动起来。
    public static func galleryPreviewState(elapsed: TimeInterval) -> LyricDashboardState {
        let sample = galleryPreviewSample
        guard !sample.lines.isEmpty else { return sample }
        let lastStart = sample.lines.last?.time ?? 0.0
        let cycle = max(lastStart + 5.0, 1.0)
        let time = ((elapsed + 17.3).truncatingRemainder(dividingBy: cycle) + cycle).truncatingRemainder(dividingBy: cycle)
        let index = sample.activeLine(at: time)
        let start = index >= 0 ? sample.lines[index].time : 0.0
        let end = (index >= 0 && index + 1 < sample.lines.count) ? sample.lines[index + 1].time : cycle
        let progress = end > start ? min(max((time - start) / (end - start), 0.0), 1.0) : 0.0
        var state = sample
        state.activeLineIndex = index
        state.activeLineProgress = progress
        return state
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

    /// 渲染帧到达时估算真实播放时间，避免歌词只按 10Hz 播放器回调和掉帧后的旧快照推进。
    /// 暂停、seek 或缓冲等待时由 App 层刷新锚点；这里对异常长的未回调间隔做上限保护。
    public func resolvedPlaybackTime(
        atUptime now: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) -> Double? {
        guard let playbackTime, playbackTime.isFinite,
              let anchor = timelineAnchorUptime, anchor.isFinite else {
            return nil
        }
        let rate = timelineRate ?? (isPlaying ? 1.0 : 0.0)
        guard rate > 0 else { return max(0, playbackTime) }
        let elapsed = max(0, now - anchor)
        return max(0, playbackTime + min(elapsed, 2.0) * rate)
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
