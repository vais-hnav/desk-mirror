import Foundation
import Network
import Testing
@testable import MirrorCore

/// Opt in explicitly because this exercises Bonjour on the local network.
/// Pre-pair with a random digest that has no corresponding phone credential.
/// Nothing can pair with this listener and it never opens the login Keychain.
@Test(.enabled(if: ProcessInfo.processInfo.environment["DESKMIRROR_BONJOUR"] == "1"))
@MainActor func macAdvertisesOnlyWhileOpen() async throws {
    var identity = try await Task.detached { try HostIdentity.generate() }.value
    identity.credentialHash = randomBytes(32)
    let host = MirrorHost()
    try host.listen(with: identity)
    let browser = NWBrowser(for: .bonjourWithTXTRecord(type: "_deskmirror._tcp", domain: "local."), using: .tcp)
    defer { browser.cancel(); host.shutdown() }
    browser.browseResultsChangedHandler = { _, _ in }
    browser.start(queue: .main)

    func record() -> [String: String]? {
        for result in browser.browseResults {
            if case let .service(name, _, _, _) = result.endpoint, name == host.name,
               case let .bonjour(txt) = result.metadata {
                return txt.dictionary
            }
        }
        return nil
    }

    let deadline = ContinuousClock.now + .seconds(12)
    while record() == nil && ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(100))
    }
    let published = try #require(record(), "Cannot find the test Mac. Check Local Network permission and Wi-Fi.")
    #expect(host.state == .waiting && host.paired && host.invitation == nil)
    #expect(Set(published.keys) == ["v", "pin", "run"])
    let matches = published["v"] == "1" && published["pin"] == identity.pin.hex
        && published["run"] == host.run.hex
    #expect(matches, "The discovery record must describe the active listener")

    host.shutdown()
    let expiry = ContinuousClock.now + .seconds(8)
    while record() != nil && ContinuousClock.now < expiry {
        try await Task.sleep(for: .milliseconds(100))
    }
    let withdrawn = record() == nil
    #expect(withdrawn, "The advertisement remained after the Mac closed")
}
