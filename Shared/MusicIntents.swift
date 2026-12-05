import Foundation
import AppIntents
import WidgetKit

enum TransportAction: String, AppEnum {
    case previous, toggle, next
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Music control"
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .previous: "Previous", .toggle: "Play or pause", .next: "Next"
    ]
}

/// Buttons on the Now Playing widget. AudioPlaybackIntent runs inside the NadaDrive
/// app, which knows whether Apple Music or Spotify is playing and controls it.
struct MusicCommand: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Control music"
    static var isDiscoverable: Bool = false
    @Parameter(title: "Action") var action: TransportAction

    init() {}
    init(_ action: TransportAction) { self.action = action }

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        defer { WidgetCenter.shared.reloadAllTimelines() }
        do {
            SharedStore.set(nil, forKey: Preferences.noticeKey)
            try await NowPlayingHub.shared.control(action)
        } catch {
            SharedStore.setText(error.localizedDescription, forKey: Preferences.noticeKey)
            throw error
        }
        #endif
        return .result()
    }
}

/// Sync button on the lyric Live Activity. LiveActivityIntent runs inside the
/// NadaDrive app process (iOS launches or wakes it in the background), re-reads
/// the player and restarts the background keeper or automatic following.
struct SyncLyricsIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Sync lyrics"
    static var isDiscoverable: Bool = false
    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        LyricsSession.shared.resync(reason: "⟳ button on the Live Activity")
        #endif
        return .result()
    }
}
