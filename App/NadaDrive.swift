import SwiftUI
import MediaPlayer
import WidgetKit
import UIKit
import AppIntents

@main
struct NadaDriveApp: App {
    @StateObject private var lyrics = LyricsSession.shared
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            RootView(lyrics: lyrics)
                .onAppear {
                    lyrics.restoreIfNeeded()
                    NowPlayingHub.shared.start()
                    lyrics.arm(reason: "app opened")
                }
                .onChange(of: phase) { _, value in lyrics.phaseChanged(value) }
        }
    }
}

/// For a Shortcuts automation such as "CarPlay → Connects". AudioPlaybackIntent runs
/// in the app process and may start the (inaudible) keeper audio from the background.
/// LiveActivityIntent lets it create the lyric Live Activity while the iPhone is locked.
struct FollowAppleMusicIntent: AudioPlaybackIntent, LiveActivityIntent {
    static var title: LocalizedStringResource = "Follow lyrics automatically"
    static var description = IntentDescription("NadaDrive lyrics start by themselves when Apple Music or Spotify plays, follow song changes, and stop when the music stops.")

    @MainActor
    func perform() async throws -> some IntentResult {
        let session = LyricsSession.shared
        session.note("Shortcut: Follow lyrics automatically")
        if session.autoFollow { session.arm(reason: "Shortcut") } else { session.autoFollow = true }
        return .result()
    }
}

struct EndLyricsIntent: AppIntent {
    static var title: LocalizedStringResource = "End NadaDrive lyrics"
    static var description = IntentDescription("Ends the lyric session, the Live Activity and automatic following until NadaDrive is opened again.")

    @MainActor
    func perform() async throws -> some IntentResult {
        LyricsSession.shared.note("Shortcut: End lyrics")
        LyricsSession.shared.stop()
        return .result()
    }
}

struct NadaShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: FollowAppleMusicIntent(),
                    phrases: ["Follow lyrics in \(.applicationName)", "Start lyrics in \(.applicationName)"],
                    shortTitle: "Follow lyrics", systemImageName: "quote.bubble")
        AppShortcut(intent: EndLyricsIntent(),
                    phrases: ["Stop lyrics in \(.applicationName)", "End lyrics in \(.applicationName)"],
                    shortTitle: "End lyrics", systemImageName: "stop.circle")
    }
}

enum AppTab: Hashable { case nowPlaying, lyrics, style, settings, about }

/// Tabs at the bottom, grouped by what they are for.
struct RootView: View {
    @ObservedObject var lyrics: LyricsSession
    @State private var tab = AppTab.nowPlaying
    @Environment(\.scenePhase) private var phase

    var body: some View {
        TabView(selection: $tab) {
            Tab("Now Playing", systemImage: "play.circle.fill", value: AppTab.nowPlaying) {
                NavigationStack { NowPlayingTab(lyrics: lyrics, tab: $tab) }
            }
            Tab("Lyrics", systemImage: "quote.bubble.fill", value: AppTab.lyrics) {
                NavigationStack { LyricsTab(session: lyrics) }
            }
            Tab("Style", systemImage: "paintbrush.fill", value: AppTab.style) {
                NavigationStack { StyleTab(session: lyrics) }
            }
            Tab("Settings", systemImage: "gearshape.fill", value: AppTab.settings) {
                NavigationStack { SettingsTab(session: lyrics) }
            }
            Tab("About", systemImage: "info.circle.fill", value: AppTab.about) {
                NavigationStack { AboutScreen() }
            }
        }
        .onAppear { syncSelection() }
        .onChange(of: phase) { _, new in
            if new == .active { syncSelection() }
        }
    }

    /// Keeps the default app in the App Group (or bridge) and in local storage, as older versions did.
    private func syncSelection() {
        if let selected = Preferences.selection {
            UserDefaults.standard.set(selected.rawValue, forKey: Preferences.serviceKey)
            SharedStore.set(Data(selected.rawValue.utf8), forKey: Preferences.serviceKey)
        } else {
            let previous = UserDefaults.standard.string(forKey: Preferences.serviceKey)
                .flatMap(MusicService.init(rawValue:)) ?? .apple
            Preferences.select(previous)
        }
        Preferences.defaults.set(MPMediaLibrary.authorizationStatus().rawValue, forKey: Preferences.accessKey)
        WidgetCenter.shared.reloadAllTimelines()
    }
}

