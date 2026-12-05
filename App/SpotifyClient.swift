import Foundation
import AuthenticationServices
import CryptoKit
import Security
import UIKit

struct SpotifyProblem: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// The Spotify track that is playing, as last reported by the Web API.
struct SpotifyState: Equatable {
    var trackID: String
    var title: String
    var artist: String
    var album: String
    var duration: Double
    var progress: Double
    var measured: Date
    var playing: Bool
    var imageURL: URL?

    func position(at date: Date) -> Double {
        min(duration, max(0, progress + (playing ? date.timeIntervalSince(measured) : 0)))
    }
}

/// Reads what Spotify is playing through the Spotify Web API (Authorization Code
/// with PKCE, no client secret). Needs a Client ID from developer.spotify.com.
@MainActor
final class SpotifyClient: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = SpotifyClient()
    static let redirect = "nadadrive://spotify-callback"
    private static let scopes = "user-read-currently-playing user-read-playback-state user-modify-playback-state"
    private static let refreshKey = "spotify.refreshToken"

    @Published var clientID = UserDefaults.standard.string(forKey: "spotify.clientID") ?? "" {
        didSet { UserDefaults.standard.set(clientID.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "spotify.clientID") }
    }
    @Published private(set) var connected = false
    @Published private(set) var status = ""
    @Published private(set) var state: SpotifyState?
    @Published private(set) var artwork: Data?
    private var artworkURL: URL?
    private var access: String?
    private var expires = Date.distantPast
    private var retryAfter = Date.distantPast
    private var authSession: ASWebAuthenticationSession?
    private(set) var lastPoll = Date.distantPast

    override init() {
        super.init()
        connected = Keychain.read(Self.refreshKey) != nil
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
            return windows.first(where: \.isKeyWindow) ?? windows.first ?? ASPresentationAnchor()
        }
    }

    // MARK: Sign in

    func connect() async {
        let id = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { status = "Enter your Spotify Client ID first."; return }
        let verifier = Self.randomVerifier()
        var parts = URLComponents(string: "https://accounts.spotify.com/authorize")!
        parts.queryItems = [
            .init(name: "client_id", value: id),
            .init(name: "response_type", value: "code"),
            .init(name: "redirect_uri", value: Self.redirect),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "code_challenge", value: Self.challenge(for: verifier)),
            .init(name: "scope", value: Self.scopes)
        ]
        guard let url = parts.url else { return }
        status = "Opening Spotify sign-in…"
        do {
            let callback: URL = try await withCheckedThrowingContinuation { continuation in
                let session = ASWebAuthenticationSession(url: url, callbackURLScheme: "nadadrive") { url, error in
                    if let url { continuation.resume(returning: url) }
                    else { continuation.resume(throwing: error ?? SpotifyProblem("Sign-in was cancelled.")) }
                }
                session.presentationContextProvider = self
                session.prefersEphemeralWebBrowserSession = false
                authSession = session
                if !session.start() { continuation.resume(throwing: SpotifyProblem("Could not open the Spotify sign-in page.")) }
            }
            authSession = nil
            let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
            if let problem = items.first(where: { $0.name == "error" })?.value {
                throw SpotifyProblem("Spotify refused the sign-in: " + problem)
            }
            guard let code = items.first(where: { $0.name == "code" })?.value else { throw SpotifyProblem("Spotify did not return a sign-in code.") }
            try await token([
                "grant_type": "authorization_code", "code": code, "redirect_uri": Self.redirect,
                "client_id": id, "code_verifier": verifier
            ])
            connected = true
            status = "Connected to Spotify."
            await refreshState()
        } catch {
            authSession = nil
            status = error.localizedDescription
        }
    }

    func disconnect() {
        Keychain.delete(Self.refreshKey)
        access = nil
        expires = .distantPast
        connected = false
        state = nil
        artwork = nil
        artworkURL = nil
        status = "Disconnected from Spotify."
    }

    // MARK: Tokens

    private func token(_ form: [String: String]) async throws {
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(form.map { Self.encode($0.key) + "=" + Self.encode($0.value) }.joined(separator: "&").utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        struct Reply: Decodable { let access_token: String; let expires_in: Double; let refresh_token: String? }
        guard code == 200, let reply = try? JSONDecoder().decode(Reply.self, from: data) else {
            let text = String(data: data, encoding: .utf8) ?? ""
            if code == 400 && text.contains("invalid_grant") {
                disconnect()
                throw SpotifyProblem("Spotify sign-in expired. Connect again.")
            }
            throw SpotifyProblem("Spotify token request failed (\(code)).")
        }
        access = reply.access_token
        expires = Date().addingTimeInterval(reply.expires_in)
        if let refresh = reply.refresh_token { Keychain.write(refresh, for: Self.refreshKey) }
    }

    private func validToken() async throws -> String {
        if let access, expires > Date().addingTimeInterval(30) { return access }
        guard let refresh = Keychain.read(Self.refreshKey) else {
            connected = false
            throw SpotifyProblem("Not connected to Spotify.")
        }
        try await token(["grant_type": "refresh_token", "refresh_token": refresh,
                         "client_id": clientID.trimmingCharacters(in: .whitespacesAndNewlines)])
        guard let access else { throw SpotifyProblem("No Spotify access token.") }
        return access
    }

    // MARK: Player

    private struct Playing: Decodable {
        let is_playing: Bool
        let progress_ms: Double?
        let item: Track?
    }
    private struct Track: Decodable {
        let id: String?
        let name: String
        let duration_ms: Double
        let artists: [Named]?
        let album: Album?
    }
    private struct Named: Decodable { let name: String }
    private struct Album: Decodable {
        let name: String
        let images: [Picture]?
    }
    private struct Picture: Decodable {
        let url: String
        let width: Int?
    }

    /// Asks Spotify what is playing. Call every few seconds while following Spotify.
    func refreshState() async {
        guard connected, Date() >= retryAfter else { return }
        lastPoll = Date()
        do {
            let bearer = try await validToken()
            var request = URLRequest(url: URL(string: "https://api.spotify.com/v1/me/player/currently-playing?additional_types=track")!)
            request.setValue("Bearer " + bearer, forHTTPHeaderField: "Authorization")
            request.timeoutInterval = 8
            let sent = Date()
            let (data, response) = try await URLSession.shared.data(for: request)
            let received = Date()
            guard let http = response as? HTTPURLResponse else { return }
            switch http.statusCode {
            case 200:
                let reply = try JSONDecoder().decode(Playing.self, from: data)
                guard let track = reply.item else { state = nil; return }
                let images = track.album?.images ?? []
                let picture = images.filter { ($0.width ?? 0) >= 200 }.min { ($0.width ?? 0) < ($1.width ?? 0) } ?? images.first
                let next = SpotifyState(
                    trackID: track.id ?? track.name, title: track.name,
                    artist: (track.artists ?? []).map(\.name).joined(separator: ", "),
                    album: track.album?.name ?? "", duration: track.duration_ms / 1000,
                    progress: (reply.progress_ms ?? 0) / 1000,
                    // The position was measured roughly half-way through the request.
                    measured: sent.addingTimeInterval(received.timeIntervalSince(sent) / 2),
                    playing: reply.is_playing, imageURL: picture.flatMap { URL(string: $0.url) })
                state = next
                status = ""
                if next.imageURL != artworkURL { await loadArtwork(next.imageURL) }
            case 204:
                state = nil
            case 401:
                access = nil
            case 403:
                status = "Spotify refused access. The Spotify app owner needs Premium, and your account must be added under User Management."
            case 429:
                let wait = Double(http.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 10
                retryAfter = Date().addingTimeInterval(wait)
                status = "Spotify asked NadaDrive to slow down for \(Int(wait)) s."
            default:
                status = "Spotify returned \(http.statusCode)."
            }
        } catch {
            status = error.localizedDescription
        }
    }

    private func loadArtwork(_ url: URL?) async {
        artworkURL = url
        guard let url else { artwork = nil; return }
        if let download = try? await URLSession.shared.data(from: url),
           let image = UIImage(data: download.0) {
            artwork = image.preparingThumbnail(of: CGSize(width: 240, height: 240))?.jpegData(compressionQuality: 0.75) ?? download.0
        }
    }

    func control(_ action: TransportAction) async {
        guard connected else { return }
        do {
            let bearer = try await validToken()
            let route: (path: String, method: String)
            switch action {
            case .previous: route = ("previous", "POST")
            case .next: route = ("next", "POST")
            case .toggle: route = (state?.playing == true ? "pause" : "play", "PUT")
            }
            var request = URLRequest(url: URL(string: "https://api.spotify.com/v1/me/player/" + route.path)!)
            request.httpMethod = route.method
            request.setValue("Bearer " + bearer, forHTTPHeaderField: "Authorization")
            let (_, response) = try await URLSession.shared.data(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if code == 403 { status = "Spotify playback control needs Premium." }
            try? await Task.sleep(nanoseconds: 450_000_000)
            await refreshState()
        } catch {
            status = error.localizedDescription
        }
    }

    // MARK: Helpers

    private static func encode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private static func randomVerifier() -> String {
        let chars = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        var generator = SystemRandomNumberGenerator()
        return String((0..<64).map { _ in chars[Int(generator.next() % UInt64(chars.count))] })
    }

    private static func challenge(for verifier: String) -> String {
        Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// Minimal Keychain storage for the Spotify refresh token.
enum Keychain {
    private static let service = "NadaDrive.Spotify"

    static func read(_ account: String) -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: account, kSecReturnData as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitOne]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func write(_ value: String, for account: String) {
        delete(account)
        let item: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                   kSecAttrAccount as String: account, kSecValueData as String: Data(value.utf8),
                                   kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]
        SecItemAdd(item as CFDictionary, nil)
    }

    static func delete(_ account: String) {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: account]
        SecItemDelete(query as CFDictionary)
    }
}
