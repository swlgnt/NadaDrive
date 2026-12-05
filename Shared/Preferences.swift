import Foundation
import SwiftUI
import UIKit
import WidgetKit

enum MusicService: String, CaseIterable, Codable {
    case apple, spotify, youtube

    var name: String {
        switch self {
        case .apple: return "Apple Music"
        case .spotify: return "Spotify"
        case .youtube: return "YouTube Music"
        }
    }

    var tint: Color {
        switch self {
        case .apple: return Color(red: 0.99, green: 0.32, blue: 0.45)
        case .spotify: return Color(red: 0.26, green: 0.84, blue: 0.60)
        case .youtube: return Color(red: 1.0, green: 0.51, blue: 0.35)
        }
    }

    var icon: String {
        switch self {
        case .apple: return "music.note"
        case .spotify: return "waveform"
        case .youtube: return "play.rectangle.fill"
        }
    }

    var appAddress: String {
        switch self {
        case .apple: return "music://"
        case .spotify: return "spotify:"
        case .youtube: return "youtubemusic://"
        }
    }

    var storeID: String {
        switch self {
        case .apple: return "1108187390"
        case .spotify: return "324684580"
        case .youtube: return "1017492454"
        }
    }
}

enum Preferences {
    static let widgetKind = "NadaMusicWidget"
    static let serviceKey = "chosenService"
    static let noticeKey = "playerNotice"

    /// The App Group this install can really use. SideStore/AltStore re-sign apps and
    /// rename App Groups (often adding the team ID), so the name in Info.plist may not
    /// exist. The real names are read from the embedded provisioning profile.
    static let group: String = {
        let declared = Bundle.main.object(forInfoDictionaryKey: "NadaAppGroup") as? String ?? ""
        let candidates = (declared.isEmpty ? [] : [declared]) + Preferences.provisionedGroups()
        return candidates.first { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil } ?? declared
    }()

    static var groupAvailable: Bool {
        !group.isEmpty && FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil
    }

    /// App Groups listed in embedded.mobileprovision, NadaDrive's own first.
    static func provisionedGroups() -> [String] {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              // ISO Latin 1 maps every byte to one character, so the plist bytes survive the round trip.
              let text = String(data: data, encoding: .isoLatin1),
              let start = text.range(of: "<?xml"),
              let end = text.range(of: "</plist>", range: start.lowerBound..<text.endIndex),
              let xml = String(text[start.lowerBound..<end.upperBound]).data(using: .isoLatin1),
              let plist = try? PropertyListSerialization.propertyList(from: xml, format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String] else { return [] }
        let own = groups.filter { $0.localizedCaseInsensitiveContains("nada") }
        return own + groups.filter { !own.contains($0) }
    }

    static var shared: UserDefaults? {
        groupAvailable ? UserDefaults(suiteName: group) : nil
    }

    // Each target gets its own local defaults if signing does not grant the group.
    static var defaults: UserDefaults { shared ?? .standard }
    static let accessKey = "mediaAccessStatusV2"

    static var selection: MusicService? {
        defaults.string(forKey: serviceKey).flatMap(MusicService.init(rawValue:))
    }

    @MainActor
    static func select(_ service: MusicService) {
        let store = defaults
        store.set(service.rawValue, forKey: serviceKey)
        store.removeObject(forKey: noticeKey)
        SharedStore.set(Data(service.rawValue.utf8), forKey: serviceKey)
        WidgetCenter.shared.reloadAllTimelines()
    }
}

/// Data the app hands to its widgets. Uses the App Group when signing provides one.
/// Otherwise (SideStore/AltStore installs without a group) it uses a named pasteboard,
/// which iOS shares only between apps and extensions signed by the same team.
@MainActor
enum SharedStore {
    enum Channel: String { case appGroup = "App Group", pasteboard = "Shared pasteboard" }

    static var channel: Channel { Preferences.shared != nil ? .appGroup : .pasteboard }

    static var description: String {
        Preferences.groupAvailable ? "App Group " + Preferences.group : "Shared pasteboard (no App Group in this install)"
    }

    private static var board: UIPasteboard? {
        let base = Preferences.group.isEmpty ? "id.nadadrive" : Preferences.group
        return UIPasteboard(name: UIPasteboard.Name(base + ".bridge"), create: true)
    }

    private static func type(_ key: String) -> String { "id.nadadrive.bridge." + key }

    static func set(_ data: Data?, forKey key: String) {
        if let group = Preferences.shared {
            if let data { group.set(data, forKey: key) } else { group.removeObject(forKey: key) }
            return
        }
        guard let board else { return }
        var item = board.items.first ?? [:]
        if let data { item[type(key)] = data } else { item.removeValue(forKey: type(key)) }
        board.setItems([item], options: [:])
    }

    static func data(forKey key: String) -> Data? {
        if let group = Preferences.shared { return group.data(forKey: key) }
        guard let value = board?.items.first?[type(key)] else { return nil }
        if let data = value as? Data { return data }
        if let text = value as? String { return Data(text.utf8) }
        return nil
    }

    static func setText(_ text: String?, forKey key: String) {
        set(text.map { Data($0.utf8) }, forKey: key)
    }

    static func text(forKey key: String) -> String? {
        data(forKey: key).flatMap { String(data: $0, encoding: .utf8) }
    }

    /// Widgets report here when they read the bridge, so the app can show it in Diagnostics.
    /// A separate pasteboard, so a widget never overwrites data the app just wrote.
    static let widgetReadKey = "widget.lastRead"

    private static var noteBoard: UIPasteboard? {
        let base = Preferences.group.isEmpty ? "id.nadadrive" : Preferences.group
        return UIPasteboard(name: UIPasteboard.Name(base + ".widget"), create: true)
    }

    static func setWidgetNote(_ text: String) {
        if let group = Preferences.shared { group.set(text, forKey: widgetReadKey) } else { noteBoard?.string = text }
    }

    static var widgetNote: String? {
        if let group = Preferences.shared { return group.string(forKey: widgetReadKey) }
        return noteBoard?.string
    }

    static let lyricStateKey = "lyrics.state"
}
