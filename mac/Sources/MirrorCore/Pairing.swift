import CryptoKit
import Foundation

struct Pairing {
    enum Step: Equatable { case hello, comparing, active, finished }
    enum Action: Equatable { case wait, compare, save(Data), ready, refuse, forget, finish, deliver(Packet) }

    let run: Data
    let credentialHash: Data?
    private(set) var step: Step = .hello
    private var phoneApproved = false
    private var macApproved = false

    init(run: Data, credentialHash: Data?) {
        self.run = run
        self.credentialHash = credentialHash
    }

    // The listener has a single pending peer. The caller expires invitations
    // using a monotonic clock and persists a new credential before sending it.
    mutating func receive(_ packet: Packet, invitation: Data?) -> Action {
        switch (step, packet.kind) {
        case (_, .close):
            step = .finished
            return .finish
        case (.hello, .qr) where credentialHash == nil:
            if let invitation, SHA256.hash(data: invitation) == SHA256.hash(data: packet.body) {
                return pair()
            }
        case (.hello, .match) where credentialHash == nil:
            step = .comparing
            return .compare
        case (.hello, .resume):
            if let credentialHash, packet.body.suffix(16) == run,
               SHA256.hash(data: packet.body.prefix(32)) == credentialHash {
                step = .active
                return .ready
            }
        case (.comparing, .confirm) where !phoneApproved:
            phoneApproved = true
            return macApproved ? pair() : .wait
        case (.active, .forget):
            step = .finished
            return .forget
        case (.active, .start), (.active, .end), (.active, .video), (.active, .audio),
             (.active, .notice), (.active, .pong):
            return .deliver(packet)
        default:
            break
        }
        step = .finished
        return .refuse
    }

    mutating func approve() -> Action {
        guard step == .comparing, !macApproved else { return .wait }
        macApproved = true
        return phoneApproved ? pair() : .wait
    }

    private mutating func pair() -> Action {
        step = .active
        return .save(randomBytes(32))
    }
}
