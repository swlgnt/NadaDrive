import SwiftUI
import UIKit
import ActivityKit
import AVFoundation
import AVKit
import CoreLocation
import MediaPlayer
import MusicKit
import WidgetKit

enum LyricsSource: String, CaseIterable {
    case apple = "Apple Music"
    case spotify = "Spotify"
    case external = "Manual timing"
    case file = "Audio file"

    /// Sources whose song and position NadaDrive reads by itself.
    var follows: Bool { self == .apple || self == .spotify }
}

/// Optional backup that keeps the process alive through location updates
/// (blue indicator in the status bar). Only used when the person turns it on.
@MainActor
final class LocationKeeper: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private(set) var running = false

    func start() {
        guard !running else { return }
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
        manager.distanceFilter = kCLDistanceFilterNone
        manager.pausesLocationUpdatesAutomatically = false
        manager.showsBackgroundLocationIndicator = true
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        manager.allowsBackgroundLocationUpdates = true
        manager.startUpdatingLocation()
        running = true
    }

    func stop() {
        guard running else { return }
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        running = false
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {}
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

/// Keeps NadaDrive running while the iPhone is locked or another app is in front.
/// Without it, iOS suspends the app a few seconds after it leaves the foreground
/// (Apple Music mode plays no audio of its own), so the lyric loop stops and the
/// Live Activity freezes until the app is opened again.
/// It renders an inaudible signal through a mixable playback session: Apple Music
/// keeps playing, keeps the Now Playing card, and is never interrupted.
@MainActor
final class BackgroundKeeper {
    private var engine: AVAudioEngine?
    private var observers: [NSObjectProtocol] = []
    private let location = LocationKeeper()
    private(set) var active = false
    var onEvent: ((String) -> Void)?
    var useLocation = false {
        didSet {
            guard active else { return }
            if useLocation { location.start() } else { location.stop() }
        }
    }

    var running: Bool { active && engine?.isRunning == true }

    func start() throws {
        if running { return }
        active = true
        if observers.isEmpty { observe() }
        if useLocation { location.start() }
        do {
            try run()
            onEvent?("Background keeper on" + (useLocation ? " (+ location)" : ""))
        } catch {
            onEvent?("Background keeper FAILED: " + error.localizedDescription)
            throw error
        }
    }

    func stop() {
        guard active else { return }
        active = false
        engine?.stop()
        engine = nil
        location.stop()
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
        try? AVAudioSession.sharedInstance().setActive(false)
        onEvent?("Background keeper off")
    }

    /// Restart after an interruption, a route change (connecting CarPlay or Bluetooth),
    /// or when the app returns to the foreground.
    func revive(_ why: String) {
        guard active, engine?.isRunning != true else { return }
        do {
            try run()
            onEvent?("Keeper restarted (" + why + ")")
        } catch {
            onEvent?("Keeper could not restart (" + why + "): " + error.localizedDescription)
        }
    }

    private func run() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try session.setActive(true)
        engine?.stop()
        let engine = AVAudioEngine()
        let rate = session.sampleRate > 0 ? session.sampleRate : 44_100
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2) else { return }
        let source = Self.whisper(format: format)
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        engine.prepare()
        try engine.start()
        self.engine = engine
    }

    /// About −120 dBFS: inaudible, but not digital zero, so the output is never
    /// treated as an idle stream. Built outside the main actor because the render
    /// block runs on the real-time audio thread.
    nonisolated private static func whisper(format: AVAudioFormat) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { _, _, frameCount, list in
            for buffer in UnsafeMutableAudioBufferListPointer(list) {
                guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                let count = min(Int(frameCount), Int(buffer.mDataByteSize) / MemoryLayout<Float>.size)
                for index in 0..<count { data[index] = index & 1 == 0 ? 1e-6 : -1e-6 }
            }
            return noErr
        }
    }

    private func observe() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let began = raw.flatMap(AVAudioSession.InterruptionType.init(rawValue:)) == .began
            Task { @MainActor in
                guard let self else { return }
                if began {
                    self.onEvent?("Audio interrupted (call, Siri or another app)")
                } else {
                    self.engine?.stop()
                    self.revive("interruption ended")
                }
            }
        })
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                // The engine stops itself after a route change and must be rebuilt.
                self?.engine?.stop()
                self?.revive("audio route changed")
            }
        })
        observers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.engine = nil
                self?.revive("audio services reset")
            }
        })
        observers.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.revive("app opened") }
        })
    }
}

@MainActor
final class LyricsSession: ObservableObject {
    static let shared = LyricsSession()

