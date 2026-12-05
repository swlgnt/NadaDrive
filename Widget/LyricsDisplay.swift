import AppIntents
import ActivityKit
import WidgetKit
import SwiftUI
import MediaPlayer
import CryptoKit
import UIKit

private let clock: DateFormatter = {
    let format = DateFormatter()
    format.dateFormat = "HH:mm:ss"
    return format
}()

struct LyricSettingsIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Lyrics"
    static var description = IntentDescription("Leave the title empty to follow NadaDrive. Or type a title and artist to time a song on the widget itself.")
    @Parameter(title: "Song title (optional)") var titleText: String?
    @Parameter(title: "Artist") var artist: String?
    @Parameter(title: "Start at second") var offset: Int?
    @Parameter(title: "Layout (empty = app setting)") var layout: LyricLayout?
    @Parameter(title: "Background (empty = app setting)") var background: CardBackground?
    @Parameter(title: "Text size, 12–32 pt (empty = app setting)") var fontPoints: Int?
    @Parameter(title: "Font") var fontFace: LyricFace?
    @Parameter(title: "Lyric colour") var fontInk: LyricInk?
    @Parameter(title: "Show lyrics earlier (milliseconds)") var lead: Int?
}

/// Used when the app's data does not reach the widgets (no App Group in this install):
/// the widget reads Apple Music itself, looks the lyrics up, and finds the cover.
enum WidgetDirect {
    static func applePlan() async -> LyricPlan? {
        let reading: (song: LyricSong, position: Double, playing: Bool)? = await MainActor.run {
            guard MPMediaLibrary.authorizationStatus() == .authorized else { return nil }
            let player = MPMusicPlayerController.systemMusicPlayer
            guard let item = player.nowPlayingItem, let title = item.title, let artist = item.artist, !artist.isEmpty else { return nil }
            let time = player.currentPlaybackTime
            let song = LyricSong(title: title, artist: artist, duration: item.playbackDuration, album: item.albumTitle ?? "")
            return (song, time.isFinite ? max(0, time) : 0, player.playbackState == .playing)
        }
        guard let reading, let found = try? await LyricsLookup.find(reading.song) else { return nil }
        let length = reading.song.duration > 0 ? reading.song.duration : (found.duration > 0 ? found.duration : (found.lines.last?.at ?? 0) + 10)
        return LyricPlan(title: String(reading.song.title.prefix(90)), lines: found.lines, duration: length, position: reading.position,
                         measured: Date(), playing: reading.playing, artist: reading.song.artist, source: "Apple Music")
    }

    private struct StoreReply: Decodable {
        struct Item: Decodable {
            let artistName: String?
            let artworkUrl100: String?
        }
        let results: [Item]
    }

    /// Cover from the public iTunes catalogue, cached in the extension.
    static func artwork(title: String, artist: String) async -> Data? {
        guard !title.isEmpty else { return nil }
        let name = SHA256.hash(data: Data((title + "\u{001F}" + artist).utf8)).map { String(format: "%02x", $0) }.joined()
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("Covers")
        let file = dir?.appendingPathComponent(name + ".jpg")
        if let file, let data = try? Data(contentsOf: file) { return data }
        var parts = URLComponents(string: "https://itunes.apple.com/search")!
        parts.queryItems = [.init(name: "term", value: title + " " + artist), .init(name: "entity", value: "song"),
                            .init(name: "limit", value: "8"),
                            .init(name: "country", value: Locale.current.region?.identifier ?? "US")]
        guard let url = parts.url,
              let reply = try? await URLSession.shared.data(from: url),
              let found = try? JSONDecoder().decode(StoreReply.self, from: reply.0) else { return nil }
        let wanted = LyricsLookup.artists(artist)
        let match = found.results.first { item in
            let names = LyricsLookup.artists(item.artistName ?? "")
            return wanted.contains { a in names.contains { b in a == b || a.contains(b) || b.contains(a) } }
        } ?? found.results.first
        guard let small = match?.artworkUrl100,
              let big = URL(string: small.replacingOccurrences(of: "100x100bb", with: "300x300bb")),
              let download = try? await URLSession.shared.data(from: big),
              let image = UIImage(data: download.0),
              let data = (image.preparingThumbnail(of: CGSize(width: 240, height: 240)) ?? image).jpegData(compressionQuality: 0.75)
        else { return nil }
        if let dir, let file {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
        return data
    }
}

private struct WidgetSong {
    let title: String
    let artist: String
    let offset: Int
    var key: String { "lyrics.widget." + title + "\u{001F}" + artist + "\u{001F}" + String(offset) }
}

struct BeginWidgetLyrics: AppIntent {
    static var title: LocalizedStringResource = "Start lyric timing"
    static var isDiscoverable: Bool = false
    @Parameter(title: "Title") var songTitle: String
    @Parameter(title: "Artist") var artist: String
    @Parameter(title: "Second") var offset: Int
    init() {}
    fileprivate init(_ song: WidgetSong) {
        songTitle = song.title
        artist = song.artist
        offset = song.offset
    }
    func perform() async throws -> some IntentResult {
        let song = WidgetSong(title: songTitle, artist: artist, offset: offset)
        let start = Date()
        let store = UserDefaults.standard
        do {
            let result = try await LyricsLookup.find(.init(title: song.title, artist: song.artist, duration: 0, album: ""))
            let length = result.duration > 0 ? result.duration : (result.lines.last?.at ?? 0) + 10
            let plan = LyricPlan(title: song.title, lines: result.lines, duration: length,
                                 position: Double(song.offset), measured: start, playing: true, artist: song.artist)
            store.set(try JSONEncoder().encode(plan), forKey: song.key)
            store.removeObject(forKey: song.key + ".error")
        } catch {
            store.removeObject(forKey: song.key)
            store.set(error.localizedDescription, forKey: song.key + ".error")
        }
        WidgetCenter.shared.reloadTimelines(ofKind: LyricPlan.widgetKind)
        return .result()
    }
}

private struct LyricEntry: TimelineEntry {
    let date: Date
    let state: LyricActivity.ContentState
    let style: LyricAppearance
    let manual: WidgetSong?
}

private struct LyricsProvider: AppIntentTimelineProvider {
    typealias Intent = LyricSettingsIntent

