import Foundation
import Observation

struct HubTranscript: Decodable {
    let text: String
}

struct HubSpeechVoice: Decodable, Hashable {
    let id: String
    let gender: String?
    let languages: [String]

    private enum CodingKeys: String, CodingKey {
        case id
        case gender
        case languages
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        gender = try? container.decode(String.self, forKey: .gender)
        languages = (try? container.decode([String].self, forKey: .languages)) ?? []
    }
}

struct HubSpeechSettings: Decodable {
    let available: Bool
    let formats: [String]
    let voice: String?
    let voices: [HubSpeechVoice]

    private enum CodingKeys: String, CodingKey {
        case available
        case formats
        case voice
        case voices
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        available = (try? container.decode(Bool.self, forKey: .available)) ?? false
        formats = (try? container.decode([String].self, forKey: .formats)) ?? []
        voice = try? container.decode(String.self, forKey: .voice)
        voices = (try? container.decode([HubSpeechVoice].self, forKey: .voices)) ?? []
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
        let revision = await MainActor.run { SpeechVoices.shared.revision }
        let settings: HubSpeechSettings = try await send("GET", "/x/speech", timeout: 15)
        await MainActor.run {
            SpeechVoices.shared.received(settings, revision: revision, from: self)
        }
        return settings
    }

    func speechVoiceRequest(_ voice: SpeechVoice) -> URLRequest {
        request("PUT", "/x/speech", json: ["voice": voice.rawValue], timeout: 15)
    }

    func saveSpeechVoice(_ voice: SpeechVoice) async throws -> HubSpeechSettings {
        let (data, response) = try await URLSession.shared.data(for: speechVoiceRequest(voice))
        try check(response, data: data)
        return try JSONDecoder().decode(HubSpeechSettings.self, from: data)
    }

    func speechEventsRequest(runID: String, format: String, voice: SpeechVoice) -> URLRequest {
        var events = request("GET", "/x/speech/runs/\(runID)/events", query: [URLQueryItem(name: "format", value: format), URLQueryItem(name: "voice", value: voice.rawValue)], timeout: 300)
        events.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        return events
    }

    func speechSayRequest(text: String, voice: SpeechVoice, format: String) -> URLRequest {
        request("POST", "/x/speech/say", json: ["text": text, "voice": voice.rawValue, "format": format], timeout: 120)
    }

    func speechSay(text: String, voice: SpeechVoice, format: String) -> AsyncThrowingStream<Data, Error> {
        let prepared = speechSayRequest(text: text, voice: voice, format: format)
        return AsyncThrowingStream { continuation in
            let receiver = HubAudioReceiver(client: self, continuation: continuation)
            let session = URLSession(configuration: .default, delegate: receiver, delegateQueue: nil)
            let task = session.dataTask(with: prepared)
            continuation.onTermination = { _ in
                task.cancel()
            }
            task.resume()
        }
    }

    func speechEvents(runID: String, format: String, voice: SpeechVoice) -> AsyncThrowingStream<HubSpeechEvent, Error> {
        let prepared = speechEventsRequest(runID: runID, format: format, voice: voice)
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

final class HubAudioReceiver: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let client: HubClient
    private let continuation: AsyncThrowingStream<Data, Error>.Continuation
    private var response: URLResponse?
    private var refused = Data()

    init(client: HubClient, continuation: AsyncThrowingStream<Data, Error>.Continuation) {
        self.client = client
        self.continuation = continuation
    }

    private var accepted: Bool {
        guard let http = response as? HTTPURLResponse else { return response != nil }
        return (200..<300).contains(http.statusCode)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        self.response = response
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        if accepted {
            continuation.yield(data)
        } else if refused.count < 4096 {
            refused.append(data)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        session.finishTasksAndInvalidate()
        if let error {
            continuation.finish(throwing: error)
            return
        }
        guard let response else {
            continuation.finish(throwing: HubError.invalidResponse)
            return
        }
        do {
            try client.check(response, data: refused)
            continuation.finish()
        } catch {
            continuation.finish(throwing: error)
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
