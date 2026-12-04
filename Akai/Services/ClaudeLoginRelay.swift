import Foundation
import Network
import CryptoKit
import Security

final class ClaudeLoginRelay: @unchecked Sendable {
    private final class Pair {
        let inbound: NWConnection
        let outbound: NWConnection
        var closed = false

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

    func start() async throws -> UInt16 {
        let local = NWParameters.tcp
        local.acceptLocalOnly = true
        local.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: local)
        return try await withCheckedThrowingContinuation { continuation in
            queue.async {
                guard !self.stopped else {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                self.ready = continuation
                self.listener = listener
                listener.newConnectionHandler = { [weak self] connection in
                    self?.accept(connection)
                }
                listener.stateUpdateHandler = { [weak self, weak listener] state in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        self.resume(.success(listener?.port?.rawValue ?? 0))
                    case .failed(let error):
                        self.resume(.failure(error))
                        listener?.cancel()
                    case .cancelled:
                        self.resume(.failure(CancellationError()))
                    default:
                        break
                    }
                }
                listener.start(queue: self.queue)
            }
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
            switch state {
            case .ready:
                self?.failure = nil
            case .waiting(let error), .failed(let error):
                self?.failure = error.debugDescription
                self?.close(pair)
            case .cancelled:
                self?.close(pair)
            default:
                break
            }
        }
        inbound.start(queue: queue)
        outbound.start(queue: queue)
        pipe(from: inbound, to: outbound, pair: pair)
        pipe(from: outbound, to: inbound, pair: pair)
    }

    private func pipe(from source: NWConnection, to target: NWConnection, pair: Pair) {
        source.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self, !pair.closed else { return }
            let finished = isComplete || error != nil
            guard let data, !data.isEmpty else {
                if finished {
                    self.close(pair)
                } else {
                    self.pipe(from: source, to: target, pair: pair)
                }
                return
            }
            target.send(content: data, completion: .contentProcessed { [weak self] sendError in
                guard let self else { return }
                if finished || sendError != nil {
                    self.close(pair)
                } else {
                    self.pipe(from: source, to: target, pair: pair)
                }
            })
        }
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