    func placeholder(in context: Context) -> LyricEntry {
        var state = LyricActivity.ContentState(title: "Lyrics", current: "The line being sung", next: "The next line")
        state.lines = ["The line being sung", "The next line"]
        state.focus = 0
        return .init(date: .now, state: state, style: LyricAppearance(), manual: nil)
    }

    func snapshot(for configuration: Intent, in context: Context) async -> LyricEntry {
        if context.isPreview { return placeholder(in: context) }
        return await entries(configuration, size: context.displaySize).list[0]
    }

    func timeline(for configuration: Intent, in context: Context) async -> Timeline<LyricEntry> {
        let result = await entries(configuration, size: context.displaySize)
        return Timeline(entries: result.list, policy: result.policy)
    }

    private func entries(_ config: Intent, size: CGSize) async -> (list: [LyricEntry], policy: TimelineReloadPolicy) {
        let now = Date()
        let title = (config.titleText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let artist = (config.artist ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let manual = title.isEmpty || artist.isEmpty ? nil : WidgetSong(title: title, artist: artist, offset: max(0, config.offset ?? 0))
        let bridge = await MainActor.run {
            (plan: SharedStore.data(forKey: LyricPlan.key), style: SharedStore.data(forKey: LyricAppearance.key),
             state: SharedStore.data(forKey: SharedStore.lyricStateKey), channel: SharedStore.channel.rawValue)
        }
        var style = LyricAppearance.decode(bridge.style)
        if let value = config.layout { style.layout = value }
        if let value = config.background { style.background = value }
        if let value = config.fontPoints { style.points = min(32, max(12, value)) }
        if let value = config.fontFace { style.face = value }
        if let value = config.fontInk { style.ink = value }
        if let value = config.lead { style.advanceMS = min(3000, max(-3000, value)) }

        func single(_ state: LyricActivity.ContentState) -> (list: [LyricEntry], policy: TimelineReloadPolicy) {
            ([.init(date: now, state: state, style: style, manual: manual)], .never)
        }
        func message(_ text: String, title: String = "Lyrics") -> (list: [LyricEntry], policy: TimelineReloadPolicy) {
            var state = LyricActivity.ContentState(title: title, current: text, next: "")
            state.lines = [text]
            state.focus = 0
            return single(state)
        }

        var source = "nothing"
        defer {
            let note = "Lyrics widget read " + source + " via " + bridge.channel + " at " + clock.string(from: Date())
            Task { @MainActor in SharedStore.setWidgetNote(note) }
        }

        func planEntries(_ raw: LyricPlan, policy: TimelineReloadPolicy) -> (list: [LyricEntry], policy: TimelineReloadPolicy) {
            // Leave room for WidgetKit margins, the title, and the manual button.
            let width = max(64, size.width - 32)
            let height = max(32, size.height - (manual == nil ? 40 : 72))
            let rows = max(1, Int(height / ceil(style.font().lineHeight + 2)))
            let plan = raw.presented(style: style, width: width, rows: rows)
            let list = ([now] + plan.remainingDates(after: now)).map { date -> LyricEntry in
                var state = plan.display(at: date, layout: style.layout)
                state.style = style
                return .init(date: date, state: state, style: style, manual: manual)
            }
            return (list, policy)
        }

        let planData = manual.flatMap { UserDefaults.standard.data(forKey: $0.key) } ?? (manual == nil ? bridge.plan : nil)
        if let planData, let raw = try? JSONDecoder().decode(LyricPlan.self, from: planData) {
            source = manual == nil ? "the lyric plan" : "a widget song"
            return planEntries(raw, policy: .never)
        }
        if let manual {
            return message(UserDefaults.standard.string(forKey: manual.key + ".error") ?? "Tap Start / restart when the song begins.", title: manual.title)
        }
        if title.isEmpty != artist.isEmpty {
            return message("Fill in both the title and the artist in the widget settings.")
        }
        if let data = bridge.state, let state = try? JSONDecoder().decode(LyricActivity.ContentState.self, from: data) {
            source = "the current line"
            return single(state)
        }
        if let direct = await WidgetDirect.applePlan() {
            source = "Apple Music directly"
            // Check again when the song should end, for the next song.
            let end = direct.measured.addingTimeInterval(max(10, direct.duration - direct.position + 1))
            return planEntries(direct, policy: direct.playing ? .after(end) : .after(Date().addingTimeInterval(60)))
        }
        if let activity = Activity<LyricActivity>.activities.first {
            source = "the Live Activity"
            return single(activity.content.state)
        }
        return message("Play a song in Apple Music or Spotify. Lyrics appear here automatically.")
    }
}

struct LyricsWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: LyricPlan.widgetKind, intent: LyricSettingsIntent.self, provider: LyricsProvider()) { entry in
            VStack(alignment: entry.style.align.horizontal, spacing: 4) {
                LyricCardContent(state: entry.state, style: entry.style, fill: true)
                if let song = entry.manual {
                    Button(intent: BeginWidgetLyrics(song)) {
                        Label("Start / restart", systemImage: "clock.arrow.circlepath").font(.caption)
                    }.buttonStyle(.plain)
                }
            }
            .containerBackground(for: .widget) { CardBackdrop(style: entry.style) }
        }
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .configurationDisplayName("Lyrics")
        .description("Synced lyrics from Apple Music or Spotify, on the Home Screen and in CarPlay.")
    }
}

