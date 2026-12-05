import Foundation
import AVFoundation
import MediaPlayer
import MusicKit
import UIKit
import WidgetKit

/// Works out which app is playing (Apple Music, Spotify, or another app such as
/// YouTube Music) and hands title, artist and cover art to the Now Playing widget.
@MainActor
final class NowPlayingHub: ObservableObject {
    static let shared = NowPlayingHub()

    @Published private(set) var current: NowPlaying?
    /// Set while a Spotify lyric session runs, so Spotify is asked more often.
    var spotifyFast = false
    private var task: Task<Void, Never>?
    private var published: NowPlaying?
    private var artworkItem: UInt64 = 0
    private var artworkData: Data?
    private var artworkTask: Task<Void, Never>?

    var running: Bool { task != nil }

    func start() {
        guard task == nil else { return }
        if MPMediaLibrary.authorizationStatus() == .authorized {
            MPMusicPlayerController.systemMusicPlayer.beginGeneratingPlaybackNotifications()
        }
        task = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.tick()
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    func tick() async {
        let now = Date()
        let player = MPMusicPlayerController.systemMusicPlayer
        let appleAllowed = MPMediaLibrary.authorizationStatus() == .authorized
        let appleItem = appleAllowed ? player.nowPlayingItem : nil
        var found: NowPlaying?
        if appleAllowed, player.playbackState == .playing, let item = appleItem, item.title != nil {
            found = apple(item, playing: true, now: now)
        }
        let spotify = SpotifyClient.shared
        if found == nil, spotify.connected {
            let interval: TimeInterval = spotifyFast ? 2 : (current?.app == .spotify ? 3 : 5)
            if now.timeIntervalSince(spotify.lastPoll) >= interval { await spotify.refreshState() }
            if let state = spotify.state, state.playing { found = Self.spotify(state, artwork: spotify.artwork, now: now) }
        }
        if found == nil, AVAudioSession.sharedInstance().isOtherAudioPlaying {
            // YouTube Music (and Spotify without a connection) do not share what they play.
            let guess = Preferences.selection.flatMap { $0 == .apple ? nil : $0 }
            found = NowPlaying(app: guess, appName: guess?.name ?? "Another app", title: "", artist: "", album: "",
                               duration: 0, position: 0, measured: now, playing: true, artwork: nil)
        }
        if found == nil {
            // Nothing plays: keep showing the last song, paused.
            if var last = current {
                if last.playing {
                    last.position = last.seconds(at: now)
                    last.measured = now
                    last.playing = false
                }
                found = last
            } else if let item = appleItem, item.title != nil {
                found = apple(item, playing: false, now: now)
            } else if let state = spotify.state {
                found = Self.spotify(state, artwork: spotify.artwork, now: now)
            }
        }
        if current != found { current = found }
        publishIfNeeded(found, now: now)
    }

    private func apple(_ item: MPMediaItem, playing: Bool, now: Date) -> NowPlaying {
        if item.persistentID != artworkItem {
            artworkItem = item.persistentID
            artworkData = Self.mediaArtwork(item)
            if artworkData == nil { loadMissingArtwork(for: item.persistentID, title: item.title ?? "", artist: item.artist ?? "") }
        }
        let time = MPMusicPlayerController.systemMusicPlayer.currentPlaybackTime
        return NowPlaying(app: .apple, appName: "Apple Music", title: item.title ?? "", artist: item.artist ?? "",
                          album: item.albumTitle ?? "", duration: item.playbackDuration,
                          position: time.isFinite ? max(0, time) : 0, measured: now, playing: playing, artwork: artworkData)
    }

    private static func mediaArtwork(_ item: MPMediaItem) -> Data? {
        guard let artwork = item.artwork else { return nil }
        let bounds = artwork.bounds.size
        let size = bounds.width > 0 && bounds.height > 0 ? bounds : CGSize(width: 240, height: 240)
        guard let image = artwork.image(at: size) ?? artwork.image(at: CGSize(width: 240, height: 240)) else { return nil }
        return (image.preparingThumbnail(of: CGSize(width: 240, height: 240)) ?? image).jpegData(compressionQuality: 0.75)
    }

    /// Songs streamed from Apple Music often have no MediaPlayer artwork. Try MusicKit's
    /// artwork URL, then the public iTunes Search API (no account needed).
    private func loadMissingArtwork(for id: UInt64, title: String, artist: String) {
        artworkTask?.cancel()
        var kitURL: URL?
        if MusicAuthorization.currentStatus == .authorized,
           let url = SystemMusicPlayer.shared.queue.currentEntry?.artwork?.url(width: 240, height: 240),
           url.scheme == "https" || url.scheme == "http" {
            kitURL = url
        }
        artworkTask = Task { [weak self] in
            var data: Data?
            if let kitURL, let download = try? await URLSession.shared.data(from: kitURL) { data = Self.thumbnail(download.0) }
            if data == nil { data = await Self.storeArtwork(title: title, artist: artist) }
            guard let self, self.artworkItem == id, let data else { return }
            self.artworkData = data
            await self.tick()
        }
    }

    private static func thumbnail(_ data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        return (image.preparingThumbnail(of: CGSize(width: 240, height: 240)) ?? image).jpegData(compressionQuality: 0.75)
    }

    private struct StoreReply: Decodable {
        struct Item: Decodable {
            let trackName: String?
            let artistName: String?
            let artworkUrl100: String?
        }
        let results: [Item]
    }

    private static func storeArtwork(title: String, artist: String) async -> Data? {
        guard !title.isEmpty else { return nil }
        var parts = URLComponents(string: "https://itunes.apple.com/search")!
        parts.queryItems = [.init(name: "term", value: title + " " + artist), .init(name: "entity", value: "song"),
                            .init(name: "limit", value: "8"),
                            .init(name: "country", value: Locale.current.region?.identifier ?? "US")]
        guard let url = parts.url,
              let reply = try? await URLSession.shared.data(from: url),
              let found = try? JSONDecoder().decode(StoreReply.self, from: reply.0) else { return nil }
        let wanted = artist.lowercased()
        let match = found.results.first { item in
            guard let name = item.artistName?.lowercased(), !wanted.isEmpty else { return false }
            return name.contains(wanted) || wanted.contains(name)
        } ?? found.results.first
        guard let small = match?.artworkUrl100,
              let big = URL(string: small.replacingOccurrences(of: "100x100bb", with: "300x300bb")),
              let image = try? await URLSession.shared.data(from: big) else { return nil }
        return thumbnail(image.0)
    }

    private static func spotify(_ state: SpotifyState, artwork: Data?, now: Date) -> NowPlaying {
        NowPlaying(app: .spotify, appName: "Spotify", title: state.title, artist: state.artist, album: state.album,
                   duration: state.duration, position: state.position(at: now), measured: now,
                   playing: state.playing, artwork: artwork)
    }

    /// Hands the song to the widget when something a person would notice changed.
    private func publishIfNeeded(_ next: NowPlaying?, now: Date) {
        let old = published
        var changed = old?.app != next?.app
        if old?.appName != next?.appName { changed = true }
        if old?.title != next?.title { changed = true }
        if old?.artist != next?.artist { changed = true }
        if old?.playing != next?.playing { changed = true }
        let hadArtwork = old?.artwork != nil
        let hasArtwork = next?.artwork != nil
        if hadArtwork != hasArtwork { changed = true }
        if !changed, let old, let next, next.playing, abs(old.seconds(at: now) - next.position) > 3 { changed = true }
        guard changed else { return }
        published = next
        SharedStore.set(next.flatMap { try? JSONEncoder().encode($0) }, forKey: NowPlaying.key)
        WidgetCenter.shared.reloadTimelines(ofKind: Preferences.widgetKind)
    }

    // MARK: Controls from the widget

    func control(_ action: TransportAction) async throws {
        if current?.app == .spotify, SpotifyClient.shared.connected {
            await SpotifyClient.shared.control(action)
        } else {
            let access = MPMediaLibrary.authorizationStatus()
            Preferences.defaults.set(access.rawValue, forKey: Preferences.accessKey)
            guard access == .authorized else {
                throw SpotifyProblem("To control Apple Music, allow Music access in NadaDrive on the iPhone.")
            }
            let player = MPMusicPlayerController.systemMusicPlayer
            if player.playbackState != .playing && player.nowPlayingItem == nil && player.indexOfNowPlayingItem == NSNotFound {
                throw SpotifyProblem("Choose a song in the Music app first.")
            }
            switch action {
            case .previous: player.skipToPreviousItem()
            case .next: player.skipToNextItem()
            case .toggle:
                if player.playbackState == .playing { player.pause() } else { player.play() }
            }
            try? await Task.sleep(nanoseconds: 350_000_000)
        }
        await tick()
    }
}
