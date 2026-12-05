import Foundation
import ActivityKit

struct LyricLine: Codable, Equatable {
    let at: Double
    let text: String

    static func parse(_ source: String) -> [Self] {
        let time = try! NSRegularExpression(pattern: #"\[(\d{1,3}):([0-5]\d)(?:[.:](\d{1,3}))?\]"#)
        let offsetTag = try! NSRegularExpression(pattern: #"(?i)\[offset:\s*([+-]?\d+)\s*\]"#)
        let content = source as NSString
        let offset = offsetTag.firstMatch(in: source, range: NSRange(location: 0, length: content.length))
            .flatMap { Double(content.substring(with: $0.range(at: 1))) } ?? 0
        var byTime: [Double: String] = [:]
        for row in source.components(separatedBy: .newlines) {
            let ns = row as NSString
            let matches = time.matches(in: row, range: NSRange(location: 0, length: ns.length))
            guard let last = matches.last else { continue }
            let text = ns.substring(from: NSMaxRange(last.range)).trimmingCharacters(in: .whitespacesAndNewlines)
            for tag in matches {
                let minutes = Double(ns.substring(with: tag.range(at: 1))) ?? 0
                let seconds = Double(ns.substring(with: tag.range(at: 2))) ?? 0
                let fraction = tag.range(at: 3)
                let sub = fraction.location == NSNotFound ? 0 : (Double("0." + ns.substring(with: fraction)) ?? 0)
                byTime[max(0, minutes * 60 + seconds + sub - offset / 1000)] = text
            }
        }
        guard byTime.values.contains(where: { !$0.isEmpty }) else { return [] }
        return byTime.keys.sorted().map { Self(at: $0, text: byTime[$0] ?? "") }
    }
}

struct LyricActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var current: String
        var next: String
        var style: LyricAppearance? = nil
        /// Lines to show for the chosen layout, and which of them is being sung.
        var lines: [String]? = nil
        var focus: Int? = nil
        var artist: String? = nil
        var source: String? = nil

        /// Lines for display; older states only carry `current` and `next`.
        var visible: (lines: [String], focus: Int) {
            if let lines, !lines.isEmpty { return (lines, min(max(0, focus ?? 0), lines.count - 1)) }
            return (next.isEmpty ? [current] : [current, next], 0)
        }
    }
}

struct LyricPlan: Codable {
    static let key = "currentLyricsPlan"
    static let widgetKind = "NadaLyrics"
    let title: String
    let lines: [LyricLine]
    let duration: Double
    var position: Double
    var measured: Date
    var playing: Bool
    var artist: String? = nil
    var source: String? = nil

    func seconds(at date: Date) -> Double {
        max(0, position + (playing ? date.timeIntervalSince(measured) : 0))
    }

    private static func text(_ line: LyricLine) -> String {
        line.text.isEmpty ? "♪" : line.text
    }

    func display(at date: Date, layout: LyricLayout = .lineAndNext) -> LyricActivity.ContentState {
        let sec = seconds(at: date)
        var state = LyricActivity.ContentState(title: title, current: "", next: "", artist: artist, source: source)
        if sec >= duration {
            state.current = "Song finished"
            state.lines = [state.current]
            state.focus = 0
            return state
        }
        let index = lines.lastIndex { $0.at <= sec + 0.005 }
        let following = (index ?? -1) + 1
        state.current = index.map { Self.text(lines[$0]) } ?? "♪"
        state.next = following < lines.count ? lines[following].text : ""
        guard let index else {
            // Before the first line: a note, then the opening line.
            state.lines = following < lines.count && layout != .single ? ["♪", Self.text(lines[following])] : ["♪"]
            state.focus = 0
            return state
        }
        switch layout {
        case .single:
            state.lines = [state.current]
            state.focus = 0
        case .lineAndNext:
            state.lines = state.next.isEmpty ? [state.current] : [state.current, state.next]
            state.focus = 0
        case .threeLines:
            var shown: [String] = []
            if index > 0 { shown.append(Self.text(lines[index - 1])) }
            shown.append(state.current)
            if following < lines.count { shown.append(Self.text(lines[following])) }
            state.lines = shown
            state.focus = index > 0 ? 1 : 0
        case .verse:
            let range = verse(around: index)
            state.lines = range.map { Self.text(lines[$0]) }
            state.focus = index - range.lowerBound
        }
        return state
    }

    /// The stanza around `index`: LRC files mark verse breaks with empty lines,
    /// otherwise a long pause between lines starts a new verse. At most 8 lines.
    private func verse(around index: Int) -> ClosedRange<Int> {
        func isBreak(_ i: Int) -> Bool {
            lines[i].text.isEmpty || (i > 0 && lines[i].at - lines[i - 1].at > 12)
        }
        if lines[index].text.isEmpty { return index...index }
        var low = index
        while low > 0, !lines[low - 1].text.isEmpty, !isBreak(low) { low -= 1 }
        var high = index
        while high + 1 < lines.count, !lines[high + 1].text.isEmpty, !isBreak(high + 1) { high += 1 }
        if high - low + 1 > 8 {
            low = max(low, min(index - 2, high - 7))
            high = min(high, low + 7)
        }
        return low...high
    }

    func remainingDates(after date: Date) -> [Date] {
        guard playing else { return [] }
        let base = measured.addingTimeInterval(-position)
        return (lines.map(\.at).filter { $0 < duration } + [duration])
            .map { base.addingTimeInterval($0) }.filter { $0 > date }
    }
}

/// What is playing right now, written by the app for the Now Playing widget.
struct NowPlaying: Codable, Equatable {
    static let key = "nowPlaying.v1"
    var app: MusicService?
    var appName: String
    var title: String
    var artist: String
    var album: String
    var duration: Double
    var position: Double
    var measured: Date
    var playing: Bool
    var artwork: Data?

    func seconds(at date: Date) -> Double {
        min(max(duration, 0), max(0, position + (playing ? date.timeIntervalSince(measured) : 0)))
    }
}
