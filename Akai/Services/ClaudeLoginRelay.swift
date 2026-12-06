import Foundation
import Network
import CryptoKit
import Security

final class ClaudeLoginRelay: @unchecked Sendable {
    private final class Pair {
        let inbound: NWConnection
        let outbound: NWConnection
        var closed = false
        var inboundDone = false
        var outboundDone = false
        var target: String?
        var established = false
        var answered = false
        var head = Data()
        var skip = 0
        let opened = Date()

        init(inbound: NWConnection, outbound: NWConnection) {
            self.inbound = inbound
            self.outbound = outbound
        }
    }

    private let queue = DispatchQueue(label: "dev.kireyeu.akai.login-relay")
    private let upstream: NWEndpoint
    private let parameters: NWParameters
    private var listener: NWListener?
    private var pairs: [ObjectIdentifier: Pair] = [:]
    private var ready: CheckedContinuation<UInt16, Error>?
    private var stopped = false
    private var failure: String?
    private var port: NWEndpoint.Port?
    private var restarts = 0

    init?(host: String, port: Int, pin: String?) {
        guard !host.isEmpty, let rawPort = UInt16(exactly: port), let port = NWEndpoint.Port(rawValue: rawPort) else {
            return nil
        }
        upstream = .hostPort(host: NWEndpoint.Host(host), port: port)
        parameters = NWParameters(tls: Self.tlsOptions(pin: pin), tcp: NWProtocolTCP.Options())
    }

    var lastFailure: String? {
        queue.sync { failure }
    }

    var isListening: Bool {
        queue.sync {
            guard !stopped, let listener else { return false }
            if case .ready = listener.state {
                return true
            }
            return false
        }
    }