struct NowPlayingTab: View {
    @ObservedObject var lyrics: LyricsSession
    @Binding var tab: AppTab
    @ObservedObject private var hub = NowPlayingHub.shared
    @AppStorage(Preferences.serviceKey, store: Preferences.defaults) private var saved = MusicService.apple.rawValue
    @State private var failedService: MusicService?
    @State private var showFailure = false

    private var service: MusicService { MusicService(rawValue: saved) ?? .apple }

    private var lyricStatus: String {
        if lyrics.running { return "Lyrics · " + lyrics.mode.rawValue }
        return lyrics.watching ? "Lyrics · waiting for music" : "Lyrics · off"
    }

    var body: some View {
        let current = hub.current
        let app = current?.app ?? service
        ScrollView {
            VStack(spacing: 18) {
                cover(current, app: app)
                VStack(spacing: 6) {
                    Label(current?.appName ?? service.name, systemImage: app.icon)
                        .font(.footnote.weight(.semibold)).foregroundStyle(app.tint)
                    if let current, !current.title.isEmpty {
                        Text(current.title).font(.title2.bold()).multilineTextAlignment(.center).minimumScaleFactor(0.7)
                        if !current.artist.isEmpty {
                            Text(current.artist).font(.headline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        }
                    } else {
                        Text(current == nil ? "Nothing playing" : "Song details not shared").font(.title2.bold())
                        Text("Play music in " + service.name + ".").foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal)

                if let current, current.duration > 0, !current.title.isEmpty {
                    progress(current).padding(.horizontal, 28)
                }

                if current?.app == .apple || current?.app == .spotify {
                    HStack(spacing: 44) {
                        control(.previous, icon: "backward.fill")
                        control(.toggle, icon: current?.playing == true ? "pause.fill" : "play.fill", big: true)
                        control(.next, icon: "forward.fill")
                    }
                }

                Button { launch(app) } label: {
                    Label("Open " + app.name, systemImage: "arrow.up.right")
                        .font(.subheadline.bold()).padding(.horizontal, 18).padding(.vertical, 10)
                        .foregroundStyle(.black).background(app.tint, in: Capsule())
                }
                .buttonStyle(.plain)

                Button { tab = .lyrics } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(lyricStatus, systemImage: "quote.bubble")
                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        LyricPreview(state: lyrics.card ?? LyricPreview.sample(lyrics.style), style: lyrics.style, height: 120)
                    }
                }
                .buttonStyle(.plain)
                .padding(.horizontal)
            }
            .padding(.vertical, 20)
        }
        .navigationTitle("Now Playing")
        .alert("Could not open \(failedService?.name ?? "the player")", isPresented: $showFailure) {
            Button("View in the App Store") {
                if let option = failedService, let url = URL(string: "https://apps.apple.com/app/id\(option.storeID)") {
                    UIApplication.shared.open(url)
                }
            }
            Button("Close", role: .cancel) { }
        } message: {
            Text("Make sure the app is installed and can be opened on the iPhone.")
        }
    }

    private func cover(_ current: NowPlaying?, app: MusicService) -> some View {
        Group {
            if let data = current?.artwork, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors: [app.tint.opacity(0.55), app.tint.opacity(0.2)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: app.icon).font(.system(size: 64, weight: .semibold)).foregroundStyle(.white)
                }
            }
        }
        .frame(width: 230, height: 230)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
    }

    @ViewBuilder
    private func progress(_ current: NowPlaying) -> some View {
        if current.playing {
            let start = current.measured.addingTimeInterval(-current.position)
            ProgressView(timerInterval: start...start.addingTimeInterval(current.duration), countsDown: false) {
                EmptyView()
            } currentValueLabel: {
                EmptyView()
            }
        } else {
            ProgressView(value: min(current.position, current.duration), total: current.duration)
        }
    }

    private func control(_ action: TransportAction, icon: String, big: Bool = false) -> some View {
        Button {
            Task { try? await NowPlayingHub.shared.control(action) }
        } label: {
            Image(systemName: icon).font(big ? Font.largeTitle : Font.title2).frame(width: 54, height: 54)
        }
        .buttonStyle(.plain)
    }

    private func launch(_ option: MusicService) {
        guard let url = URL(string: option.appAddress) else { return }
        UIApplication.shared.open(url, options: [:]) { success in
            if !success {
                failedService = option
                showFailure = true
            }
        }
    }
}
