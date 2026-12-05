import SwiftUI
import UIKit
import MediaPlayer
import UniformTypeIdentifiers

// MARK: - Shared pieces

/// A colourful backdrop so Glass and Frost previews show their blur.
struct PreviewWallpaper: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.98, green: 0.55, blue: 0.25), Color(red: 0.85, green: 0.25, blue: 0.55),
                                    Color(red: 0.20, green: 0.35, blue: 0.85)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(Color.yellow.opacity(0.8)).frame(width: 70).offset(x: -60, y: -30)
            Circle().fill(Color.cyan.opacity(0.8)).frame(width: 90).offset(x: 80, y: 30)
        }
    }
}

/// The lyric card as it will look on the Lock Screen and in widgets.
struct LyricPreview: View {
    let state: LyricActivity.ContentState
    let style: LyricAppearance
    var height: CGFloat = 150

    var body: some View {
        ZStack {
            if style.background.kind.usesMaterial { PreviewWallpaper() }
            CardBackdrop(style: style)
            LyricCardContent(state: state, style: style, fill: true).padding(14)
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
    }

    static func sample(_ style: LyricAppearance) -> LyricActivity.ContentState {
        let plan = LyricPlan(title: "Sample song", lines: [
            .init(at: 0, text: "Morning greets us at the end of the road"),
            .init(at: 6, text: "The sky opens slowly and the light follows every step we take all the way home"),
            .init(at: 12, text: "The music comes home with you"),
            .init(at: 15, text: "See you in the next song")
        ], duration: 25, position: 7, measured: .now, playing: false, artist: "NadaDrive")
        var state = plan.presented(style: style, width: 300, rows: 3).display(at: .now, layout: style.layout)
        state.style = style
        return state
    }
}

// MARK: - Lyrics tab: run the lyric session

struct LyricsTab: View {
    @ObservedObject var session: LyricsSession
    @ObservedObject private var spotify = SpotifyClient.shared
    @AppStorage(Preferences.serviceKey, store: Preferences.defaults) private var saved = MusicService.apple.rawValue
    @State private var mode: LyricsSource?
    @State private var title = ""
    @State private var artist = ""
    @State private var seconds = ""
    @State private var lrc = ""
    @State private var showLRC = false
    @State private var importAudio = false
    @State private var audioFile: URL?
    @State private var fileError = ""
    @State private var ownLRC = ""
    @State private var ownMessage = ""
    @AppStorage(LyricsLookup.estimateKey) private var estimate = false

    private var defaultMode: LyricsSource {
        switch MusicService(rawValue: saved) ?? .apple {
        case .apple: return .apple
        case .spotify: return spotify.connected ? .spotify : .external
        case .youtube: return .external
        }
    }

    private var chosen: Binding<LyricsSource> {
        Binding(get: { mode ?? defaultMode }, set: { mode = $0 })
    }

