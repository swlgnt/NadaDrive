import Foundation
import CryptoKit

struct LyricSong: Equatable {
    let title: String
    let artist: String
    let duration: Double
    let album: String
}

struct LyricsProblem: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Lyrics the person saved for a song (pasted LRC). Used before any online source,
/// every time the song plays again.
enum OwnLyrics {
    private static var folder: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("MyLyrics", isDirectory: true)
    }

    private static func file(for song: LyricSong) -> URL? {
        let identity = LyricsLookup.clean(song.title) + "\u{001F}" + (LyricsLookup.artists(song.artist).first ?? "")
        let digest = SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder?.appendingPathComponent(digest + ".lrc")
    }

    static func load(_ song: LyricSong) -> [LyricLine]? {
        guard let url = file(for: song), let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let lines = LyricLine.parse(text)
        return lines.isEmpty ? nil : lines
    }

    static func save(_ text: String, for song: LyricSong) throws {
        guard let folder, let url = file(for: song) else { throw LyricsProblem("Lyrics could not be saved.") }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    static func remove(_ song: LyricSong) {
        if let url = file(for: song) { try? FileManager.default.removeItem(at: url) }
    }

    static var count: Int {
        guard let folder else { return 0 }
        return (try? FileManager.default.contentsOfDirectory(atPath: folder.path).count) ?? 0
    }
}

enum LyricsLookup {
    static let estimateKey = "lyrics.estimateUnsynced"

    private struct Cached: Codable {
        let date: Date
        let duration: Double
        let lines: [LyricLine]
    }
    private struct Record: Decodable {
        let trackName: String
        let artistName: String
        let albumName: String?
        let duration: Double?
        let syncedLyrics: String?
        let plainLyrics: String?
        let instrumental: Bool?
    }

