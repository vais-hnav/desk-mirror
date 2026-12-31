import Combine
import CryptoKit
import Foundation
import Network
import Security

@MainActor
package final class MirrorHost: ObservableObject {
    package enum State: Equatable {
        case starting, waiting, comparing(String), connected, failed(String), stopped
    }
    @Published package private(set) var state: State = .starting
    @Published package private(set) var paired = false
    @Published package private(set) var name = "DeskMirror"
    @Published package private(set) var invitation: String?
    @Published package private(set) var expiresIn = 0
    @Published package private(set) var approved = false
    @Published package private(set) var warning: String?
    package var onPacket: ((Packet) -> Void)?
    package var onDisconnect: (() -> Void)?

    private(set) var port: UInt16?
    private(set) var run = randomBytes(16)
    private var identity: HostIdentity?
    private var listener: NWListener?
    private var peer: NWConnection?
    private var gate: Pairing?
    private var reader = FrameReader()
    private var tickTask: Task<Void, Never>?
    private var lastPong = ContinuousClock.now
    private var lastPing = ContinuousClock.now
    private var deadline = ContinuousClock.now
    private var expires = ContinuousClock.now
    private var ticket: Data?
    private var persistent = true
    private var pendingWrites = 0

    package init() {}

    package func start() async {
        guard listener == nil else { return }
        state = .starting
        do {
            let item = try await Task.detached { try HostIdentity.loadOrCreate() }.value
            guard state == .starting else { return }
            try listen(with: item)
        } catch {
            state = .failed("Couldn’t load the Mac identity. Check Keychain access and try again.")
        }
    }

    /// The loopback configuration is only used by package tests. It skips both
    /// Bonjour registration and storage of test identities in the login keychain.
    func listen(with item: HostIdentity, loopback: Bool = false) throws {
        persistent = !loopback
        run = randomBytes(16)
        identity = item
        paired = item.credentialHash != nil
        name = "DeskMirror " + item.pin.prefix(3).hex.uppercased()
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_local_identity(tls.securityProtocolOptions, try item.identity())
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv13)
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        let params = NWParameters(tls: tls, tcp: tcp)
        if loopback {
            params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        } else {
            params.prohibitedInterfaceTypes = [.cellular, .other]
        }
        let server = try NWListener(using: params)
        if !loopback {
            let txt = NWTXTRecord(["v": "1", "pin": item.pin.hex, "run": run.hex])
            server.service = .init(name: name, type: "_deskmirror._tcp", txtRecord: txt)
        }
        server.stateUpdateHandler = { [weak self, weak server] status in
            MainActor.assumeIsolated {
                guard let self, let server, self.listener === server else { return }
                switch status {
                case .ready:
                    self.port = server.port?.rawValue
                    self.state = .waiting
                    self.refreshQR()
                case .failed:
                    self.shutdown()
                    self.state = .failed("Can’t listen on the local network. Check Wi-Fi and Local Network access.")
                case .waiting:
                    self.warning = "Waiting for a local network. Check Wi-Fi and Local Network access."
                default: break
                }
            }
        }
        server.newConnectionHandler = { [weak self, weak server] incoming in
            MainActor.assumeIsolated {
                guard let self, self.listener === server, self.peer == nil,
                      self.state == .waiting, loopback || LocalNetwork.accepts(incoming.endpoint)
                else { incoming.cancel(); return }
                self.accept(incoming)
            }
        }
        listener = server
        server.start(queue: .main)
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                self?.tick()
            }
        }
    }

    package func refreshQR() {
        guard state == .waiting, !paired, let port, let identity else { return }
        guard let ip = persistent ? LocalNetwork.availableAddresses().first : "127.0.0.1" else {
            invitation = nil
            ticket = nil
            return
        }
        let secret = randomBytes(32)
        ticket = secret
        expires = .now + .seconds(120)
        expiresIn = 120
        invitation = ["DM1", ip, String(port), identity.pin.hex, run.hex, secret.hex].joined(separator: "|")
    }

    private func tick() {
        let now = ContinuousClock.now
        if state == .waiting, !paired {
            if ticket == nil || now >= expires { refreshQR() }
            else { expiresIn = Int(now.duration(to: expires).components.seconds) + 1 }
        }
        guard peer != nil else { return }
        if state == .connected {
            if now - lastPong > .seconds(18) { drop(); return }
            if now - lastPing >= .seconds(5) { send(Packet(.ping)); lastPing = now }
        } else if now >= deadline { drop() }
    }

    private func accept(_ connection: NWConnection) {
        peer = connection
        deadline = .now + .seconds(10)
        gate = Pairing(run: run, credentialHash: identity?.credentialHash)
        reader = FrameReader()
        connection.stateUpdateHandler = { [weak self, weak connection] status in
            MainActor.assumeIsolated {
                guard let self, let connection, self.peer === connection else { return }
                switch status {
                case .ready: self.read(connection)
                case .failed, .cancelled: self.drop()
                default: break
                }
            }
        }
        connection.start(queue: .main)
    }

    private func read(_ connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) {
            [weak self, weak connection] data, _, done, error in
            MainActor.assumeIsolated {
                guard let self, let connection, self.peer === connection else { return }
                do {
                    if let data {
                        for packet in try self.reader.feed(data) {
                            guard self.peer === connection, var gate = self.gate else { return }
                            let action = gate.receive(packet, invitation: .now < self.expires ? self.ticket : nil)
                            self.gate = gate
                            self.perform(action)
                        }
                    }
                    guard self.peer === connection else { return }
                    if done || error != nil { self.drop() }
                    else { self.read(connection) }
                } catch { self.drop() }
            }
        }
    }

    private func comparisonCode() -> String? {
        guard let metadata = peer?.metadata(definition: NWProtocolTLS.definition) as? NWProtocolTLS.Metadata else {
            return nil
        }
        let label = "EXPORTER-DeskMirror-v1"
        guard let secret = sec_protocol_metadata_create_secret(
            metadata.securityProtocolMetadata, label.utf8.count, label, 4
        ) else { return nil }
        let code = Data(secret as DispatchData).hex.uppercased()
        return code.prefix(4) + " " + code.suffix(4)
    }

    private func perform(_ action: Pairing.Action) {
        switch action {
        case .wait: break
        case .compare:
            guard let code = comparisonCode() else { drop(); return }
            ticket = nil
            invitation = nil
            state = .comparing(code)
            deadline = .now + .seconds(60)
        case .save(let credential):
            guard persist(hash: Data(SHA256.hash(data: credential))) else { drop(); return }
            ticket = nil
            invitation = nil
            send(Packet(.paired, credential))
            connected()
        case .ready: connected()
        case .deliver(let packet):
            if packet.kind == .pong { lastPong = .now }
            else { onPacket?(packet) }
        case .forget: forget()
        case .refuse: drop(final: .refused)
        case .finish: drop()
        }
    }

    private func connected() {
        state = .connected
        warning = nil
        lastPong = .now
        lastPing = .now
        send(Packet(.ready, run))
    }

    private func persist(hash: Data?) -> Bool {
        guard var updated = identity else { return false }
        updated.credentialHash = hash
        do {
            if persistent { try updated.save() }
            identity = updated
            paired = hash != nil
            return true
        } catch {
            warning = "Keychain couldn’t update this pairing. Check access and try again."
            return false
        }
    }

    package func approve() {
        guard case .comparing = state, var gate else { return }
        approved = true
        let action = gate.approve()
        self.gate = gate
        perform(action)
    }

    package func decline() { drop(final: .refused) }

    package func disconnect() { drop(final: .close) }

    package func forget() {
        guard persist(hash: nil) else { drop(); return }
        drop(final: .forget)
        refreshQR()
    }

    package func send(_ packet: Packet) {
        guard let peer, let bytes = try? packet.encoded(), pendingWrites < 128 else {
            drop()
            return
        }
        pendingWrites += 1
        peer.send(content: bytes, completion: .contentProcessed { [weak self, weak peer] error in
            MainActor.assumeIsolated {
                guard let self, let peer, self.peer === peer else { return }
                self.pendingWrites -= 1
                if error != nil { self.drop() }
            }
        })
    }

    private func drop(final: Kind? = nil) {
        let oldPeer = peer
        peer = nil
        gate = nil
        pendingWrites = 0
        approved = false
        reader = FrameReader()
        if listener != nil { state = .waiting }
        onDisconnect?()
        guard let oldPeer else { return }
        if let final, let bytes = try? Packet(final).encoded() {
            oldPeer.send(content: bytes, completion: .contentProcessed { _ in oldPeer.cancel() })
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(500)) { oldPeer.cancel() }
        } else { oldPeer.cancel() }
    }

    package func shutdown() {
        tickTask?.cancel()
        tickTask = nil
        listener?.cancel()
        listener = nil
        drop(final: .close)
        ticket = nil
        invitation = nil
        state = .stopped
    }
}