    @Published private(set) var message = ""
    @Published private(set) var card: LyricActivity.ContentState?
    @Published private(set) var running = false
    @Published private(set) var paused = false
    @Published private(set) var activityMessage = ""
    @Published private(set) var watching = false
    /// The song that is playing without synced lyrics, so the person can add an LRC for it.
    @Published private(set) var missingSong: LyricSong?
    private var relookup = false
    @Published private(set) var diagnostics: [String] = UserDefaults.standard.stringArray(forKey: LyricsSession.diagKey) ?? []
    private(set) var mode = LyricsSource.apple
    private var task: Task<Void, Never>?
    private var watcher: Task<Void, Never>?
    private var watcherToken = UUID()
    private var activity: Activity<LyricActivity>?
    private var filePlayer: AVAudioPlayer?
    private var ownsAudioSession = false
    private let keeper = BackgroundKeeper()
    private let hub = NowPlayingHub.shared
    private let spotify = SpotifyClient.shared
    private var plan: LyricPlan?
    private var lastSent: LyricActivity.ContentState?
    private var seekRevision = 0
    private var sessionID = UUID()
    private var armCooldown = Date.distantPast

    // Background bookkeeping for followed players.
    private var idleSince: Date?
    private var lastRaw: (value: Double, at: Date)?
    private var frozen = false
    private var lastBeat = Date.distantPast
    private var overrunNoted = false

    private static let diagKey = "lyrics.diagnostics"
    private static let followKey = "lyrics.autoFollow"
    private static let locationKey = "lyrics.locationBackup"
    private static let stateKey = SharedStore.lyricStateKey
    /// A followed player paused or stopped this long ends the lyric session automatically.
    private static let idleEnd: TimeInterval = 120
    /// Waiting this long without any music stops the background keeper.
    private static let watchLimit: TimeInterval = 30 * 60

    @Published var autoFollow = UserDefaults.standard.object(forKey: LyricsSession.followKey) as? Bool ?? true {
        didSet {
            guard autoFollow != oldValue else { return }
            UserDefaults.standard.set(autoFollow, forKey: Self.followKey)
            note(autoFollow ? "Follow automatically: ON" : "Follow automatically: OFF")
            if autoFollow { arm(reason: "switched on") } else { disarm() }
        }
    }

    @Published var useLocation = UserDefaults.standard.bool(forKey: LyricsSession.locationKey) {
        didSet {
            guard useLocation != oldValue else { return }
            UserDefaults.standard.set(useLocation, forKey: Self.locationKey)
            keeper.useLocation = useLocation
            note(useLocation ? "Location backup: ON" : "Location backup: OFF")
        }
    }

    var keeperRunning: Bool { keeper.running }

    @Published var style = LyricAppearance.load(from: UserDefaults.standard) {
        didSet {
            guard style != oldValue, let data = try? JSONEncoder().encode(style) else { return }
            UserDefaults.standard.set(data, forKey: LyricAppearance.key)
            SharedStore.set(data, forKey: LyricAppearance.key)
            displayPlan = nil
            lastSent = nil
            seekRevision += 1
            if let card { var restyled = card; restyled.style = style; self.card = restyled }
            WidgetCenter.shared.reloadAllTimelines()
            if movieWanted { prepareMovie() }
        }
    }
    @Published private(set) var moviePlayer: AVPlayer?
    @Published private(set) var movieMessage = ""
    private var displayPlan: LyricPlan?
    private var movieWanted = false
    private var movieTask: Task<Void, Never>?
    private var movieURL: URL?
    private var movieNeedsAlignment = false
    private var fileURL: URL?
    private var sessionSong: LyricSong?
    private var didRestore = false
    private var mixedSession = false
    private static let checkpoint = "lyrics.resume.14"

    private struct Saved: Codable {
        var plan: LyricPlan
        var mode: String
        var title: String
        var artist: String
        var audio: URL?
    }

    init() {
        activity = Activity<LyricActivity>.activities.first
        keeper.useLocation = useLocation
        keeper.onEvent = { [weak self] text in self?.note(text) }
        if let data = try? JSONEncoder().encode(style) { SharedStore.set(data, forKey: LyricAppearance.key) }
        note("Widget bridge: " + SharedStore.description)
    }

    // MARK: Diagnostics

    private static let clock: DateFormatter = {
        let format = DateFormatter()
        format.dateFormat = "HH:mm:ss"
        return format
    }()

    func note(_ text: String) {
        diagnostics.append(Self.clock.string(from: Date()) + "  " + text)
        if diagnostics.count > 150 { diagnostics.removeFirst(diagnostics.count - 150) }
        UserDefaults.standard.set(diagnostics, forKey: Self.diagKey)
    }

    func clearDiagnostics() {
        diagnostics = []
        UserDefaults.standard.removeObject(forKey: Self.diagKey)
    }

