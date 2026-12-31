import CryptoKit
import Foundation
import Testing
@testable import MirrorCore

@Test func comparisonRequiresBothApprovalsInEitherOrder() throws {
    for macFirst in [true, false] {
        var gate = Pairing(run: randomBytes(16), credentialHash: nil)
        #expect(gate.receive(Packet(.match), invitation: nil) == .compare)
        if macFirst { #expect(gate.approve() == .wait) }
        else { #expect(gate.receive(Packet(.confirm), invitation: nil) == .wait) }
        #expect(gate.step == .comparing)
        let result = macFirst ? gate.receive(Packet(.confirm), invitation: nil) : gate.approve()
        guard case .save(let key) = result else { Issue.record("Missing credential"); continue }
        #expect(key.count == 32)
        #expect(gate.step == .active)
    }
}

@Test func trustAndLaunchAreIndependentRequirements() {
    let run = randomBytes(16), token = randomBytes(32)
    let hash = Data(SHA256.hash(data: token))
    for (test, accepted) in [(Packet(.resume, token + run), true),
                             (Packet(.resume, token + randomBytes(16)), false),
                             (Packet(.resume, randomBytes(32) + run), false),
                             (Packet(.match), false), (Packet(.qr, token), false),
                             (Packet(.forget), false), (Packet(.video, Data([1])), false)] {
        var gate = Pairing(run: run, credentialHash: hash)
        #expect(gate.receive(test, invitation: token) == (accepted ? .ready : .refuse))
    }
    var expired = Pairing(run: run, credentialHash: nil)
    #expect(expired.receive(Packet(.qr, token), invitation: nil) == .refuse)
    var wrong = Pairing(run: run, credentialHash: nil)
    #expect(wrong.receive(Packet(.qr, token), invitation: randomBytes(32)) == .refuse)
}

@Test func restrictAddresses() {
    for (ip, allowed) in [([10, 0, 0, 1], true), ([192, 168, 0, 8], true), ([172, 31, 0, 2], true),
                         ([172, 32, 0, 2], false), ([127, 0, 0, 1], false), ([1, 1, 1, 1], false)] {
        #expect(LocalNetwork.isPrivate(Data(ip.map(UInt8.init))) == allowed)
    }
}