    func start() async throws -> UInt16 {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                guard !self.stopped else {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                self.ready = continuation
                do {
                    try self.listen(on: .any)
                } catch {
                    self.resume(.failure(error))
                }
            }
        }
    }

    func revive() {
        queue.async {
            guard !self.stopped, let port = self.port else { return }
            if let listener = self.listener, case .ready = listener.state {
                return
            }
            self.relisten(port)
        }
    }

    private func listen(on port: NWEndpoint.Port) throws {
        let local = NWParameters.tcp
        local.acceptLocalOnly = true
        local.allowLocalEndpointReuse = true
        local.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: port)
        let listener = try NWListener(using: local)
        self.listener = listener
        listener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            guard let self, let listener, listener === self.listener else { return }
            switch state {
            case .ready:
                self.port = listener.port
                self.restarts = 0
                self.resume(.success(listener.port?.rawValue ?? 0))
            case .failed(let error):
                listener.cancel()
                if self.ready != nil {
                    self.resume(.failure(error))
                } else if !self.stopped, let port = self.port {
                    self.failure = "the sign-in relay was stopped by the system (\(error.debugDescription)) and restarted"
                    self.queue.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                        self?.relisten(port)
                    }
                }
            case .cancelled:
                self.resume(.failure(CancellationError()))
            default:
                break
            }
        }
        listener.start(queue: queue)
    }

    private func relisten(_ port: NWEndpoint.Port) {
        guard !stopped, restarts < 20 else { return }
        restarts += 1
        let old = listener
        listener = nil
        old?.cancel()
        do {
            try listen(on: port)
        } catch {
            failure = "the sign-in relay could not restart: \(error.localizedDescription)"
        }
    }

    func stop() {
        queue.async {
            self.stopped = true
            self.listener?.cancel()
            self.listener = nil
            for pair in Array(self.pairs.values) {
                self.close(pair)
            }
            self.resume(.failure(CancellationError()))
        }
    }

    private func resume(_ result: Result<UInt16, Error>) {
        guard let ready else { return }
        self.ready = nil
        ready.resume(with: result)
    }

    private func accept(_ inbound: NWConnection) {
        guard !stopped else {
            inbound.cancel()
            return
        }
        let outbound = NWConnection(to: upstream, using: parameters)
        let pair = Pair(inbound: inbound, outbound: outbound)
        pairs[ObjectIdentifier(pair)] = pair
        inbound.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                self?.close(pair)
            default:
                break
            }
        }
        outbound.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .waiting(let error), .failed(let error):
                self.failure = error.debugDescription + self.suffix(pair)
                self.close(pair)
            case .cancelled:
                self.close(pair)
            default:
                break
            }
        }
        inbound.start(queue: queue)
        outbound.start(queue: queue)
        pipe(from: inbound, to: outbound, pair: pair, upstream: false)
        pipe(from: outbound, to: inbound, pair: pair, upstream: true)
    }

    private func pipe(from source: NWConnection, to target: NWConnection, pair: Pair, upstream: Bool) {
        source.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self, !pair.closed else { return }
            if let error {
                if upstream {
                    self.failure = error.debugDescription + (pair.established ? " after \(Int(Date().timeIntervalSince(pair.opened))) s" : "") + self.suffix(pair)
                }
                self.close(pair)
                return
            }
            guard let data, !data.isEmpty else {
                if isComplete {
                    self.finish(pair, upstream: upstream)
                } else {
                    self.pipe(from: source, to: target, pair: pair, upstream: upstream)
                }
                return
            }
            if !pair.established {
                if upstream {
                    self.inspectResponse(data, pair: pair)
                } else {
                    self.inspectRequest(data, pair: pair)
                }
            }
            target.send(content: data, completion: .contentProcessed { [weak self] sendError in
                guard let self, !pair.closed else { return }
                if sendError != nil {
                    self.close(pair)
                } else if isComplete {
                    self.finish(pair, upstream: upstream)
                } else {
                    self.pipe(from: source, to: target, pair: pair, upstream: upstream)
                }
            })
        }
    }

    private func finish(_ pair: Pair, upstream: Bool) {
        if upstream {
            pair.outboundDone = true
            if !pair.established {
                failure = (pair.answered ? "closed the connection after refusing" : "closed the connection without answering") + suffix(pair)
            } else if !pair.inboundDone {
                failure = "closed the tunnel after \(Int(Date().timeIntervalSince(pair.opened))) s" + suffix(pair)
            }
        } else {
            pair.inboundDone = true
        }
        if pair.inboundDone && pair.outboundDone {
            close(pair)
            return
        }
        let target = upstream ? pair.inbound : pair.outbound
        target.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in })
        queue.asyncAfter(deadline: .now() + 30) { [weak self] in
            self?.close(pair)
        }
    }

    private func inspectRequest(_ data: Data, pair: Pair) {
        guard let end = data.range(of: Data("\r\n".utf8)),
              let line = String(data: data[data.startIndex..<end.lowerBound], encoding: .ascii) else { return }
        let parts = line.split(separator: " ")
        guard parts.count == 3, parts[2].hasPrefix("HTTP/") else { return }
        if parts[0] == "CONNECT" {
            pair.target = String(parts[1].prefix(120))
        } else {
            failure = "the web view sent \(parts[0].prefix(16)) instead of CONNECT"
        }
    }

    private func inspectResponse(_ data: Data, pair: Pair) {
        pair.head.append(data)
        while !pair.established {
            if pair.skip > 0 {
                let count = min(pair.skip, pair.head.count)
                pair.head.removeFirst(count)
                pair.skip -= count
                if pair.skip > 0 { return }
            }
            guard let end = pair.head.range(of: Data("\r\n\r\n".utf8)) else {
                if pair.head.count > 8192 {
                    pair.established = true
                    pair.head = Data()
                }
                return
            }
            let text = String(decoding: pair.head[pair.head.startIndex..<end.lowerBound], as: UTF8.self)
            pair.head.removeSubrange(pair.head.startIndex..<end.upperBound)
            pair.answered = true
            let lines = text.components(separatedBy: "\r\n")
            let status = lines.first ?? ""
            let code = status.split(separator: " ").dropFirst().first.flatMap { Int($0) } ?? 0
            if (200..<300).contains(code) {
                pair.established = true
                pair.head = Data()
                return
            }
            failure = String(status.prefix(80)) + suffix(pair)
            let length = lines.dropFirst().first { $0.lowercased().hasPrefix("content-length:") }
            pair.skip = length.flatMap { Int($0.split(separator: ":").last?.trimmingCharacters(in: .whitespaces) ?? "") } ?? 0
        }
    }

    private func suffix(_ pair: Pair) -> String {
        pair.target.map { " (\($0))" } ?? ""
    }

    private func close(_ pair: Pair) {
        guard !pair.closed else { return }
        pair.closed = true
        pairs.removeValue(forKey: ObjectIdentifier(pair))
        pair.inbound.cancel()
        pair.outbound.cancel()
    }

    private static func tlsOptions(pin: String?) -> NWProtocolTLS.Options {
        let options = NWProtocolTLS.Options()
        sec_protocol_options_add_tls_application_protocol(options.securityProtocolOptions, "http/1.1")
        guard let pin = pin?.lowercased(), !pin.isEmpty else { return options }
        sec_protocol_options_set_verify_block(options.securityProtocolOptions, { _, trust, complete in
            let secTrust = sec_trust_copy_ref(trust).takeRetainedValue()
            guard let chain = SecTrustCopyCertificateChain(secTrust) as? [SecCertificate], let leaf = chain.first else {
                complete(false)
                return
            }
            let digest = SHA256.hash(data: SecCertificateCopyData(leaf) as Data)
            complete(digest.map { String(format: "%02x", $0) }.joined() == pin)
        }, DispatchQueue.global(qos: .userInitiated))
        return options
    }
}
