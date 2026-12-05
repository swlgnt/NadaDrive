import SwiftUI
import WidgetKit
import AppIntents
import MediaPlayer
import UIKit

private let clock: DateFormatter = {
    let format = DateFormatter()
    format.dateFormat = "HH:mm:ss"
    return format
}()

struct MusicEntry: TimelineEntry {
    var date: Date
    var playing: NowPlaying?
    var style: LyricAppearance
    var preferred: MusicService?
    var notice: String?
    /// Lyric line(s) for the medium and large layouts.
    var lyric: LyricActivity.ContentState?
}

struct MusicProvider: TimelineProvider {
    func placeholder(in context: Context) -> MusicEntry {
        var lyric = LyricActivity.ContentState(title: "Song title", current: "The line being sung", next: "The next line")
        lyric.lines = ["The line being sung", "The next line"]
        lyric.focus = 0
        return MusicEntry(date: .now,
                          playing: NowPlaying(app: .apple, appName: "Apple Music", title: "Song title", artist: "Artist", album: "",
                                              duration: 200, position: 60, measured: .now, playing: true, artwork: nil),
                          style: LyricAppearance(), preferred: .apple, notice: nil, lyric: lyric)
    }

    func getSnapshot(in context: Context, completion: @escaping (MusicEntry) -> Void) {
        if context.isPreview { completion(placeholder(in: context)); return }
        let family = context.family
        let size = context.displaySize
        let fallback = placeholder(in: context)
        Task { @MainActor in completion(await Self.entries(family: family, size: size).first ?? fallback) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MusicEntry>) -> Void) {
        let family = context.family
        let size = context.displaySize
        Task { @MainActor in
            let entries = await Self.entries(family: family, size: size)
            // Refresh when the song should end, in case the app could not report the next one.
            var policy = TimelineReloadPolicy.never
            if let now = entries.first?.playing, now.playing, now.duration > 0 {
                policy = .after(now.measured.addingTimeInterval(max(15, now.duration - now.position + 2)))
            }
            completion(Timeline(entries: entries, policy: policy))
        }
    }

    @MainActor
    private static func entries(family: WidgetFamily, size: CGSize) async -> [MusicEntry] {
        var base = load()
        // Cover missing (streamed Apple Music songs, or no App Group): ask the iTunes catalogue.
        if var playing = base.playing, playing.artwork == nil, !playing.title.isEmpty {
            playing.artwork = await WidgetDirect.artwork(title: playing.title, artist: playing.artist)
            base.playing = playing
        }
        guard family == .systemMedium || family == .systemLarge else { return [base] }
        let now = Date()
        var plan = lyricPlan(for: base.playing)
        if plan == nil, base.playing?.app == nil || base.playing?.app == .apple {
            // The app's lyrics did not reach the widget: look them up here, like the Lyrics widget does.
            plan = await WidgetDirect.applePlan()
        }
        if let plan {
            // Lyrics take the right half (medium) or the lower part (large).
            let width = family == .systemMedium ? max(80, size.width * 0.58 - 20) : max(120, size.width - 32)
            let height = family == .systemMedium ? max(40, size.height - 24) : max(40, size.height * 0.38)
            let rows = max(1, Int(height / ceil(base.style.font().lineHeight + 2)))
            let paged = plan.presented(style: base.style, width: width, rows: rows)
            return ([now] + paged.remainingDates(after: now)).map { date in
                var entry = base
                entry.date = date
                var state = paged.display(at: date, layout: base.style.layout)
                state.style = base.style
                entry.lyric = state
                return entry
            }
        }
        var entry = base
        if let data = SharedStore.data(forKey: SharedStore.lyricStateKey),
           let state = try? JSONDecoder().decode(LyricActivity.ContentState.self, from: data) {
            entry.lyric = state
        }
        return [entry]
    }

    /// The shared lyric plan, if it belongs to the song that is playing.
    @MainActor
    private static func lyricPlan(for playing: NowPlaying?) -> LyricPlan? {
        guard let data = SharedStore.data(forKey: LyricPlan.key),
              let plan = try? JSONDecoder().decode(LyricPlan.self, from: data) else { return nil }
        if let playing, !playing.title.isEmpty, plan.title != String(playing.title.prefix(90)) { return nil }
        return plan
    }

