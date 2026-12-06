# NadaDrive

Time-synced lyrics for the song you are listening to — on the iPhone Lock Screen, in the Dynamic Island, on the CarPlay Dashboard and in Home Screen and CarPlay widgets.

**Version 1.5.4** · iOS 26 · iPhone + CarPlay · made by GS

## Download

[Install NadaDrive with AltStore Classic](https://swlgnt.github.io/NadaDrive/) · [AltStore source URL](https://swlgnt.github.io/NadaDrive/source.json)

**[⬇︎ Download NadaDrive.ipa (latest release)](https://github.com/swlgnt/NadaDrive/releases/latest/download/NadaDrive.ipa)** · [All releases](https://github.com/swlgnt/NadaDrive/releases)

The IPA is not signed for the App Store. Install it with SideStore or AltStore, which sign it with your own Apple ID.

## Screenshots

| Lock Screen | Dynamic Island | Now Playing | Lyrics | Style |
|---|---|---|---|---|
| <img src="screenshots/01-lock-screen.png" width="180"> | <img src="screenshots/02-dynamic-island.png" width="180"> | <img src="screenshots/03-now-playing.png" width="180"> | <img src="screenshots/04-lyrics.png" width="180"> | <img src="screenshots/05-style-layout.png" width="180"> |

| Card background | Music apps | Widgets & automation | Diagnostics | About |
|---|---|---|---|---|
| <img src="screenshots/06-style-background.png" width="180"> | <img src="screenshots/07-settings-music-apps.png" width="180"> | <img src="screenshots/08-settings-widgets.png" width="180"> | <img src="screenshots/09-settings-diagnostics.png" width="180"> | <img src="screenshots/10-about.png" width="180"> |

## Features

- **Follows Apple Music automatically**: lyrics start when a song plays, change with Next/Previous and end when the music stops. No need to open the app.
- **Spotify** support through the Spotify Web API (needs your own Client ID; the account that owns it needs Spotify Premium).
- **Manual timing** for YouTube Music and other apps that do not share what they play, plus audio files and your own LRC.
- **Live Activity** on the Lock Screen, in the Dynamic Island and on the CarPlay Dashboard, with a ⟳ sync button.
- **Widgets**: *Lyrics* (small, medium, large) and *Now Playing* (player with cover art; player + lyrics in medium and large).
- **Lyric layouts**: current line, current + next, three lines or the whole verse. Long lines wrap, shrink to one line or split into timed pages — never cut off with “…”.
- **Card backgrounds**: System, Glass, Frost, solid colours, gradients, or your own colour and gradient (linear, radial, angular).
- **Smarter lyric search** on [LRCLIB](https://lrclib.net), and your own LRC saved per song.
- Picture in Picture floating lyrics, Shortcuts actions, and a diagnostic log.

## Build and install

Requirements: a Mac with Xcode 26 and an iPhone on iOS 26.

1. Open `NadaDrive.xcodeproj`, or run `bash Sign-NadaDrive-IPA.sh` to build an IPA.
2. Change `NADA_BASE_ID` in `Config.xcconfig` to your own reverse-DNS identifier.
3. Install with Xcode, SideStore or AltStore.

Detailed notes (in Indonesian) are in [`BACA-DULU.md`](BACA-DULU.md).

## Notes

- Apple does not let third-party apps read Apple Music's own lyrics, so lyrics come from LRCLIB or from an LRC you provide.
- YouTube Music does not share what it is playing with other apps; use Manual timing for it.
- iOS pauses CarPlay Dashboard drawing while the iPhone screen is fully off.

## Contact

WhatsApp 0812-1661-312 · maceaseapp@gmail.com

NadaDrive is a personal project and is not affiliated with Apple, Spotify or Google.