/// Lock Screen and CarPlay Dashboard card for the lyric Live Activity.
private struct ActivityLyricView: View {
    let state: LyricActivity.ContentState
    let stale: Bool
    @Environment(\.activityFamily) var family

    var body: some View {
        let small = family == .small
        let base = state.style ?? LyricAppearance()
        let style = small ? base.withoutTitle : base
        LyricCardContent(state: state, style: style, stale: stale)
            .padding(small ? 6 : 12)
            .background {
                if style.drawsInActivity { CardBackdrop(style: style) }
            }
            .overlay(alignment: .topTrailing) {
                if !small {
                    // Wakes NadaDrive in the background and re-reads the player.
                    Button(intent: SyncLyricsIntent()) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.caption.weight(.semibold))
                            .padding(8)
                    }
                    .buttonStyle(.plain)
                    .opacity(0.6)
                    .accessibilityLabel("Sync lyrics")
                }
            }
            .activityBackgroundTint(style.drawsInActivity ? Optional(Color.clear) : style.activityTint)
    }
}

struct LyricsActivityWidget: Widget {
    /// "Song title — Artist".
    static func heading(_ state: LyricActivity.ContentState) -> String {
        guard let artist = state.artist, !artist.isEmpty else { return state.title }
        return state.title + " — " + artist
    }

    static func islandStyle(_ state: LyricActivity.ContentState) -> LyricAppearance {
        var style = (state.style ?? LyricAppearance()).withoutTitle
        style.background = .system
        return style
    }

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LyricActivity.self) { context in
            ActivityLyricView(state: context.state, stale: context.isStale)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.center) {
                    Text(verbatim: Self.heading(context.state)).font(.caption.weight(.semibold))
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .foregroundStyle(.white.opacity(0.75))
                }
                DynamicIslandExpandedRegion(.bottom) {
                    // The island is always black: ignore the card background so lyrics stay light.
                    LyricCardContent(state: context.state, style: Self.islandStyle(context.state), stale: context.isStale)
                        .environment(\.colorScheme, .dark)
                }
            } compactLeading: {
                // "Hidden" leaves the compact island empty; the Live Activity keeps running.
                if (context.state.style?.island ?? .icons) == .icons { Image(systemName: "music.note") }
            } compactTrailing: {
                if (context.state.style?.island ?? .icons) == .icons { Image(systemName: "quote.bubble") }
            } minimal: {
                if (context.state.style?.island ?? .icons) == .icons { Image(systemName: "quote.bubble") }
            }
        }
        .supplementalActivityFamilies([.small])
    }
}