    func phaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .background:
            note("App in background / screen locked" + (keeper.running ? " — keeper on" : " — keeper NOT on"))
            savePosition()
            if !keeper.running { hub.stop() }
        case .active:
            note("App opened")
            hub.start()
            arm(reason: "app opened")
        default: break
        }
    }

    private var inBackground: Bool { UIApplication.shared.applicationState == .background }

    // MARK: Automatic following

    private var appleAllowed: Bool { MPMediaLibrary.authorizationStatus() == .authorized }

    private var appleIsPlaying: Bool {
        guard appleAllowed else { return false }
        let player = MPMusicPlayerController.systemMusicPlayer
        return player.playbackState == .playing && player.nowPlayingItem?.title != nil
    }

    private var spotifyIsPlaying: Bool { spotify.connected && spotify.state?.playing == true }

    /// Waits for Apple Music or Spotify to play and starts the lyric session by itself.
    /// Also creates the Live Activity right away, because iOS only allows a new
    /// Live Activity while NadaDrive is in front (or running an intent).
    func arm(reason: String) {
        guard autoFollow, !running, watcher == nil, appleAllowed || spotify.connected else { return }
        if appleAllowed { MPMusicPlayerController.systemMusicPlayer.beginGeneratingPlaybackNotifications() }
        try? keeper.start()
        hub.start()
        watching = true
        note("Waiting for music (" + reason + ")")
        show(.init(title: "NadaDrive",
                   current: appleIsPlaying || spotifyIsPlaying ? "Reading the song…" : "Lyrics start automatically when Apple Music or Spotify plays.",
                   next: "", style: style))
        let token = UUID()
        watcherToken = token
        watcher = Task { [weak self] in
            let began = Date()
            var beat = Date.distantPast
            while !Task.isCancelled {
                guard let self else { return }
                if self.running { break }
                if self.inBackground && Date().timeIntervalSince(beat) >= 30 {
                    beat = Date()
                    self.note("Alive in background · waiting for music" + (self.keeper.running ? " · keeper ✓" : " · keeper ✗"))
                }
                if Date() >= self.armCooldown {
                    let source: LyricsSource? = self.appleIsPlaying ? .apple : (self.spotifyIsPlaying ? .spotify : nil)
                    if let source {
                        self.watcher = nil
                        self.watching = false
                        self.note(source.rawValue + " is playing → lyrics started automatically")
                        self.start(mode: source, title: "", artist: "", offset: 0, lrc: "", audioFile: nil)
                        return
                    }
                }
                if Date().timeIntervalSince(began) > Self.watchLimit {
                    self.note("30 minutes without music → stopped waiting")
                    self.watcher = nil
                    self.watching = false
                    self.endActivity()
                    self.keeper.stop()
                    self.hub.stop()
                    return
                }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
            if self?.watcherToken == token {
                self?.watcher = nil
                self?.watching = false
            }
        }
    }

    private func disarm() {
        watcher?.cancel()
        watcher = nil
        watching = false
        if !running {
            endActivity()
            keeper.stop()
        }
    }

    /// Called by the Sync button on the Live Activity and when NadaDrive is woken by an intent.
    func resync(reason: String) {
        note("Sync requested (" + reason + ")")
        hub.start()
        if running {
            if mode != .file { try? keeper.start() }
            frozen = false
            lastRaw = nil
            seekRevision += 1
            if mode == .spotify { Task { await spotify.refreshState() } }
        } else {
            arm(reason: reason)
        }
    }

    // MARK: Restore

    func restoreIfNeeded() {
        guard !didRestore else { return }
        didRestore = true
        guard !running, let data = UserDefaults.standard.data(forKey: Self.checkpoint),
              let saved = try? JSONDecoder().decode(Saved.self, from: data),
              let source = LyricsSource(rawValue: saved.mode) else { return }
        if source == .file {
            // The process that owned AVAudioPlayer ended. Only resume on demand.
            var frozenPlan = saved.plan
            frozenPlan.playing = false
            if let encoded = try? JSONEncoder().encode(frozenPlan) { SharedStore.set(encoded, forKey: LyricPlan.key) }
            WidgetCenter.shared.reloadTimelines(ofKind: LyricPlan.widgetKind)
            resumableFile = saved.audio != nil && FileManager.default.fileExists(atPath: saved.audio?.path ?? "")
            message = resumableFile ? "The audio file can continue from where it stopped." : "Choose the audio file again to continue."
            return
        }
        if source.follows { return } // automatic following picks up the current song
        let pos = saved.plan.seconds(at: .now)
        if pos >= saved.plan.duration { stop(); return }
        start(mode: source, title: saved.title, artist: saved.artist, offset: pos, lrc: "", audioFile: nil, restored: saved.plan)
    }

    @Published private(set) var resumableFile = false
    func resumeFile() {
        guard let data = UserDefaults.standard.data(forKey: Self.checkpoint),
              let saved = try? JSONDecoder().decode(Saved.self, from: data), let url = saved.audio else { return }
        start(mode: .file, title: saved.title, artist: saved.artist, offset: saved.plan.position,
              lrc: "", audioFile: url, restored: saved.plan)
    }

    func savePosition() {
        guard var snapshot = plan, let song = sessionSong else { return }
        let now = Date()
        snapshot.position = mode == .external ? snapshot.seconds(at: now) : playbackPosition
        snapshot.measured = now
        snapshot.playing = isPlaying
        let saved = Saved(plan: snapshot, mode: mode.rawValue, title: song.title, artist: song.artist, audio: fileURL)
        if let data = try? JSONEncoder().encode(saved) { UserDefaults.standard.set(data, forKey: Self.checkpoint) }
    }

    // MARK: Picture in Picture

    func prepareMovie() {
        guard let plan else { return }
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            movieMessage = "Picture in Picture is not available on this device."
            return
        }
        movieWanted = true
        movieTask?.cancel()
        movieMessage = "Preparing floating lyrics…"
        let style = self.style
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("NadaLyrics-" + UUID().uuidString + ".mov")
        movieTask = Task {
            do {
                try await LyricMovie.write(plan: plan, style: style, to: url)
                try Task.checkCancellation()
                guard let current = self.plan else { throw CancellationError() }
                if mode != .file {
                    let audio = AVAudioSession.sharedInstance()
                    try audio.setCategory(.playback, mode: .default, options: [.mixWithOthers])
                    try audio.setActive(true)
                    mixedSession = true
                }
                let previous = movieURL
                let item = AVPlayerItem(url: url)
                let player = moviePlayer ?? AVPlayer()
                player.isMuted = true
                player.preventsDisplaySleepDuringVideoPlayback = false
                player.replaceCurrentItem(with: item)
                moviePlayer = player
                movieURL = url
                movieNeedsAlignment = true
                player.seek(to: CMTime(seconds: current.seconds(at: .now), preferredTimescale: 1000),
                            toleranceBefore: .zero, toleranceAfter: .zero, completionHandler: { _ in })
                if current.playing { player.play() }
                if let previous { try? FileManager.default.removeItem(at: previous) }
                movieMessage = "Tap the Picture in Picture button on the video, then go to the Home Screen."
            } catch {
                try? FileManager.default.removeItem(at: url)
                if !Task.isCancelled { movieMessage = error.localizedDescription }
            }
        }
    }

    private func alignMovie(_ current: LyricPlan, force: Bool) {
        guard let player = moviePlayer, player.currentItem?.status == .readyToPlay else { return }
        let pos = current.seconds(at: .now)
        let time = player.currentTime().seconds
        if force || movieNeedsAlignment || (time.isFinite && abs(pos - time) > 0.35) {
            movieNeedsAlignment = false
            player.seek(to: CMTime(seconds: pos, preferredTimescale: 1000), toleranceBefore: .zero, toleranceAfter: .zero)
        }
        if current.playing && player.rate == 0 { player.play() }
        if !current.playing && player.rate != 0 { player.pause() }
    }

    private func clearMovie() {
        movieTask?.cancel()
        movieTask = nil
        moviePlayer?.pause()
        moviePlayer?.replaceCurrentItem(with: nil)
        moviePlayer = nil
        if let movieURL { try? FileManager.default.removeItem(at: movieURL) }
        movieURL = nil
        movieMessage = ""
        if mixedSession {
            // The keeper shares this session; deactivating it would let iOS suspend the app.
            if !keeper.active {
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            }
            mixedSession = false
        }
    }

    var fileControlsAvailable: Bool { mode == .file && plan != nil }
    func toggleFile() {
        guard let filePlayer else { return }
        if filePlayer.isPlaying { filePlayer.pause() } else { filePlayer.play() }
    }

    var manualControlsAvailable: Bool { mode == .external && plan != nil }

    // MARK: Session lifecycle

    /// Ends everything: the session, the Live Activity, automatic following until
    /// NadaDrive is opened again, and the background keeper.
    func stop() {
        watcher?.cancel()
        watcher = nil
        watching = false
        reset(ending: true)
        keeper.stop()
        hub.spotifyFast = false
        if inBackground { hub.stop() }
    }

    private func endActivity() {
        if let old = activity {
            Task { await old.end(nil, dismissalPolicy: .immediate) }
            note("Live Activity ended")
        }
        activity = nil
        updateWorker?.cancel()
        updateWorker = nil
        pendingUpdate = nil
        SharedStore.set(nil, forKey: Self.stateKey)
        WidgetCenter.shared.reloadTimelines(ofKind: LyricPlan.widgetKind)
    }

    /// The player stopped for a while (or another one started): end the lyric session but
    /// keep the Live Activity and the keeper, so the next song starts the lyrics again.
    private func endAutomatically(_ why: String, cooldown: TimeInterval = 3) {
        reset(ending: true, keepActivity: true)
        message = why
        armCooldown = Date().addingTimeInterval(cooldown)
        arm(reason: "session ended")
    }

    private func reset(ending: Bool, keepActivity: Bool = false) {
        didRestore = true
        clearMovie()
        movieWanted = false
        resumableFile = false
        sessionSong = nil
        displayPlan = nil
        if ending { UserDefaults.standard.removeObject(forKey: Self.checkpoint) }
        sessionID = UUID()
        task?.cancel()
        task = nil
        filePlayer?.stop()
        filePlayer = nil
        if ownsAudioSession {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            ownsAudioSession = false
        }
        updateWorker?.cancel()
        updateWorker = nil
        pendingUpdate = nil
        if ending && !keepActivity { endActivity() }
        plan = nil
        card = nil
        missingSong = nil
        lastSent = nil
        paused = false
        running = false
        message = ""
        activityMessage = ""
        idleSince = nil
        lastRaw = nil
        frozen = false
        overrunNoted = false
        widgetPlan = nil
        if ending {
            SharedStore.set(nil, forKey: LyricPlan.key)
            WidgetCenter.shared.reloadTimelines(ofKind: LyricPlan.widgetKind)
        }
    }

    func start(mode: LyricsSource, title: String, artist: String, offset: Double, lrc: String, audioFile: URL?, restored: LyricPlan? = nil) {
        watcher?.cancel()
        watcher = nil
        watching = false
        // Reuse the existing Live Activity: a new one cannot be created while locked.
        reset(ending: restored == nil, keepActivity: true)
        self.mode = mode
        self.fileURL = audioFile
        running = true
        message = "Reading the song…"
        if mode == .file {
            // File mode keeps the app alive with its own AVAudioPlayer and session.
            keeper.stop()
        } else {
            do { try keeper.start() }
            catch { activityMessage = "Lyrics may stop on the Lock Screen: " + error.localizedDescription }
        }
        hub.start()
        hub.spotifyFast = mode == .spotify
        if mode == .apple && appleAllowed { MPMusicPlayerController.systemMusicPlayer.beginGeneratingPlaybackNotifications() }
        note("Lyric session started: " + mode.rawValue)
        let id = sessionID
        let began = Date()
        task = Task {
            do {
                if mode == .apple && !appleAllowed {
                    let permission = await withCheckedContinuation { completion in
                        MPMediaLibrary.requestAuthorization { completion.resume(returning: $0) }
                    }
                    guard permission == .authorized else { throw LyricsProblem("Allow Media & Apple Music access for NadaDrive in Settings.") }
                }
                if mode == .spotify && spotify.state == nil { await spotify.refreshState() }
                try Task.checkCancellation()
                if mode == .file {
                    guard let audioFile else { throw LyricsProblem("Choose an audio file first.") }
                    let player = try AVAudioPlayer(contentsOf: audioFile)
                    filePlayer = player
                    player.prepareToPlay()
                }
                var song = try self.song(title: title, artist: artist)
                let first = song
                var lastRead: LyricSong? = song
                var lastKit = kitSong()
                var retryTrack = true
                while !Task.isCancelled {
                    if relookup {
                        relookup = false
                        retryTrack = true
                    }
                    if retryTrack {
                        retryTrack = false
                        note("Song: " + song.title + " – " + song.artist)
                        message = "Finding lyrics for " + song.title + "…"
                        let supplied = song == first ? lrc.trimmingCharacters(in: .whitespacesAndNewlines) : ""
                        var result: (lines: [LyricLine], duration: Double)?
                        if let restored, song == first, song.title == title, song.artist == artist,
                           song.duration <= 0 || abs(song.duration - restored.duration) < 2 {
                            result = (restored.lines, restored.duration)
                        } else if supplied.isEmpty {
                            do {
                                guard !song.artist.isEmpty else { throw LyricsProblem("The artist is empty, so LRCLIB cannot be searched.") }
                                result = try await LyricsLookup.find(song)
                            } catch {
                                try Task.checkCancellation()
                                guard mode.follows else { throw error }
                                if let latest = try? self.song(title: title, artist: artist), !Self.same(latest, song) {
                                    song = latest
                                    retryTrack = true
                                    continue
                                }
                                // A song without lyrics must not end the session: keep
                                // following the player and try again on the next song.
                                note("No lyrics found: " + error.localizedDescription)
                                showWithoutLyrics(song, reason: error.localizedDescription)
                            }
                        } else {
                            let lines = LyricLine.parse(supplied)
                            guard !lines.isEmpty else { throw LyricsProblem("An LRC needs lines such as [00:08.20] text.") }
                            result = (lines, 0)
                        }
                        try Task.checkCancellation()
                        if let result {
                            if mode.follows, let latest = try? self.song(title: title, artist: artist), !Self.same(latest, song) {
                                song = latest
                                retryTrack = true
                                continue
                            }
                            let length = song.duration > 0 ? song.duration : (result.duration > 0 ? result.duration : (result.lines.last?.at ?? 0) + 10)
                            if let filePlayer {
                                let session = AVAudioSession.sharedInstance()
                                try session.setCategory(.playback)
                                try session.setActive(true)
                                ownsAudioSession = true
                                filePlayer.currentTime = min(offset, length)
                                guard filePlayer.play() else { throw LyricsProblem("The audio file cannot be played yet.") }
                            }
                            let position = mode == .external ? offset + Date().timeIntervalSince(began) : playbackPosition
                            sessionSong = song
                            missingSong = nil
                            displayPlan = nil
                            lastRaw = nil
                            frozen = false
                            overrunNoted = false
                            plan = LyricPlan(title: String(song.title.prefix(90)), lines: result.lines,
                                             duration: length, position: max(0, position), measured: .now,
                                             playing: mode == .external ? (restored?.playing ?? true) : isPlaying,
                                             artist: song.artist.isEmpty ? nil : song.artist,
                                             source: mode.follows ? mode.rawValue : nil)
                            message = ""
                            note("Lyrics ready (\(result.lines.count) lines)")
                            if movieWanted { prepareMovie() }
                            await publish(force: true)
                            try Task.checkCancellation()
                        }
                    }
                    // Wake at the lyric boundary. Between boundaries only sample the
                    // player to catch pause, seek and song changes without busy polling.
                    let untilCue = displayPlan?.nextBoundary(after: .now)?.timeIntervalSinceNow ?? 1
                    let delay = max(0.008, min(untilCue, mode == .apple || mode == .file ? 0.15 : 0.25))
                    try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                    try Task.checkCancellation()
                    let now = Date()
                    if mode.follows {
                        // Song changes. For Apple Music, MusicKit's queue is a second
                        // opinion in case MediaPlayer stops changing in the background.
                        let read = try? self.song(title: title, artist: artist)
                        let kit = kitSong()
                        var next: LyricSong?
                        if let read, lastRead.map({ !Self.same($0, read) }) ?? true, !Self.same(read, song) {
                            next = read
                        } else if let kit, let previous = lastKit, !Self.same(kit, previous), !Self.same(kit, song) {
                            note("New song seen through MusicKit (MediaPlayer has not changed)")
                            next = kit
                        }
                        if let read { lastRead = read }
                        if let kit { lastKit = kit }
                        if let next {
                            note("Song change detected" + (inBackground ? " (in background)" : ""))
                            song = next
                            movieTask?.cancel()
                            moviePlayer?.pause()
                            displayPlan = nil
                            plan = nil
                            card = nil
                            idleSince = nil
                            SharedStore.set(nil, forKey: LyricPlan.key)
                            show(.init(title: next.title, current: "Finding lyrics…", next: "", style: style,
                                       artist: next.artist, source: mode.rawValue),
                                 stale: Date().addingTimeInterval(20))
                            retryTrack = true
                            continue
                        }
                        if inBackground && now.timeIntervalSince(lastBeat) >= 10 {
                            lastBeat = now
                            let readTitle = read?.title ?? "–"
                            let seconds = Int(playbackPosition)
                            let symbol = isPlaying ? "▶" : "⏸"
                            let kitTitle = kit?.title ?? "–"
                            let guardState = keeper.running ? "✓" : "✗"
                            note("Alive in background · \(mode.rawValue): \(readTitle) \(seconds)s \(symbol) · MusicKit: \(kitTitle) · keeper \(guardState)")
                        }
                        if isPlaying {
                            idleSince = nil
                        } else {
                            let other: LyricsSource? = mode == .apple ? (spotifyIsPlaying ? .spotify : nil) : (appleIsPlaying ? .apple : nil)
                            if autoFollow, let other {
                                note("Switched to " + other.rawValue)
                                endAutomatically("Switching to " + other.rawValue + "…", cooldown: 0)
                                return
                            }
                            let since = idleSince ?? now
                            idleSince = since
                            if autoFollow && now.timeIntervalSince(since) >= Self.idleEnd {
                                note(mode.rawValue + " stopped for 2 minutes → session ended automatically")
                                endAutomatically("Music stopped. Lyrics continue automatically when a song plays.")
                                return
                            }
                        }
                    }
                    guard var current = plan else { continue }
                    let expected = current.seconds(at: now)
                    var actual = mode == .external ? expected : playbackPosition
                    if mode == .apple {
                        // If MediaPlayer's position stops moving while it still reports
                        // playing, it is a stale background value: follow the clock instead.
                        if let last = lastRaw, abs(actual - last.value) < 0.0005 {
                            if isPlaying && now.timeIntervalSince(last.at) > 1.5 && !frozen {
                                frozen = true
                                note("Apple Music position is not moving (\(Int(actual)) s) → using NadaDrive's clock")
                            }
                        } else {
                            if frozen { note("Apple Music position is moving again") }
                            lastRaw = (actual, now)
                            frozen = false
                        }
                        if frozen { actual = expected }
                    }
                    if mode.follows && expected > current.duration + 3 && !overrunNoted {
                        overrunNoted = true
                        note("The song should have ended, but " + mode.rawValue + " has not reported a new one")
                    }
                    if !mode.follows && (expected >= current.duration || (mode == .file && !isPlaying && expected >= current.duration - 0.6)) {
                        stop()
                        message = "Song finished."
                        return
                    }
                    let tolerance = mode == .spotify ? 0.6 : 0.25
                    let changed = current.playing != isPlaying || abs(actual - expected) > tolerance
                    if changed {
                        current.position = actual
                        current.playing = isPlaying
                        current.measured = now
                        plan = current
                    }
                    if paused == isPlaying { paused = !isPlaying }
                    await publish(force: changed)
                }
            } catch {
                guard !Task.isCancelled, id == sessionID else { return }
                note("Session stopped by an error: " + error.localizedDescription)
                if mode.follows && autoFollow {
                    endAutomatically(error.localizedDescription, cooldown: 10)
                } else {
                    stop()
                }
                message = error.localizedDescription
            }
        }
    }

    private static func same(_ a: LyricSong, _ b: LyricSong) -> Bool {
        a.title == b.title && a.artist == b.artist
    }

    /// Saves an LRC for the song that has no lyrics and shows it right away.
    func saveOwnLyrics(_ text: String) -> String? {
        guard let song = missingSong ?? sessionSong else { return "No song is playing." }
        guard !LyricLine.parse(text).isEmpty else { return "An LRC needs lines such as [00:08.20] text." }
        do { try OwnLyrics.save(text, for: song) } catch { return error.localizedDescription }
        note("Saved your own lyrics for " + song.title)
        missingSong = nil
        relookup = true
        return nil
    }

    private func showWithoutLyrics(_ song: LyricSong, reason: String) {
        plan = nil
        displayPlan = nil
        sessionSong = song
        missingSong = song
        SharedStore.set(nil, forKey: LyricPlan.key)
        var state = LyricActivity.ContentState(title: song.title, current: "No time-synced lyrics for this song yet.",
                                               next: "", style: style, artist: song.artist, source: mode.rawValue)
        state.lines = [state.current]
        state.focus = 0
        card = state
        message = reason
        show(state)
    }

    private func song(title: String, artist: String) throws -> LyricSong {
        switch mode {
        case .apple:
            let player = MPMusicPlayerController.systemMusicPlayer
            guard let item = player.nowPlayingItem, let title = item.title, !title.isEmpty else {
                throw LyricsProblem("Play a song in Apple Music. If the song has no details, use Manual timing and type the title and artist.")
            }
            return .init(title: title, artist: item.artist ?? "", duration: item.playbackDuration, album: item.albumTitle ?? "")
        case .spotify:
            guard let state = spotify.state else { throw LyricsProblem("Play a song in Spotify.") }
            return .init(title: state.title, artist: state.artist, duration: state.duration, album: state.album)
        case .external, .file:
            guard !title.isEmpty else { throw LyricsProblem("Type the song title.") }
            return .init(title: title, artist: artist, duration: filePlayer?.duration ?? 0, album: "")
        }
    }

    /// The Music app's current entry as seen by MusicKit (independent of MediaPlayer).
    private func kitSong() -> LyricSong? {
        guard mode == .apple, MusicAuthorization.currentStatus == .authorized,
              let entry = SystemMusicPlayer.shared.queue.currentEntry else { return nil }
        switch entry.item {
        case .song(let item)?:
            return .init(title: item.title, artist: item.artistName, duration: item.duration ?? 0, album: item.albumTitle ?? "")
        default:
            return .init(title: entry.title, artist: entry.subtitle ?? "", duration: 0, album: "")
        }
    }

    private var isPlaying: Bool {
        switch mode {
        case .apple: return MPMusicPlayerController.systemMusicPlayer.playbackState == .playing
        case .spotify: return spotify.state?.playing == true
        case .file: return filePlayer?.isPlaying == true
        case .external: return plan?.playing ?? true
        }
    }

    private var playbackPosition: Double {
        let value: Double
        switch mode {
        case .apple: value = MPMusicPlayerController.systemMusicPlayer.currentPlaybackTime
        case .spotify: value = spotify.state?.position(at: Date()) ?? 0
        case .file: value = filePlayer?.currentTime ?? 0
        case .external: value = plan?.seconds(at: Date()) ?? 0
        }
        return value.isFinite ? max(0, value) : 0
    }

    func adjustManual(by delta: Double = 0, toggle: Bool = false) {
        guard mode == .external, var current = plan else { return }
        current.position = min(current.duration, max(0, current.seconds(at: .now) + delta))
        current.measured = .now
        if toggle { current.playing.toggle() }
        plan = current
        paused = !current.playing
        seekRevision += 1
    }

    // MARK: Publishing

    private func publish(force: Bool) async {
        guard let plan else { return }
        let now = Date()
        if displayPlan == nil {
            // Only used when long lines are split into pages (CarPlay Dashboard width).
            let rows = max(1, min(4, Int(82 / ceil(style.font().lineHeight + 2))))
            displayPlan = plan.presented(style: style, width: 160, rows: rows)
        }
        displayPlan?.measured = plan.measured
        displayPlan?.position = plan.position
        displayPlan?.playing = plan.playing
        var state = displayPlan?.display(at: now, layout: style.layout) ?? plan.display(at: now, layout: style.layout)
        state.style = style
        let rescheduled = force || seekRevision != 0
        seekRevision = 0
        alignMovie(plan, force: rescheduled)
        if rescheduled {
            savePosition()
            shareWithWidgets(plan, now: now)
        }
        var phonePlan = plan.presented(style: style, width: 300, rows: 3)
        if !plan.playing { phonePlan.position = plan.position }
        var phoneState = phonePlan.display(at: now, layout: style.layout)
        phoneState.style = style
        if card != phoneState { card = phoneState }
        guard rescheduled || state != lastSent else { return }
        lastSent = state
        if paused == plan.playing { paused = !plan.playing }
        if mode == .file { savePosition() }
        show(state, stale: displayPlan?.nextBoundary(after: now)?.addingTimeInterval(8))
    }

    /// The lyric widgets get the whole timed plan and change lines by themselves.
    /// Reloading them on every line makes iOS throttle them (frozen or late lines),
    /// so they are only reloaded for a new song, play/pause, or a jump of over a second.
    private var widgetPlan: LyricPlan?
    private func shareWithWidgets(_ plan: LyricPlan, now: Date) {
        if let shared = widgetPlan, shared.title == plan.title, shared.playing == plan.playing,
           abs(shared.seconds(at: now) - plan.seconds(at: now)) < 1.0 { return }
        widgetPlan = plan
        if let data = try? JSONEncoder().encode(plan) { SharedStore.set(data, forKey: LyricPlan.key) }
        WidgetCenter.shared.reloadTimelines(ofKind: LyricPlan.widgetKind)
        WidgetCenter.shared.reloadTimelines(ofKind: Preferences.widgetKind) // Now Playing shows lyrics too
    }

    /// Updates the Live Activity (creating it when there is none, which is only possible
    /// while NadaDrive is in front or running an intent). Widgets only need these states
    /// when there is no timed plan (waiting, finding lyrics, no lyrics).
    private func show(_ state: LyricActivity.ContentState, stale: Date? = nil) {
        var state = state
        if state.style == nil { state.style = style }
        if plan == nil {
            widgetPlan = nil
            if let data = try? JSONEncoder().encode(state) { SharedStore.set(data, forKey: Self.stateKey) }
            WidgetCenter.shared.reloadTimelines(ofKind: LyricPlan.widgetKind)
            WidgetCenter.shared.reloadTimelines(ofKind: Preferences.widgetKind)
        }
        let content = ActivityContent(state: state, staleDate: stale)
        if let current = activity, current.activityState == .ended || current.activityState == .dismissed {
            note("Live Activity was closed (\(String(describing: current.activityState)))")
            activity = nil
        }
        if activity == nil { activity = Activity<LyricActivity>.activities.first { $0.activityState == .active || $0.activityState == .stale } }
        if activity != nil {
            queueActivity(content)
            return
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            activityMessage = "Live Activities are turned off for NadaDrive in Settings."
            return
        }
        do {
            activity = try Activity.request(attributes: LyricActivity(), content: content, pushType: nil)
            activityMessage = ""
            note("Live Activity created")
        } catch {
            activityMessage = "Live Activity: " + error.localizedDescription
            note("Live Activity could NOT be created" + (inBackground ? " (in background)" : "") + ": " + error.localizedDescription)
        }
    }

    private var pendingUpdate: ActivityContent<LyricActivity.ContentState>?
    private var updateWorker: Task<Void, Never>?
    private var workerToken = UUID()
    private func queueActivity(_ content: ActivityContent<LyricActivity.ContentState>) {
        guard let activity else { return }
        pendingUpdate = content
        guard updateWorker == nil else { return }
        let token = UUID()
        workerToken = token
        updateWorker = Task {
            while !Task.isCancelled, let next = pendingUpdate {
                pendingUpdate = nil
                await activity.update(next)
            }
            if workerToken == token { updateWorker = nil }
        }
    }
}
