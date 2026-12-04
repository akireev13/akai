import Foundation
import AuthenticationServices
import CryptoKit
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

enum GoogleAuthError: Error {
    case notConfigured
    case cancelled
    case failed(String)
}

extension GoogleAuthError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return String(localized: "Google sign-in is not configured.")
        case .cancelled:
            return String(localized: "Google sign-in was cancelled.")
        case .failed(let message):
            return message
        }
    }
}

@MainActor
final class GoogleAuth {
    private static let authorizationEndpoint = "https://accounts.google.com/o/oauth2/v2/auth"
    private static let tokenEndpoint = "https://oauth2.googleapis.com/token"
    private static let anchorProvider = GoogleAuthAnchorProvider()
    private static var activeSession: ASWebAuthenticationSession?

    static func idToken(clientID: String, serverClientID: String?) async throws -> String {
        let clientID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clientID.isEmpty else { throw GoogleAuthError.notConfigured }

        let scheme = clientID
            .split(separator: ".")
            .reversed()
            .joined(separator: ".")
        let redirectURI = "\(scheme):/oauth2redirect"
        let verifier = randomString(byteCount: 64)
        let challenge = base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        let state = randomString(byteCount: 32)

        var queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: "openid email profile"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "prompt", value: "select_account")
        ]
        if let serverClientID = serverClientID?.trimmingCharacters(in: .whitespacesAndNewlines), !serverClientID.isEmpty {
            queryItems.append(URLQueryItem(name: "audience", value: serverClientID))
        }
        guard var components = URLComponents(string: authorizationEndpoint) else {
            throw GoogleAuthError.notConfigured
        }
        components.queryItems = queryItems
        guard let authorizationURL = components.url else {
            throw GoogleAuthError.notConfigured
        }

        let callbackURL = try await authorize(url: authorizationURL, callbackScheme: scheme)
        let callbackItems = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? {
            callbackItems.first(where: { $0.name == name })?.value
        }

        if let error = value("error") {
            if error == "access_denied" {
                throw GoogleAuthError.cancelled
            }
            throw GoogleAuthError.failed(value("error_description") ?? error)
        }
        guard value("state") == state else {
            throw GoogleAuthError.failed(String(localized: "Google sign-in returned an unexpected response."))
        }
        guard let code = value("code"), !code.isEmpty else {
            throw GoogleAuthError.failed(String(localized: "Google sign-in did not return an authorization code."))
        }

        return try await exchange(code: code, clientID: clientID, redirectURI: redirectURI, verifier: verifier)
    }

    private static func authorize(url: URL, callbackScheme: String) async throws -> URL {
        var startedSession: ASWebAuthenticationSession?
        defer {
            if let startedSession, activeSession === startedSession {
                activeSession = nil
            }
        }
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
            let once = GoogleAuthResumeOnce(continuation)
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackScheme) { callbackURL, error in
                if let callbackURL {
                    once.resume(with: .success(callbackURL))
                } else if let authError = error as? ASWebAuthenticationSessionError, authError.code == .canceledLogin {
                    once.resume(with: .failure(GoogleAuthError.cancelled))
                } else {
                    let message = error?.localizedDescription ?? String(localized: "Google sign-in failed.")
                    once.resume(with: .failure(GoogleAuthError.failed(message)))
                }
            }
            session.presentationContextProvider = anchorProvider
            session.prefersEphemeralWebBrowserSession = false
            startedSession = session
            activeSession?.cancel()
            activeSession = session
            if !session.start() {
                once.resume(with: .failure(GoogleAuthError.failed(String(localized: "Could not open Google sign-in."))))
            }
        }
    }

    private static func exchange(code: String, clientID: String, redirectURI: String, verifier: String) async throws -> String {
        guard let url = URL(string: tokenEndpoint) else { throw GoogleAuthError.notConfigured }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = formBody([
            ("code", code),
            ("client_id", clientID),
            ("redirect_uri", redirectURI),
            ("code_verifier", verifier),
            ("grant_type", "authorization_code")
        ])

        let result: (Data, URLResponse)
        do {
            result = try await URLSession.shared.data(for: request)
        } catch {
            throw GoogleAuthError.failed(error.localizedDescription)
        }
        let (data, response) = result

        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        if (200..<300).contains(statusCode), let idToken = json["id_token"] as? String, !idToken.isEmpty {
            return idToken
        }
        let message = (json["error_description"] as? String)
            ?? (json["error"] as? String)
            ?? String(localized: "Google did not return an ID token.")
        throw GoogleAuthError.failed(message)
    }

    private static func formBody(_ fields: [(String, String)]) -> Data {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let body = fields
            .map { name, value in
                let encodedName = name.addingPercentEncoding(withAllowedCharacters: allowed) ?? name
                let encodedValue = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
                return "\(encodedName)=\(encodedValue)"
            }
            .joined(separator: "&")
        return Data(body.utf8)
    }

    private static func randomString(byteCount: Int) -> String {
        var generator = SystemRandomNumberGenerator()
        let bytes = (0..<byteCount).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        return base64URL(Data(bytes))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

private final class GoogleAuthResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<URL, Error>?

    init(_ continuation: CheckedContinuation<URL, Error>) {
        self.continuation = continuation
    }

    func resume(with result: Result<URL, Error>) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(with: result)
    }
}

private final class GoogleAuthAnchorProvider: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            GoogleAuthAnchorProvider.currentAnchor()
        }
    }

    @MainActor
    private static func currentAnchor() -> ASPresentationAnchor {
#if os(iOS)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        if let window = scene?.keyWindow ?? scene?.windows.first {
            return window
        }
        if let scene {
            return UIWindow(windowScene: scene)
        }
        return ASPresentationAnchor()
#elseif os(macOS)
        return NSApp.keyWindow ?? NSApp.windows.first ?? ASPresentationAnchor()
#endif
    }
}
