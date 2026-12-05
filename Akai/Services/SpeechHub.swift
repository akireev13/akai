import Foundation
import Observation

struct HubTranscript: Decodable {
    let text: String
}

struct HubSpeechSettings: Decodable {
    let available: Bool
    let formats: [String]

    private enum CodingKeys: String, CodingKey {
        case available
        case formats
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        available = (try? container.decode(Bool.self, forKey: .available)) ?? false
        formats = (try? container.decode([String].self, forKey: .formats)) ?? []
    }
}

struct HubSpeechEvent: Decodable {
    let event: String
    let seq: Int?
    let text: String?
    let format: String?
    let audio: String?
    let code: String?
}

enum SpeechServiceError: LocalizedError {
    case speech(String)

    var errorDescription: String? {
        switch self {
        case .speech(let code):
            switch code {
            case "speech_limit":
                return String(localized: "The monthly speech limit is used up. AK.AI reads answers with the device voice.")
            default:
                return String(localized: "The server could not speak the answer. AK.AI reads it with the device voice.")
            }
        }
    }

    var isPermanent: Bool {
        switch self {
        case .speech(let code):
            return code == "speech_limit" || code == "not_configured"
        }
    }
}

extension HubClient {
    func transcribe(wav: Data) async throws -> String {
        var upload = request("POST", "/x/transcribe", timeout: 120)
        upload.setValue("audio/wav", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await URLSession.shared.upload(for: upload, from: wav)
        try check(response, data: data)
        return try JSONDecoder().decode(HubTranscript.self, from: data).text
    }

    func speechSettings() async throws -> HubSpeechSettings {
        try await send("GET", "/x/speech", timeout: 15)
    }

    func speechEvents(runID: String, format: String) -> AsyncThrowingStream<HubSpeechEvent, Error> {
        var events = request("GET", "/x/speech/runs/\(runID)/events", query: [URLQueryItem(name: "format", value: format)], timeout: 300)
        events.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        let prepared = events
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let (bytes, response) = try await URLSession.shared.bytes(for: prepared)
                    if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                        var body = Data()
                        for try await byte in bytes {
                            body.append(byte)
                            if body.count > 4096 {
                                break
                            }
                        }
                        try self.check(response, data: body)
                    }
                    let decoder = JSONDecoder()
                    for try await line in bytes.lines {
                        guard line.hasPrefix("data:") else { continue }
                        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        guard let data = payload.data(using: .utf8), let event = try? decoder.decode(HubSpeechEvent.self, from: data) else { continue }
                        continuation.yield(event)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }
}

@MainActor
@Observable
final class SpeechCapabilities {
    static let shared = SpeechCapabilities()

    private(set) var features: [String: Bool] = [:]
    private var fetchedAt: Date?
    private var server: URL?

    func flag(_ name: String) -> Bool? {
        features[name]
    }

    func refresh(_ client: HubClient?, force: Bool = false) async {
        guard let client else { return }
        if !force, server == client.baseURL, let fetchedAt, Date().timeIntervalSince(fetchedAt) < 600 {
            return
        }
        guard let capabilities = try? await client.capabilities() else { return }
        features = capabilities.features
        fetchedAt = Date()
        server = client.baseURL
    }
}