    @MainActor
    private static func load() -> MusicEntry {
        var source = "the app bridge"
        var playing = SharedStore.data(forKey: NowPlaying.key).flatMap { try? JSONDecoder().decode(NowPlaying.self, from: $0) }
        if playing == nil, let direct = appleDirect() {
            playing = direct
            source = "Apple Music directly"
        }
        if playing == nil { source = "nothing" }
        let preferred = SharedStore.text(forKey: Preferences.serviceKey).flatMap(MusicService.init(rawValue:)) ?? Preferences.selection
        SharedStore.setWidgetNote("Now Playing widget read " + source + " via " + SharedStore.channel.rawValue + " at " + clock.string(from: Date()))
        return MusicEntry(date: .now, playing: playing, style: LyricAppearance.decode(SharedStore.data(forKey: LyricAppearance.key)),
                          preferred: preferred, notice: SharedStore.text(forKey: Preferences.noticeKey), lyric: nil)
    }

    /// Fallback when the app has not shared anything yet: ask Apple Music from the extension.
    @MainActor
    private static func appleDirect() -> NowPlaying? {
        guard MPMediaLibrary.authorizationStatus() == .authorized else { return nil }
        let player = MPMusicPlayerController.systemMusicPlayer
        guard let item = player.nowPlayingItem, let title = item.title else { return nil }
        let time = player.currentPlaybackTime
        return NowPlaying(app: .apple, appName: "Apple Music", title: title, artist: item.artist ?? "",
                          album: item.albumTitle ?? "", duration: item.playbackDuration,
                          position: time.isFinite ? max(0, time) : 0, measured: .now,
                          playing: player.playbackState == .playing,
                          artwork: item.artwork?.image(at: CGSize(width: 240, height: 240))?.jpegData(compressionQuality: 0.75))
    }
}

struct NowPlayingCard: View {
    let entry: MusicEntry
    @Environment(\.widgetFamily) var family
    @Environment(\.colorScheme) var scheme

    private var dark: Bool { entry.style.isDark(systemDark: scheme == .dark) }
    private var ink: Color { dark ? .white : .black }
    private var app: MusicService? { entry.playing?.app ?? entry.preferred }
    private var accent: Color { app?.tint ?? ink }
    private var controllable: Bool {
        guard let playing = entry.playing, !playing.title.isEmpty else { return false }
        return playing.app == .apple || playing.app == .spotify
    }

    var body: some View {
        Group {
            switch family {
            case .systemMedium: medium
            case .systemLarge: large
            default: small
            }
        }
        .foregroundStyle(ink)
        .containerBackground(for: .widget) { CardBackdrop(style: entry.style) }
    }

    // MARK: Layouts

