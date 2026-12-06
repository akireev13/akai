import Foundation
#if os(iOS)
import WatchConnectivity

private struct WatchKeyRecord: Codable {
    let baseURL: String
    let apiKey: String
}

private struct WatchRequest {
    let renew: Bool

    init?(_ payload: [String: Any]) {
        guard (payload["request"] as? String) == "key" else { return nil }
        renew = (payload["reason"] as? String) == "unauthorized"
    }
}

@MainActor
final class WatchLink: NSObject {
    typealias Reply = ([String: Any]) -> Void

    static let shared = WatchLink()

    private static let keyAccount = "watch-key"
    private static let deviceName = "Apple Watch"

    private var queue: Task<Void, Never>?
    private var activating = false

    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        if session.delegate == nil {
            session.delegate = self
        }
        guard session.activationState == .notActivated, !activating else { return }
        activating = true
        session.activate()
    }

    func signedIn() {
        enqueue(renew: false, reply: nil)
    }

    func languageChanged() {
        guard let session = readySession() else { return }
        if AccountStore.shared.credentials == nil {
            deliver(Self.signedOutPayload(), session: session)
        } else {
            enqueue(renew: false, reply: nil)
        }
    }

    func signedOut() {
        let record = Keychain.data(for: Self.keyAccount).flatMap { try? JSONDecoder().decode(WatchKeyRecord.self, from: $0) }
        Keychain.set(nil, for: Self.keyAccount)
        if let record, let baseURL = URL(string: record.baseURL) {
            let client = HubClient(baseURL: baseURL, apiKey: record.apiKey)
            Task {
                if let devices = try? await client.devices(), let watch = devices.first(where: \.current) {
                    try? await client.revokeDevice(watch.id)
                }
            }
        }
        guard let session = readySession() else { return }
        deliver(Self.signedOutPayload(), session: session)
    }

    private func activationCompleted(_ activated: Bool) {
        activating = false
        if activated {
            sync()
        }
    }

    private func sync() {
        guard let session = readySession() else { return }
        if AccountStore.shared.credentials == nil {
            let context = session.applicationContext
            if !context.isEmpty, (context["signedOut"] as? Bool) != true {
                deliver(Self.signedOutPayload(), session: session)
            }
            return
        }
        enqueue(renew: false, reply: nil)
    }

    private func handle(_ request: WatchRequest, reply: Reply?) {
        enqueue(renew: request.renew, reply: reply)
    }

    private func enqueue(renew: Bool, reply: Reply?) {
        let previous = queue
        queue = Task {
            await previous?.value
            await self.push(renew: renew, reply: reply)
        }
    }

    private func push(renew: Bool, reply: Reply?) async {
        guard let session = readySession() else {
            reply?([:])
            return
        }
        guard let credentials = AccountStore.shared.credentials else {
            let payload = Self.signedOutPayload()
            deliver(payload, session: session)
            reply?(payload)
            return
        }
        if renew {
            Keychain.set(nil, for: Self.keyAccount)
        }
        guard let key = await watchKey(for: credentials) else {
            reply?(["error": "unavailable"])
            return
        }
        guard AccountStore.shared.credentials?.apiKey == credentials.apiKey else {
            reply?([:])
            return
        }
        let payload: [String: Any] = [
            "baseURL": credentials.baseURL.absoluteString,
            "apiKey": key,
            "name": credentials.display ?? credentials.name ?? "",
            "language": AppLanguage.stored.rawValue,
            "languageCode": AppLanguage.code,
            "sentAt": Date().timeIntervalSince1970,
        ]
        let context = session.applicationContext
        let current = (context["apiKey"] as? String) == key && (context["baseURL"] as? String) == credentials.baseURL.absoluteString && (context["language"] as? String) == AppLanguage.stored.rawValue && (context["languageCode"] as? String) == AppLanguage.code
        if !current || reply != nil {
            deliver(payload, session: session)
        }
        reply?(payload)
    }

    private func watchKey(for credentials: HubCredentials) async -> String? {
        let baseURL = credentials.baseURL.absoluteString
        if let data = Keychain.data(for: Self.keyAccount),
           let record = try? JSONDecoder().decode(WatchKeyRecord.self, from: data),
           record.baseURL == baseURL {
            return record.apiKey
        }
        let client = HubClient(credentials)
        do {
            if let devices = try? await client.devices(), let mine = devices.first(where: \.current) {
                for device in devices where device.name == Self.deviceName && device.addedBy == mine.id {
                    try? await client.revokeDevice(device.id)
                }
            }
            let key = try await client.addDevice(name: Self.deviceName)
            guard AccountStore.shared.credentials?.apiKey == credentials.apiKey else { return nil }
            if let data = try? JSONEncoder().encode(WatchKeyRecord(baseURL: baseURL, apiKey: key.apiKey)) {
                Keychain.set(data, for: Self.keyAccount)
            }
            return key.apiKey
        } catch {
            AccountStore.shared.handle(error)
            return nil
        }
    }

    private func readySession() -> WCSession? {
        guard WCSession.isSupported() else { return nil }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return nil }
        return session
    }

    private func deliver(_ payload: [String: Any], session: WCSession) {
        do {
            try session.updateApplicationContext(payload)
        } catch {
            session.transferUserInfo(payload)
        }
    }

    private static func signedOutPayload() -> [String: Any] {
        ["signedOut": true, "language": AppLanguage.stored.rawValue, "languageCode": AppLanguage.code, "sentAt": Date().timeIntervalSince1970]
    }
}

extension WatchLink: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let activated = activationState == .activated
        Task { @MainActor in
            WatchLink.shared.activationCompleted(activated)
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        WCSession.default.activate()
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        Task { @MainActor in
            WatchLink.shared.sync()
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let request = WatchRequest(message) else { return }
        Task { @MainActor in
            WatchLink.shared.handle(request, reply: nil)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        guard let request = WatchRequest(message) else {
            replyHandler([:])
            return
        }
        Task { @MainActor in
            WatchLink.shared.handle(request, reply: replyHandler)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        guard let request = WatchRequest(userInfo) else { return }
        Task { @MainActor in
            WatchLink.shared.handle(request, reply: nil)
        }
    }
}
#else
@MainActor
final class WatchLink: NSObject {
    static let shared = WatchLink()

    func activate() {}

    func signedIn() {}

    func languageChanged() {}

    func signedOut() {}
}
#endif
