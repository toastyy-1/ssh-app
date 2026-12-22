import TernSSH
import Testing

@testable import Tern

struct EndReasonTests {
    nonisolated static let errors: [SSHError] = [
        .cannotResolveHost, .connectionRefused, .networkUnreachable, .timedOut, .hostKeyRejected, .noCommonAlgorithm,
        .authenticationFailed(available: [.publicKey]), .authenticationFailed(available: [.password]), .cancelled,
        .connectionLost, .closedByServer, .channelRefused, .protocolError("bad packet"), .protocolError(""),
    ]

    nonisolated static let reasons: [EndReason] =
        errors.map { .failed($0) } + [
            .exited(0), .exited(1), .exited(nil), .killed(signal: "KILL"), .hostKeyChanged, .hostKeyNotSaved,
            .keyMissing, .keyUnavailable, .invalidTmuxName, .vaultUnavailable, .closed,
        ]

    @Test(arguments: reasons) func hasTextForPeople(_ reason: EndReason) {
        #expect(!reason.title.isEmpty)
        #expect(reason.title.count <= 40)
        #expect(reason.explanation.hasSuffix(".") || reason.explanation.hasPrefix("Details: "))
        #expect(!reason.explanation.contains("SSHError"))
        #expect(!reason.symbol.isEmpty)
    }

    @Test func explainsOldServers() {
        #expect(EndReason.failed(.noCommonAlgorithm).explanation.contains("too old for Tern's security rules"))
    }

    @Test func aNormalEndIsNotAProblem() {
        #expect(!EndReason.exited(0).isProblem)
        #expect(!EndReason.failed(.cancelled).isProblem)
        #expect(EndReason.failed(.connectionLost).isProblem)
        #expect(EndReason.exited(127).explanation.contains("127"))
    }

    @Test(arguments: errors) func onlyNetworkProblemsReconnect(_ error: SSHError) {
        let network: [SSHError] = [
            .connectionLost, .cannotResolveHost, .connectionRefused, .networkUnreachable, .timedOut,
        ]
        #expect(TerminalSession.canRetry(error, isAutomatic: true) == network.contains(error))
        #expect(TerminalSession.canRetry(error, isAutomatic: false) == (error == .connectionLost))
    }
}