    private var small: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .top) {
                cover(50)
                Spacer(minLength: 4)
                Image(systemName: app?.icon ?? "music.note.list").font(.caption.bold()).foregroundStyle(accent)
            }
            details(titleFont: .subheadline.weight(.semibold), center: false)
            Spacer(minLength: 0)
            footer
        }
    }

    /// Player on the left, lyrics on the right.
    private var medium: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top) {
                    cover(52)
                    Spacer(minLength: 2)
                    Image(systemName: app?.icon ?? "music.note.list").font(.caption2.bold()).foregroundStyle(accent)
                }
                details(titleFont: .caption.weight(.semibold), center: false)
                Spacer(minLength: 0)
                progress
                footer
            }
            .frame(width: 128)
            Rectangle().fill(ink.opacity(0.15)).frame(width: 1)
            lyrics
        }
    }

    /// Cover, song bar, player, then lyrics.
    private var large: some View {
        VStack(spacing: 8) {
            cover(118)
            details(titleFont: .headline, center: true)
            progress
            footer
            Rectangle().fill(ink.opacity(0.15)).frame(height: 1)
            lyrics
        }
    }

    // MARK: Pieces

    @ViewBuilder
    private var lyrics: some View {
        if let lyric = entry.lyric {
            let shown = lyric.visible
            LyricLinesView(lines: shown.lines, focus: shown.focus, style: entry.style, dark: dark)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        } else {
            Text("Lyrics appear here when a song with synced lyrics plays.")
                .font(.caption).opacity(0.7).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func details(titleFont: Font, center: Bool) -> some View {
        let alignment: HorizontalAlignment = center ? .center : .leading
        VStack(alignment: alignment, spacing: 2) {
            if let playing = entry.playing, !playing.title.isEmpty {
                Text(verbatim: playing.title).font(titleFont).lineLimit(2).minimumScaleFactor(0.6)
                if !playing.artist.isEmpty {
                    Text(verbatim: playing.artist).font(.caption).opacity(0.72).lineLimit(1).minimumScaleFactor(0.6)
                }
            } else if let playing = entry.playing {
                Text("Playing in " + playing.appName).font(titleFont).lineLimit(2).minimumScaleFactor(0.6)
                Text("This app does not share song details.").font(.caption2).opacity(0.72).lineLimit(2).minimumScaleFactor(0.7)
            } else {
                Text("Nothing playing").font(titleFont).lineLimit(1).minimumScaleFactor(0.6)
                Text("Play music in " + (entry.preferred?.name ?? "Apple Music, Spotify or YouTube Music") + ".")
                    .font(.caption2).opacity(0.72).lineLimit(3).minimumScaleFactor(0.7)
            }
        }
        .multilineTextAlignment(center ? .center : .leading)
        .frame(maxWidth: .infinity, alignment: center ? .center : .leading)
    }

    @ViewBuilder
    private var progress: some View {
        if let playing = entry.playing, playing.duration > 0, !playing.title.isEmpty {
            if playing.playing {
                let start = playing.measured.addingTimeInterval(-playing.position)
                ProgressView(timerInterval: start...start.addingTimeInterval(playing.duration), countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .tint(accent)
            } else {
                ProgressView(value: min(playing.position, playing.duration), total: playing.duration).tint(accent)
            }
        }
    }

    @ViewBuilder
    private var footer: some View {
        if let notice = entry.notice, !notice.isEmpty {
            Text(verbatim: notice).font(.caption2).lineLimit(2).minimumScaleFactor(0.7)
        }
        if controllable {
            HStack(spacing: 0) {
                control(.previous, icon: "backward.fill", label: "Previous song")
                control(.toggle, icon: entry.playing?.playing == true ? "pause.fill" : "play.fill", label: "Play or pause")
                control(.next, icon: "forward.fill", label: "Next song")
            }
        }
    }

    @ViewBuilder
    private func cover(_ size: CGFloat) -> some View {
        if let data = entry.playing?.artwork, let image = UIImage(data: data) {
            Image(uiImage: image).resizable().scaledToFill()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.16, style: .continuous))
        } else {
            RoundedRectangle(cornerRadius: size * 0.16, style: .continuous)
                .fill(accent.opacity(0.25))
                .frame(width: size, height: size)
                .overlay { Image(systemName: app?.icon ?? "music.note").font(.system(size: size * 0.38, weight: .semibold)).foregroundStyle(accent) }
        }
    }

    private func control(_ action: TransportAction, icon: String, label: String) -> some View {
        Button(intent: MusicCommand(action)) {
            Image(systemName: icon).font(.body.bold()).frame(maxWidth: .infinity, minHeight: 28)
        }
        .buttonStyle(.plain).accessibilityLabel(Text(label))
    }
}

struct NowPlayingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Preferences.widgetKind, provider: MusicProvider()) { entry in
            NowPlayingCard(entry: entry)
        }
        .configurationDisplayName("Now Playing")
        .description("Player with cover art, plus lyrics in the medium and large sizes. Apple Music, Spotify or YouTube Music is detected automatically.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main
struct NadaWidgets: WidgetBundle {
    var body: some Widget {
        NowPlayingWidget()
        LyricsWidget()
        LyricsActivityWidget()
    }
}
