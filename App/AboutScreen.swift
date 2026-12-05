import SwiftUI
import UIKit

struct ChangeLogEntry: Identifiable {
    let version: String
    let date: String
    let notes: [String]
    var id: String { version }

    /// Newest first. The About screen shows the latest three.
    static let all: [ChangeLogEntry] = [
        .init(version: "1.5.4", date: "3 December 2026", notes: [
            "Now Playing widget (player + lyrics) shows lyrics even when the app's data cannot reach widgets: it reads Apple Music and finds the lyrics itself.",
            "Widgets fetch missing cover art from the iTunes catalogue and keep it cached."
        ]),
        .init(version: "1.5.3", date: "2 December 2026", notes: [
            "Smarter lyric search: handles “feat.”, several artists, remaster and edit labels, and small duration differences.",
            "Save your own LRC for a song without lyrics; it is used every time the song plays.",
            "Optional estimated timing when only unsynced lyrics exist."
        ]),
        .init(version: "1.5.2", date: "2 December 2026", notes: [
            "Now Playing widget, medium size: player on the left, lyrics on the right.",
            "Now Playing widget, large size: cover, song bar, player, then lyrics.",
            "Cover art for songs streamed from Apple Music, with the iTunes catalogue as a backup source."
        ]),
        .init(version: "1.5.1", date: "2 December 2026", notes: [
            "Lyrics widget no longer freezes: it is only refreshed for a new song, play/pause or a jump, and changes lines by itself in between.",
            "Dynamic Island: lyrics stay light and readable with every card background.",
            "Song title is shown together with the artist."
        ]),
        .init(version: "1.5.0", date: "2 December 2026", notes: [
            "New tabs at the bottom: Now Playing, Lyrics, Style, Settings and About.",
            "Pick any colour for the card, or build your own gradient with two or three colours.",
            "Gradient types: linear (four directions), radial and angular.",
            "Card background picker redrawn so the tiles no longer overlap.",
            "Now Playing tab with large cover art, playback controls and a live lyric preview."
        ]),
        .init(version: "1.4.1", date: "2 December 2026", notes: [
            "Lyrics widget: finds the App Group that SideStore/AltStore really created, so the widget can read the lyrics.",
            "Lyrics widget can read Apple Music by itself when the app's data is not available.",
            "Dynamic Island option: Icons or Hidden, while the Live Activity keeps running."
        ]),
        .init(version: "1.4.0", date: "2 December 2026", notes: [
            "Lyric layouts: current line, current + next, three lines or the whole verse.",
            "Long lines wrap, shrink to one line or split into timed pages — never cut off with “…”.",
            "Card backgrounds: Glass, Frost, solid colours and gradients.",
            "Lyrics now appear in the Home Screen and CarPlay widgets.",
            "One Now Playing widget with cover art that detects Apple Music, Spotify or YouTube Music.",
            "Spotify lyrics follow automatically after connecting a Spotify account.",
            "English interface and this About page."
        ]),
        .init(version: "1.3.3", date: "2 December 2026", notes: [
            "Lyrics start and stop automatically with Apple Music.",
            "A song without lyrics no longer ends the session.",
            "⟳ Sync button on the Live Activity, location backup and a diagnostic log."
        ]),
        .init(version: "1.3.2", date: "2 December 2026", notes: [
            "Background keeper so the Live Activity keeps changing on the Lock Screen."
        ])
    ]
}

struct AboutScreen: View {
    @State private var chooseMail = false
    @State private var copied = false

    private static let email = "maceaseapp@gmail.com"
    private static let phoneDisplay = "0812-1661-312"
    private static let whatsApp = "628121661312"
    private static let subject = "NadaDrive feedback"

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "–"
        let build = info?["CFBundleVersion"] as? String ?? "–"
        return "Version \(short) (\(build))"
    }

    var body: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    Image(systemName: "quote.bubble.fill")
                        .font(.system(size: 44, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 84, height: 84)
                        .background(LinearGradient(colors: [Color(red: 0.05, green: 0.38, blue: 0.42), Color(red: 0.25, green: 0.12, blue: 0.47)],
                                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    Text("NadaDrive").font(.title2.bold())
                    Text(version).font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }

            Section("About the app") {
                Text("NadaDrive shows time-synced lyrics for the song you are listening to — on the Lock Screen, in the CarPlay Dashboard, in widgets and in a floating Picture in Picture window. It follows Apple Music and Spotify automatically, keeps up with Next and Previous, and lets you style the lyric card the way you like.")
                Text("Lyrics come from LRCLIB, a free community database. NadaDrive is a personal project and is not affiliated with Apple, Spotify or Google. Please only look at lyrics while parked, or let a passenger read them.")
                    .font(.footnote).foregroundStyle(.secondary)
            }

            Section("What's new") {
                ForEach(ChangeLogEntry.all.prefix(3)) { entry in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Version " + entry.version).font(.headline)
                            Spacer()
                            Text(entry.date).font(.caption).foregroundStyle(.secondary)
                        }
                        ForEach(entry.notes, id: \.self) { note in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text("•")
                                Text(note).font(.subheadline)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            Section {
                LabeledContent("Made by", value: "Galandaru Swalaganata")
                Button {
                    open("https://wa.me/" + Self.whatsApp, fallback: nil)
                } label: {
                    Label("WhatsApp " + Self.phoneDisplay, systemImage: "message.fill")
                }
                Button {
                    chooseMail = true
                } label: {
                    Label(Self.email, systemImage: "envelope.fill")
                }
                if copied { Text("Email address copied.").font(.footnote).foregroundStyle(.secondary) }
            } header: { Text("Developer") } footer: {
                Text("Questions, ideas or bugs are welcome. Copy the diagnostic log from Lyrics → Diagnostics and send it along if something does not work.")
            }
        }
        .navigationTitle("About")
        .confirmationDialog("Send an email with…", isPresented: $chooseMail, titleVisibility: .visible) {
            Button("Default Mail app") { open(mailto, fallback: nil) }
            Button("Gmail") { open("googlegmail://co?to=\(Self.email)&subject=\(encodedSubject)", fallback: mailto) }
            Button("Outlook") { open("ms-outlook://compose?to=\(Self.email)&subject=\(encodedSubject)", fallback: mailto) }
            Button("Yahoo Mail") { open("ymail://mail/compose?to=\(Self.email)&subject=\(encodedSubject)", fallback: mailto) }
            Button("Spark") { open("readdle-spark://compose?recipient=\(Self.email)&subject=\(encodedSubject)", fallback: mailto) }
            Button("Copy address") {
                UIPasteboard.general.string = Self.email
                copied = true
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text(Self.email)
        }
    }

    private var encodedSubject: String {
        Self.subject.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? Self.subject
    }

    private var mailto: String { "mailto:\(Self.email)?subject=\(encodedSubject)" }

    /// Opens a link; if that app is not installed, opens the fallback (the default mail app).
    private func open(_ address: String, fallback: String?) {
        guard let url = URL(string: address) else { return }
        UIApplication.shared.open(url, options: [:]) { success in
            if !success, let fallback, let other = URL(string: fallback) {
                UIApplication.shared.open(other)
            }
        }
    }
}
