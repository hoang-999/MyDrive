import Foundation
import AuthenticationServices
import CryptoKit
import Security
import UIKit

enum AuthError: LocalizedError {
    case invalidClientID
    case missingAuthCode
    case tokenExchangeFailed(String)
    case notAuthenticated
    case userCancelled

    var errorDescription: String? {
        switch self {
        case .invalidClientID:
            return "Client ID không hợp lệ. Vui lòng nhập Google iOS OAuth Client ID (dạng xxx.apps.googleusercontent.com)."
        case .missingAuthCode:
            return "Không nhận được mã xác thực từ Google."
        case .tokenExchangeFailed(let msg):
            return "Lỗi lấy token: \(msg)"
        case .notAuthenticated:
            return "Chưa đăng nhập Google Drive."
        case .userCancelled:
            return "Đã hủy đăng nhập."
        }
    }
}

struct OAuthToken: Codable {
    let accessToken: String
    let refreshToken: String?
    let expiresAt: Date
    let tokenType: String
}

@MainActor
final class AuthService: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = AuthService()

    @Published var isAuthenticated: Bool = false
    @Published var clientID: String {
        didSet {
            UserDefaults.standard.set(clientID, forKey: "google_oauth_client_id")
        }
    }
    @Published var isSigningIn: Bool = false
    @Published var authError: String?

    private let keychainService = "com.yourname.mydrive.oauth"
    private let tokenAccount = "google_drive_token"
    private var currentToken: OAuthToken?
    private var authSession: ASWebAuthenticationSession?

    private let scopes = [
        "https://www.googleapis.com/auth/drive",
        "https://www.googleapis.com/auth/userinfo.email",
        "https://www.googleapis.com/auth/userinfo.profile"
    ]

    override init() {
        self.clientID = UserDefaults.standard.string(forKey: "google_oauth_client_id") ?? ""
        super.init()
        if let saved = loadTokenFromKeychain() {
            self.currentToken = saved
            self.isAuthenticated = true
        }
    }

    var redirectScheme: String? {
        let trimmed = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasSuffix(".apps.googleusercontent.com") else { return nil }
        let prefix = trimmed.replacingOccurrences(of: ".apps.googleusercontent.com", with: "")
        guard !prefix.isEmpty else { return nil }
        return "com.googleusercontent.apps.\(prefix)"
    }

    var redirectURI: String? {
        guard let scheme = redirectScheme else { return nil }
        return "\(scheme):/oauth2redirect"
    }

    func signIn() async {
        authError = nil
        let trimmedID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let scheme = redirectScheme, let redirect = redirectURI else {
            authError = AuthError.invalidClientID.localizedDescription
            return
        }

        isSigningIn = true
        defer { isSigningIn = false }

        do {
            let verifier = Self.generateCodeVerifier()
            let challenge = Self.generateCodeChallenge(from: verifier)

            var components = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
            components.queryItems = [
                URLQueryItem(name: "client_id", value: trimmedID),
                URLQueryItem(name: "redirect_uri", value: redirect),
                URLQueryItem(name: "response_type", value: "code"),
                URLQueryItem(name: "scope", value: scopes.joined(separator: " ")),
                URLQueryItem(name: "code_challenge", value: challenge),
                URLQueryItem(name: "code_challenge_method", value: "S256"),
                URLQueryItem(name: "access_type", value: "offline"),
                URLQueryItem(name: "prompt", value: "consent")
            ]

            guard let authURL = components.url else {
                throw AuthError.invalidClientID
            }

            let callbackURL = try await startWebAuthSession(url: authURL, callbackScheme: scheme)
            guard let callbackComponents = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false),
                  let code = callbackComponents.queryItems?.first(where: { $0.name == "code" })?.value else {
                throw AuthError.missingAuthCode
            }

            let token = try await exchangeCodeForToken(
                code: code,
                clientID: trimmedID,
                redirectURI: redirect,
                codeVerifier: verifier
            )
            saveTokenToKeychain(token)
            self.currentToken = token
            self.isAuthenticated = true
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            authError = AuthError.userCancelled.localizedDescription
        } catch {
            authError = error.localizedDescription
        }
    }

    func signOut() {
        deleteTokenFromKeychain()
        currentToken = nil
        isAuthenticated = false
    }

    func validAccessToken() async throws -> String {
        guard let token = currentToken else {
            throw AuthError.notAuthenticated
        }
        if token.expiresAt > Date().addingTimeInterval(60) {
            return token.accessToken
        }
        guard let refreshToken = token.refreshToken else {
            signOut()
            throw AuthError.notAuthenticated
        }
        let refreshed = try await refreshAccessToken(refreshToken: refreshToken)
        saveTokenToKeychain(refreshed)
        self.currentToken = refreshed
        return refreshed.accessToken
    }

    // MARK: - ASWebAuthenticationSession

    private func startWebAuthSession(url: URL, callbackScheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: url,
                callbackURLScheme: callbackScheme
            ) { callbackURL, error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else if let callbackURL = callbackURL {
                    continuation.resume(returning: callbackURL)
                } else {
                    continuation.resume(throwing: AuthError.missingAuthCode)
                }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.authSession = session
            session.start()
        }
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            let scenes = UIApplication.shared.connectedScenes
            let windowScene = scenes.first { $0.activationState == .foregroundActive } as? UIWindowScene
            return windowScene?.windows.first { $0.isKeyWindow } ?? ASPresentationAnchor()
        }
    }

    // MARK: - Token Exchange & Refresh

    private func exchangeCodeForToken(
        code: String,
        clientID: String,
        redirectURI: String,
        codeVerifier: String
    ) async throws -> OAuthToken {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let params: [String: String] = [
            "code": code,
            "client_id": clientID,
            "redirect_uri": redirectURI,
            "grant_type": "authorization_code",
            "code_verifier": codeVerifier
        ]
        request.httpBody = Self.formURLEncoded(params)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw AuthError.tokenExchangeFailed(body)
        }

        let decoded = try JSONDecoder().decode(TokenResponse.self, from: data)
        return OAuthToken(
            accessToken: decoded.access_token,
            refreshToken: decoded.refresh_token,
            expiresAt: Date().addingTimeInterval(TimeInterval(decoded.expires_in)),
            tokenType: decoded.token_type
        )
    }

    private func refreshAccessToken(refreshToken: String) async throws -> OAuthToken {
        let trimmedID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedID.isEmpty else { throw AuthError.invalidClientID }

        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let params: [String: String] = [
            "client_id": trimmedID,
            "refresh_token": refreshToken,
            "grant_type": "refresh_token"
        ]
        request.httpBody = Self.formURLEncoded(params)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? "Refresh failed"
            throw AuthError.tokenExchangeFailed(body)
        }

        let decoded = try JSONDecoder().decode(TokenResponse.self, from: data)
        return OAuthToken(
            accessToken: decoded.access_token,
            refreshToken: decoded.refresh_token ?? refreshToken,
            expiresAt: Date().addingTimeInterval(TimeInterval(decoded.expires_in)),
            tokenType: decoded.token_type
        )
    }

    // MARK: - PKCE Helpers

    private static func generateCodeVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64URLEncodedString()
    }

    private static func generateCodeChallenge(from verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return Data(digest).base64URLEncodedString()
    }

    private static func formURLEncoded(_ params: [String: String]) -> Data? {
        var components = URLComponents()
        components.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        return components.percentEncodedQuery?.data(using: .utf8)
    }

    // MARK: - Keychain

    private func saveTokenToKeychain(_ token: OAuthToken) {
        guard let data = try? JSONEncoder().encode(token) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: tokenAccount
        ]
        SecItemDelete(query as CFDictionary)
        var attributes = query
        attributes[kSecValueData as String] = data
        SecItemAdd(attributes as CFDictionary, nil)
    }

    private func loadTokenFromKeychain() -> OAuthToken? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: tokenAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(OAuthToken.self, from: data)
    }

    private func deleteTokenFromKeychain() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: tokenAccount
        ]
        SecItemDelete(query as CFDictionary)
    }
}

private struct TokenResponse: Decodable {
    let access_token: String
    let expires_in: Int
    let refresh_token: String?
    let token_type: String
}

private extension Data {
    func base64URLEncodedString() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