    var body: some View {
        Form {
            Section {
                LyricPreview(state: session.card ?? LyricPreview.sample(session.style), style: session.style)
                    .listRowInsets(EdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 10))
                    .listRowBackground(Color.clear)
            }

            Section {
                Toggle("Follow Apple Music & Spotify", isOn: $session.autoFollow)
                if session.running {
                    Label("Running · " + session.mode.rawValue, systemImage: "waveform")
                } else if session.watching {
                    Label("Waiting for a song to play…", systemImage: "hourglass")
                } else {
                    Label("Not running", systemImage: "pause.circle")
                }
                if !session.message.isEmpty { Text(session.message).font(.footnote) }
                if !session.activityMessage.isEmpty { Text(session.activityMessage).font(.footnote) }
                Toggle("Estimated timing for unsynced lyrics", isOn: $estimate)
            } header: { Text("Automatic") } footer: {
                Text("Lyrics start by themselves when Apple Music (or a connected Spotify account) plays, follow Next/Previous, and end 2 minutes after the music stops. Estimated timing spreads unsynced lyrics evenly over the song when no synced version exists — lines will not match the singing exactly.\n\nYour saved lyrics: \(OwnLyrics.count) song(s).")
            }

            if let song = session.missingSong {
                Section {
                    Text("Paste an LRC for “" + song.title + "” and it will be used every time this song plays.")
                        .font(.footnote)
                    TextEditor(text: $ownLRC).frame(minHeight: 110).font(.footnote.monospaced())
                    Button("Save lyrics for this song") {
                        if let problem = session.saveOwnLyrics(ownLRC) { ownMessage = problem } else { ownMessage = "Saved."; ownLRC = "" }
                    }
                    .disabled(ownLRC.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button("Search the web for an LRC") {
                        let query = (song.title + " " + song.artist + " lrc").addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
                        if let url = URL(string: "https://www.google.com/search?q=" + query) { UIApplication.shared.open(url) }
                    }
                    if !ownMessage.isEmpty { Text(ownMessage).font(.footnote) }
                } header: { Text("No synced lyrics for this song") } footer: {
                    Text("LRCLIB is a free community database, so new songs can take a while to appear. Format: [mm:ss.xx] followed by the line.")
                }
            }

            if session.running {
                Section("Session") {
                    if session.manualControlsAvailable {
                        HStack {
                            Button("−5 s") { session.adjustManual(by: -5) }
                            Spacer()
                            Button(session.paused ? "Resume" : "Pause lyrics") { session.adjustManual(toggle: true) }
                            Spacer()
                            Button("+5 s") { session.adjustManual(by: 5) }
                        }.buttonStyle(.borderless)
                    }
                    if session.fileControlsAvailable {
                        Button(session.paused ? "Resume audio" : "Pause audio") { session.toggleFile() }
                    }
                    Button("End lyric session", role: .destructive) { session.stop() }
                }
                Section {
                    if let movie = session.moviePlayer {
                        LyricMovieView(player: movie).aspectRatio(16/9, contentMode: .fit)
                    } else {
                        Button("Prepare Picture in Picture") { session.prepareMovie() }
                    }
                    if !session.movieMessage.isEmpty { Text(session.movieMessage).font(.footnote) }
                } header: { Text("Floating lyrics") } footer: {
                    Text("A small video window with the lyrics that floats over other apps.")
                }
            } else {
                Section {
                    Picker("Player", selection: chosen) {
                        ForEach(LyricsSource.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    if chosen.wrappedValue == .spotify && !spotify.connected {
                        Text("Connect Spotify in Settings first.").font(.footnote).foregroundStyle(.secondary)
                    }
                    if chosen.wrappedValue == .file {
                        Button(audioFile?.lastPathComponent ?? "Choose an audio file") { importAudio = true }
                        if !fileError.isEmpty { Text(fileError).font(.footnote) }
                    }
                    if chosen.wrappedValue == .external || chosen.wrappedValue == .file {
                        TextField("Song title", text: $title)
                        TextField("Artist", text: $artist)
                    }
                    if chosen.wrappedValue == .external {
                        TextField("Current position (seconds)", text: $seconds).keyboardType(.decimalPad)
                    }
                    DisclosureGroup("Use your own LRC", isExpanded: $showLRC) {
                        Text("Paste time-stamped lines, for example [00:08.20] followed by the text.").font(.footnote)
                        TextEditor(text: $lrc).frame(minHeight: 100)
                    }
                    Button("Start lyrics") {
                        session.start(mode: chosen.wrappedValue, title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                                      artist: artist.trimmingCharacters(in: .whitespacesAndNewlines),
                                      offset: max(0, Double(seconds.replacingOccurrences(of: ",", with: ".")) ?? 0),
                                      lrc: lrc, audioFile: audioFile)
                    }
                } header: { Text("Start manually") } footer: {
                    Text("Manual timing is for YouTube Music and other apps that do not share what they play. Without your own LRC, the title and artist are sent to LRCLIB.")
                }
                if session.resumableFile {
                    Section { Button("Continue the saved audio file") { session.resumeFile() } }
                }
                Section {
                    Button("Try a 25-second demo") {
                        session.start(mode: .external, title: "NadaDrive demo", artist: "", offset: 0,
                                      lrc: "[00:00]Morning greets us at the end of the road\n[00:06]The sky opens slowly and the light follows every step we take all the way home\n[00:12]The music comes home with you\n[00:15]See you in the next song", audioFile: nil)
                    }
                } footer: {
                    Text("On the Lock Screen and the CarPlay Dashboard, lyrics appear as a Live Activity. Tap ⟳ on it if the lyrics fall behind.")
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Lyrics")
        .fileImporter(isPresented: $importAudio, allowedContentTypes: [.audio]) { result in
            do {
                let src = try result.get()
                let access = src.startAccessingSecurityScopedResource()
                defer { if access { src.stopAccessingSecurityScopedResource() } }
                let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let dest = dir.appendingPathComponent(src.lastPathComponent)
                try FileManager.default.copyItem(at: src, to: dest)
                if let previous = audioFile { try? FileManager.default.removeItem(at: previous.deletingLastPathComponent()) }
                audioFile = dest
                if title.isEmpty { title = dest.deletingPathExtension().lastPathComponent }
                fileError = ""
            } catch { fileError = error.localizedDescription }
        }
    }
}

// MARK: - Style tab: how lyrics look

struct StyleTab: View {
    @ObservedObject var session: LyricsSession

    var body: some View {
        Form {
            Section {
                Picker("Show", selection: $session.style.layout) {
                    ForEach(LyricLayout.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                Picker("Long lines", selection: $session.style.overflow) {
                    ForEach(LyricOverflow.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                Picker("Alignment", selection: $session.style.align) {
                    ForEach(LyricAlign.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Show song title", isOn: $session.style.showTitle)
            } header: { Text("Layout") } footer: {
                Text("Lyrics are never cut off with “…”. When a card is too small, NadaDrive first hides the other lines, then shrinks the text.")
            }

            Section {
                Stepper("Size: \(session.style.points) pt", value: $session.style.points, in: 12...32)
                Picker("Font", selection: $session.style.face) {
                    ForEach(LyricFace.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                Picker("Colour", selection: $session.style.ink) {
                    ForEach(LyricInk.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                Stepper("Timing: \(session.style.advanceMS) ms", value: $session.style.advanceMS, in: -3000...3000, step: 100)
            } header: { Text("Text") } footer: {
                Text("If lyrics appear late, raise the timing. 0 follows the original LRC times.")
            }

            BackgroundSection(style: $session.style)

            Section {
                Picker("Dynamic Island", selection: $session.style.island) {
                    ForEach(IslandStyle.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)
            } header: { Text("Dynamic Island") } footer: {
                Text("“Hidden” removes the icons at the top of the screen while you use other apps. The Live Activity keeps running on the Lock Screen and in CarPlay.")
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            LyricPreview(state: session.card ?? LyricPreview.sample(session.style), style: session.style, height: 136)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(.bar)
        }
        .navigationTitle("Style")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Card background: type, presets, custom colours and gradient shape.
struct BackgroundSection: View {
    @Binding var style: LyricAppearance

    private var kind: Binding<CardBackground.Kind> {
        Binding(get: { style.background.kind }, set: { new in
            guard new != style.background.kind else { return }
            switch new {
            case .system: style.background = .system
            case .glass: style.background = .glass
            case .frost: style.background = .frost
            case .solid: style.background = .midnight
            case .gradient: style.background = .aurora
            }
        })
    }

    private var customColor: Binding<Color> {
        Binding(get: { style.customColor.color }, set: { style.customColor = RGBA($0) })
    }

    private func gradientColor(_ index: Int) -> Binding<Color> {
        Binding(get: { style.gradientColors[min(index, style.gradientColors.count - 1)].color },
                set: { if index < style.gradientColors.count { style.gradientColors[index] = RGBA($0) } })
    }

    private var thirdColor: Binding<Bool> {
        Binding(get: { style.gradientColors.count > 2 }, set: { on in
            if on, style.gradientColors.count == 2 { style.gradientColors.append(RGBA(0.15, 0.35, 0.85)) }
            if !on, style.gradientColors.count > 2 { style.gradientColors = Array(style.gradientColors.prefix(2)) }
        })
    }

    var body: some View {
        Section {
            Picker("Type", selection: kind) {
                ForEach(CardBackground.Kind.allCases, id: \.self) { Text($0.name).tag($0) }
            }
            .pickerStyle(.segmented)

            switch style.background.kind {
            case .solid:
                swatches(CardBackground.presets(.solid) + [.customColor])
                if style.background == .customColor {
                    ColorPicker("Your colour", selection: customColor, supportsOpacity: false)
                }
            case .gradient:
                swatches(CardBackground.presets(.gradient) + [.customGradient])
                if style.background == .customGradient {
                    ColorPicker("First colour", selection: gradientColor(0), supportsOpacity: false)
                    ColorPicker("Second colour", selection: gradientColor(1), supportsOpacity: false)
                    Toggle("Third colour", isOn: thirdColor)
                    if style.gradientColors.count > 2 {
                        ColorPicker("Third colour", selection: gradientColor(2), supportsOpacity: false)
                    }
                }
                Picker("Gradient type", selection: $style.gradientType) {
                    ForEach(GradientType.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)
                if style.gradientType == .linear {
                    Picker("Direction", selection: $style.gradientDirection) {
                        ForEach(GradientDirection.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
            default:
                EmptyView()
            }
        } header: { Text("Card background") } footer: {
            Text(footer)
        }
    }

    private var footer: String {
        switch style.background.kind {
        case .system: return "Follows Light and Dark Mode."
        case .glass: return "See-through glass. On the Lock Screen iOS draws the glass itself."
        case .frost: return "Light frosted glass with dark text."
        case .solid: return "Text turns light or dark automatically to stay readable."
        case .gradient: return "Gradient type and direction also apply to the preset gradients."
        }
    }

    /// One row of swatches that scrolls sideways, so tiles never overlap.
    private func swatches(_ options: [CardBackground]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(options, id: \.self) { option in
                    Button { style.background = option } label: { swatch(option) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(option.name)
                        .accessibilityAddTraits(option == style.background ? .isSelected : [])
                }
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 2)
        }
    }

    private func swatch(_ option: CardBackground) -> some View {
        var look = style
        look.background = option
        let chosen = option == style.background
        let custom = option == .customColor || option == .customGradient
        return VStack(spacing: 6) {
            ZStack {
                CardBackdrop(style: look)
                if custom && !chosen {
                    Image(systemName: "paintpalette.fill").font(.title3).foregroundStyle(.white)
                }
                if chosen {
                    Image(systemName: "checkmark.circle.fill").font(.title3)
                        .foregroundStyle(look.isDark(systemDark: true) ? Color.white : Color.black)
                }
            }
            .frame(width: 58, height: 58)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(chosen ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: chosen ? 3 : 1))
            Text(option.name).font(.caption2).foregroundStyle(chosen ? .primary : .secondary)
                .lineLimit(1).frame(width: 62)
        }
    }
}

// MARK: - Settings tab: music apps, widgets, background and diagnostics

struct SettingsTab: View {
    @ObservedObject var session: LyricsSession
    @ObservedObject private var spotify = SpotifyClient.shared
    @AppStorage(Preferences.serviceKey, store: Preferences.defaults) private var saved = MusicService.apple.rawValue
    @Environment(\.scenePhase) private var phase
    @State private var authorization = MPMediaLibrary.authorizationStatus()
    @State private var widgetNote = ""

    var body: some View {
        Form {
            Section {
                Picker("Default music app", selection: $saved) {
                    ForEach(MusicService.allCases, id: \.self) { option in
                        Label(option.name, systemImage: option.icon).tag(option.rawValue)
                    }
                }
            } header: { Text("Music apps") } footer: {
                Text("Used for the Open button and named on the Now Playing widget when nothing is playing.")
            }

            Section {
                if authorization == .authorized {
                    Label("Music access allowed", systemImage: "checkmark.circle")
                } else if authorization == .notDetermined {
                    Button("Allow Music access") {
                        MPMediaLibrary.requestAuthorization { _ in
                            Task { @MainActor in
                                authorization = MPMediaLibrary.authorizationStatus()
                                session.arm(reason: "Music access allowed")
                            }
                        }
                    }
                } else {
                    Text("Music access is restricted. Check Media & Apple Music for NadaDrive in Settings.")
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                }
            } header: { Text("Apple Music") } footer: {
                Text("Detected automatically: song, cover, position, Next and Previous.")
            }

            Section {
                if spotify.connected {
                    Label("Connected to Spotify", systemImage: "checkmark.circle")
                    if let state = spotify.state {
                        Text((state.playing ? "Playing: " : "Paused: ") + state.title + " – " + state.artist).font(.footnote)
                    }
                    Button("Disconnect Spotify", role: .destructive) { spotify.disconnect() }
                } else {
                    TextField("Spotify Client ID", text: $spotify.clientID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.body.monospaced())
                    Button("Connect Spotify") {
                        Task {
                            await spotify.connect()
                            if spotify.connected { session.arm(reason: "Spotify connected") }
                        }
                    }
                    .disabled(spotify.clientID.trimmingCharacters(in: .whitespaces).isEmpty)
                    DisclosureGroup("How to get a Client ID") {
                        Text("1. Sign in at developer.spotify.com/dashboard with the Spotify account you listen with.")
                        Text("2. Create app. Name and description can be anything.")
                        Text("3. Redirect URI: " + SpotifyClient.redirect)
                        Text("4. Tick Web API, accept the terms and save.")
                        Text("5. Open the app's Settings, copy the Client ID and paste it above.")
                    }
                }
                if !spotify.status.isEmpty { Text(spotify.status).font(.footnote).foregroundStyle(.secondary) }
            } header: { Text("Spotify") } footer: {
                Text("Spotify shares what is playing only through its Web API: it needs a free developer Client ID, and the account that owns it needs Spotify Premium.")
            }

            Section {
                Text("YouTube Music does not let other apps see what it plays. NadaDrive notices that another app is playing and shows it on the Now Playing widget; its lyrics need Manual timing in the Lyrics tab.")
                    .font(.footnote)
            } header: { Text("YouTube Music") }

            Section {
                DisclosureGroup("Home Screen") {
                    Text("Touch and hold the Home Screen → Edit → Add Widget → NadaDrive. Choose Now Playing or Lyrics.")
                }
                DisclosureGroup("CarPlay") {
                    Text("While parked: Settings → General → CarPlay → your car → Widgets → Add Widget → NadaDrive → Now Playing or Lyrics.")
                    Text("The lyric Live Activity also appears on the CarPlay Dashboard when the car allows it.")
                }
                DisclosureGroup("Start in the car with Shortcuts") {
                    Text("1. Shortcuts → Automation → + → CarPlay.")
                    Text("2. Choose Connects, then Run Immediately.")
                    Text("3. Add the NadaDrive action “Follow lyrics automatically”.")
                    Text("4. Optional: CarPlay → Disconnects → “End NadaDrive lyrics”.")
                }
            } header: { Text("Widgets & automation") }

            Section {
                Toggle("Location backup (recommended)", isOn: $session.useLocation)
                LabeledContent("Background keeper", value: session.keeperRunning ? "On" : "Off")
            } header: { Text("Background") } footer: {
                Text("Keeps NadaDrive running so lyrics keep changing while the iPhone is locked. A blue location icon appears; your location is never stored or sent.")
            }

            Section {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Widget bridge").font(.caption).foregroundStyle(.secondary)
                    Text(SharedStore.description).font(.caption)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Last widget read").font(.caption).foregroundStyle(.secondary)
                    Text(widgetNote.isEmpty ? "Not yet" : widgetNote).font(.caption)
                }
                DisclosureGroup("Diagnostic log (\(session.diagnostics.count))") {
                    ForEach(Array(session.diagnostics.suffix(80).reversed().enumerated()), id: \.offset) { _, line in
                        Text(line).font(.caption2.monospaced()).textSelection(.enabled)
                    }
                }
                Button("Copy the whole log") {
                    let extra = "Widget bridge: " + SharedStore.description + " · " + (SharedStore.widgetNote ?? "no widget read yet")
                    UIPasteboard.general.string = (session.diagnostics + [extra]).joined(separator: "\n")
                }
                Button("Clear log", role: .destructive) { session.clearDiagnostics() }
            } header: { Text("Diagnostics") }
        }
        .navigationTitle("Settings")
        .onAppear {
            authorization = MPMediaLibrary.authorizationStatus()
            widgetNote = SharedStore.widgetNote ?? ""
        }
        .refreshable { widgetNote = SharedStore.widgetNote ?? "" }
        .onChange(of: saved) { _, value in
            if let option = MusicService(rawValue: value) {
                Preferences.select(option)
                UserDefaults.standard.set(option.rawValue, forKey: Preferences.serviceKey)
            }
        }
        .onChange(of: phase) { _, new in
            if new == .active { authorization = MPMediaLibrary.authorizationStatus() }
        }
    }
}