    private static func normalized(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Title without "(feat. …)", "[Remastered]", " - Radio Edit" and punctuation.
    static func clean(_ title: String) -> String {
        var text = normalized(title)
        text = text.replacingOccurrences(of: #"\([^)]*\)|\[[^\]]*\]"#, with: " ", options: .regularExpression)
        if let dash = text.range(of: " - ") { text = String(text[..<dash.lowerBound]) }
        text = text.replacingOccurrences(of: #"\b(feat|ft|featuring)\b.*$"#, with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"[^\p{L}\p{N}]+"#, with: " ", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespaces)
    }

    /// "Weird Genius & Lyon, Sara Fajira feat. X" → ["weird genius", "lyon", "sara fajira", "x"].
    static func artists(_ value: String) -> [String] {
        let text = normalized(value).replacingOccurrences(
            of: #"\s*(,|&|\+|/|;|\bx\b|\bfeat\.?|\bft\.?|\bfeaturing\b|\bwith\b|\band\b|\bdan\b)\s*"#,
            with: "|", options: .regularExpression)
        return text.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private static func request(_ path: String, _ items: [URLQueryItem]) async throws -> Data? {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = "lrclib.net"
        parts.path = path
        parts.queryItems = items
        guard let url = parts.url else { throw LyricsProblem("The title or artist is not valid.") }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("NadaDrive/1.5 (iOS lyrics client)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 404 { return nil }
        guard code == 200 else { throw LyricsProblem("The lyrics service did not respond. Try again or paste an LRC.") }
        return data
    }

    /// Higher is better; nil means "not this song".
    private static func score(_ record: Record, for song: LyricSong) -> Int? {
        let wantTitle = clean(song.title)
        let gotTitle = clean(record.trackName)
        var points = 0
        if gotTitle == wantTitle { points += 4 }
        else if !wantTitle.isEmpty && !gotTitle.isEmpty && (gotTitle.contains(wantTitle) || wantTitle.contains(gotTitle)) { points += 2 }
        else { return nil }
        let wanted = artists(song.artist)
        let found = artists(record.artistName)
        if !wanted.isEmpty {
            let shared = wanted.contains { a in found.contains { b in a == b || a.contains(b) || b.contains(a) } }
            guard shared else { return nil }
            points += artists(song.artist).first == found.first ? 3 : 2
        }
        if song.duration > 0, let length = record.duration {
            let gap = abs(length - song.duration)
            if gap > 15 { return nil }
            points += gap <= 3 ? 3 : (gap <= 8 ? 1 : 0)
        }
        if !song.album.isEmpty, normalized(record.albumName ?? "") == normalized(song.album) { points += 1 }
        if record.syncedLyrics?.isEmpty == false { points += 5 }
        return points
    }

    static func find(_ song: LyricSong) async throws -> (lines: [LyricLine], duration: Double) {
        if let own = OwnLyrics.load(song) { return (own, song.duration) }
        // Cache by recording identity so a replay can start without waiting
        // for the network. Keep only recent successful timestamped results.
        let identity = [normalized(song.title), normalized(song.artist), normalized(song.album), String(song.duration.rounded())]
        let digest = SHA256.hash(data: Data(identity.joined(separator: "\u{001F}").utf8)).map { String(format: "%02x", $0) }.joined()
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("LyricRecordings")
        let cache = dir?.appendingPathComponent(digest)
        if let cache, let data = try? Data(contentsOf: cache),
           let hit = try? JSONDecoder().decode(Cached.self, from: data),
           Date().timeIntervalSince(hit.date) < 7 * 86_400, !hit.lines.isEmpty {
            return (hit.lines, hit.duration)
        }

        // 1. Exact match by signature. 2. Search by title and main artist. 3. Free-text search
        // with the cleaned title, which catches "feat." and spelling differences.
        let mainArtist = artists(song.artist).first ?? song.artist
        var records: [Record] = []
        var exact: [URLQueryItem] = [.init(name: "track_name", value: song.title), .init(name: "artist_name", value: song.artist)]
        if !song.album.isEmpty { exact.append(.init(name: "album_name", value: song.album)) }
        if song.duration > 0 { exact.append(.init(name: "duration", value: String(Int(song.duration.rounded())))) }
        if let data = try? await request("/api/get", exact), let record = try? JSONDecoder().decode(Record.self, from: data) {
            records.append(record)
        }
        if !records.contains(where: { $0.syncedLyrics?.isEmpty == false }) {
            let searches: [[URLQueryItem]] = [
                [.init(name: "track_name", value: song.title), .init(name: "artist_name", value: song.artist)],
                [.init(name: "track_name", value: clean(song.title)), .init(name: "artist_name", value: mainArtist)],
                [.init(name: "q", value: clean(song.title) + " " + mainArtist)]
            ]
            var failures = 0
            for items in searches {
                do {
                    if let data = try await request("/api/search", items) {
                        records += (try? JSONDecoder().decode([Record].self, from: data)) ?? []
                    }
                } catch { failures += 1 }
                if records.contains(where: { score($0, for: song).map { $0 >= 9 } ?? false }) { break }
            }
            if records.isEmpty && failures == searches.count {
                throw LyricsProblem("The lyrics service did not respond. Try again or paste an LRC.")
            }
        }

        let ranked = records.compactMap { record in score(record, for: song).map { (record, $0) } }.sorted { $0.1 > $1.1 }
        for (record, _) in ranked {
            let lines = LyricLine.parse(record.syncedLyrics ?? "")
            if !lines.isEmpty {
                let duration = record.duration ?? 0
                if let dir, let cache, let data = try? JSONEncoder().encode(Cached(date: Date(), duration: duration, lines: lines)) {
                    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    try? data.write(to: cache, options: .atomic)
                    if let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]),
                       files.count > 64 {
                        let aged = files.map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
                        for old in aged.sorted(by: { $0.1 > $1.1 }).dropFirst(64) { try? FileManager.default.removeItem(at: old.0) }
                    }
                }
                return (lines, duration)
            }
        }
        // Only unsynced text: optionally spread it over the song (clearly an estimate).
        if UserDefaults.standard.bool(forKey: estimateKey),
           let plain = ranked.compactMap({ $0.0.plainLyrics }).first(where: { !$0.isEmpty }) {
            let length = song.duration > 0 ? song.duration : (ranked.first?.0.duration ?? 0)
            let rows = plain.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
            let texts = rows.filter { !$0.isEmpty }
            if length > 20, !texts.isEmpty {
                let start = length * 0.08
                let step = (length * 0.92 - start) / Double(texts.count)
                return (texts.enumerated().map { LyricLine(at: start + Double($0.offset) * step, text: $0.element) }, length)
            }
        }
        if ranked.first?.0.instrumental == true { throw LyricsProblem("This song is marked as instrumental.") }
        if ranked.contains(where: { $0.0.plainLyrics?.isEmpty == false }) {
            throw LyricsProblem("LRCLIB only has unsynced lyrics for this song. Paste an LRC, or turn on estimated timing in the Lyrics tab.")
        }
        throw LyricsProblem("No time-synced lyrics found for this song yet. You can paste an LRC for it in the Lyrics tab.")
    }
}
