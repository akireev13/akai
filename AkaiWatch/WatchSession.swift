import Foundation
import WatchConnectivity

enum PhoneMessage {
    case credentials(HubCredentials)
    case signedOut

    init?(_ payload: [String: Any]) {
        if (payload["signedOut"] as? Bool) == true {
            self = .signedOut
            return
        }
        guard let base = payload["baseURL"] as? String,
              let url = URL(string: base),
              let key = payload["apiKey"] as? String,
              !key.isEmpty else {
            return nil
        }
        let name = (payload["name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        self = .credentials(HubCredentials(baseURL: url, apiKey: key, name: name, display: name, email: nil))
    }
}

@MainActor
final class WatchSession: NSObject {
    static let shared = WatchSession()

    private var activating = false

    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        if session.delegate == nil {
            session.delegate = self
        }
        if session.activationState != .activated, !activating {
            activating = true
            session.activate()
        }
    }

    func requestKey(reason: String? = nil) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else {
            activate()
            return
        }
        var request: [String: Any] = ["request": "key"]
        if let reason {
            request["reason"] = reason
        }
        guard session.isReachable else {
            let queued = session.outstandingUserInfoTransfers.contains { transfer in
                (transfer.userInfo["request"] as? String) == "key" && (transfer.userInfo["reason"] as? String) == reason
            }
            if !queued {
                session.transferUserInfo(request)
            }
            return
        }
        WatchStore.shared.isRequestingKey = true
        session.sendMessage(request, replyHandler: { @Sendable reply in
            AppLanguage.receive(reply)
            let message = PhoneMessage(reply)
            Task { @MainActor in
                WatchStore.shared.isRequestingKey = false
                if let message {
                    WatchStore.shared.receive(message)
                }
            }
        }, errorHandler: { @Sendable _ in
            Task { @MainActor in
                WatchStore.shared.isRequestingKey = false
            }
        })
    }

    private func activated(_ context: PhoneMessage?) {
        activating = false
        let store = WatchStore.shared
        if let context {
            store.receive(context)
        }
        if store.credentials == nil {
            requestKey()
        }
    }

    private func activationFailed() {
        activating = false
    }

    private func reachabilityChanged(_ reachable: Bool) {
        if reachable, WatchStore.shared.credentials == nil {
            requestKey()
        }
    }
}

extension WatchSession: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        guard activationState == .activated else {
            Task { @MainActor in
                WatchSession.shared.activationFailed()
            }
            return
        }
        AppLanguage.receive(session.receivedApplicationContext)
        let context = PhoneMessage(session.receivedApplicationContext)
        Task { @MainActor in
            WatchSession.shared.activated(context)
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in
            WatchSession.shared.reachabilityChanged(reachable)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        AppLanguage.receive(applicationContext)
        deliver(PhoneMessage(applicationContext))
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        AppLanguage.receive(userInfo)
        deliver(PhoneMessage(userInfo))
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        deliver(PhoneMessage(message))
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        deliver(PhoneMessage(message))
        replyHandler([:])
    }

    private nonisolated func deliver(_ message: PhoneMessage?) {
        guard let message else { return }
        Task { @MainActor in
            WatchStore.shared.receive(message)
        }
    }
}
