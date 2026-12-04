import AuthenticationServices
import CryptoKit
import Foundation
import Security
import UIKit

@MainActor
final class SpotifyAuthManager: NSObject, ObservableObject {
    static let redirectURI = "glasslyrics://callback"
    static let scopes = [
        "user-read-currently-playing",
        "user-read-playback-state",
        "user-modify-playback-state"
    ].joined(separator: " ")

    @Published var clientID: String {
        didSet {
            UserDefaults.standard.set(clientID.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "spotify_client_id")
        }
    }
    @Published private(set) var isAuthenticated: Bool = false
    @Published var authError: String?

    private var accessToken: String?
    private var refreshToken: String?
    private var tokenExpiration: Date = .distantPast
    private var currentCodeVerifier: String?
    private var authSession: ASWebAuthenticationSession?

    private let keychainService = "com.glasslyrics.spotify"

    override init() {
        self.clientID = UserDefaults.standard.string(forKey: "spotify_client_id") ?? ""
        super.init()
        loadTokensFromKeychain()
    }

    var hasValidClientID: Bool {
        !clientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func signIn() {
        let cleanClientID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanClientID.isEmpty else {
            authError = "Enter your Spotify Client ID in Settings first."
            return
        }

        authError = nil
        let verifier = generateCodeVerifier()
        let challenge = generateCodeChallenge(from: verifier)
        currentCodeVerifier = verifier

        var components = URLComponents(string: "https://accounts.spotify.com/authorize")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: cleanClientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "scope", value: Self.scopes),
            URLQueryItem(name: "show_dialog", value: "false")
        ]

        guard let authURL = components.url else {
            authError = "Failed to construct Spotify authorization URL."
            return
        }

        let session = ASWebAuthenticationSession(
            url: authURL,
            callbackURLScheme: "glasslyrics"
        ) { [weak self] callbackURL, error in
            Task { @MainActor in
                guard let self else { return }
                if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
                    return
                }
                if let error {
                    self.authError = error.localizedDescription
                    return
                }
                guard let callbackURL else {
                    self.authError = "No callback received from Spotify."
                    return
                }
                await self.handleCallback(url: callbackURL)
            }
        }
        session.presentationContextProvider = self
        session.prefersEphemeralWebBrowserSession = false
        self.authSession = session
        session.start()
    }

    func handleCallback(url: URL) async {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        if let err = components.queryItems?.first(where: { $0.name == "error" })?.value {
            authError = "Spotify login error: \(err)"
            return
        }
        guard let code = components.queryItems?.first(where: { $0.name == "code" })?.value,
              let verifier = currentCodeVerifier else {
            authError = "Missing authorization code."
            return
        }

        await exchangeCodeForTokens(code: code, verifier: verifier)
    }

    func validAccessToken() async throws -> String {
        if let token = accessToken, Date() < tokenExpiration.addingTimeInterval(-60) {
            return token
        }
        if let refresh = refreshToken {
            try await refreshAccessToken(using: refresh)
            if let token = accessToken {
                return token
            }
        }
        throw SpotifyError.notAuthenticated
    }

    func signOut() {
        accessToken = nil
        refreshToken = nil
        tokenExpiration = .distantPast
        isAuthenticated = false
        deleteKeychainItem(account: "access_token")
        deleteKeychainItem(account: "refresh_token")
        UserDefaults.standard.removeObject(forKey: "spotify_token_expiration")
    }

    // MARK: - Token Exchange

    private func exchangeCodeForTokens(code: String, verifier: String) async {
        let cleanClientID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let params: [String: String] = [
            "client_id": cleanClientID,
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": Self.redirectURI,
            "code_verifier": verifier
        ]
        request.httpBody = formEncodedBody(params)

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                let body = String(data: data, encoding: .utf8) ?? "Unknown error"
                authError = "Token exchange failed: \(body)"
                return
            }
            let decoded = try JSONDecoder().decode(SpotifyTokenResponse.self, from: data)
            saveTokens(decoded)
        } catch {
            authError = error.localizedDescription
        }
    }

    private func refreshAccessToken(using refresh: String) async throws {
        let cleanClientID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let params: [String: String] = [
            "client_id": cleanClientID,
            "grant_type": "refresh_token",
            "refresh_token": refresh
        ]
        request.httpBody = formEncodedBody(params)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            signOut()
            throw SpotifyError.notAuthenticated
        }
        let decoded = try JSONDecoder().decode(SpotifyTokenResponse.self, from: data)
        saveTokens(decoded)
    }

    private func saveTokens(_ response: SpotifyTokenResponse) {
        accessToken = response.accessToken
        if let newRefresh = response.refreshToken {
            refreshToken = newRefresh
            saveKeychainItem(account: "refresh_token", value: newRefresh)
        }
        tokenExpiration = Date().addingTimeInterval(TimeInterval(response.expiresIn))
        saveKeychainItem(account: "access_token", value: response.accessToken)
        UserDefaults.standard.set(tokenExpiration.timeIntervalSince1970, forKey: "spotify_token_expiration")
        isAuthenticated = true
        authError = nil
    }

    private func loadTokensFromKeychain() {
        accessToken = readKeychainItem(account: "access_token")
        refreshToken = readKeychainItem(account: "refresh_token")
        let exp = UserDefaults.standard.double(forKey: "spotify_token_expiration")
        tokenExpiration = exp > 0 ? Date(timeIntervalSince1970: exp) : .distantPast
        isAuthenticated = (refreshToken != nil || (accessToken != nil && Date() < tokenExpiration))
    }

    // MARK: - PKCE Helpers

    private func generateCodeVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 64)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64URLEncodedString()
    }

    private func generateCodeChallenge(from verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return Data(digest).base64URLEncodedString()
    }

    private func formEncodedBody(_ params: [String: String]) -> Data? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=")
        return params
            .map { key, value in
                let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
                let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
                return "\(k)=\(v)"
            }
            .joined(separator: "&")
            .data(using: .utf8)
    }

    // MARK: - Keychain

    private func saveKeychainItem(account: String, value: String) {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        var addQuery = query
        addQuery[kSecValueData as String] = data
        SecItemAdd(addQuery as CFDictionary, nil)
    }

    private func readKeychainItem(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    private func deleteKeychainItem(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

extension SpotifyAuthManager: ASWebAuthenticationPresentationContextProviding {
    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
                .first(where: \.isKeyWindow) ?? ASPresentationAnchor()
        }
    }
}

private struct SpotifyTokenResponse: Codable {
    let accessToken: String
    let tokenType: String
    let expiresIn: Int
    let refreshToken: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case tokenType = "token_type"
        case expiresIn = "expires_in"
        case refreshToken = "refresh_token"
    }
}

private extension Data {
    func base64URLEncodedString() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
