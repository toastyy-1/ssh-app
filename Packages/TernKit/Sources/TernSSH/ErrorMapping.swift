import NIOCore
import NIOPosix
import NIOSSH

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

extension SSHError {
    /// Translates an error of a lower layer.
    ///
    /// It never uses the description of that error. NIOSSH puts complete messages in some descriptions, and a message
    /// can hold a password or data of the session.
    ///
    /// - Parameter isConnected: Whether the sign-in was complete. Before that, a server that drops the connection does
    ///   so on purpose in most cases, for example because of too many clients.
    init(_ error: any Error, isConnected: Bool) {
        let dropped: SSHError = isConnected ? .connectionLost : .closedByServer
        switch error {
        case let error as SSHError:
            self = error
        case let error as NIOConnectionError:
            self.init(error)
        case let error as NIOSSHError:
            switch error.type {
            case .keyExchangeNegotiationFailure: self = .noCommonAlgorithm
            case .channelSetupRejected: self = .channelRefused
            case .tcpShutdown, .creatingChannelAfterClosure: self = dropped
            default: self = .protocolError(error.type.description)
            }
        case let error as IOError:
            self = isConnected ? .connectionLost : SSHError(connecting: error.errnoCode) ?? .closedByServer
        case let error as ChannelError:
            if case .connectTimeout = error { self = .timedOut } else { self = dropped }
        default:
            self = .protocolError("\(type(of: error))")
        }
    }

    /// The host can have several addresses, and each can fail in another way. Use the most helpful reason.
    private init(_ error: NIOConnectionError) {
        guard !error.connectionErrors.isEmpty else {
            self = .cannotResolveHost
            return
        }
        let reasons = error.connectionErrors.map { SSHError($0.error, isConnected: false) }
        let order: [SSHError] = [.connectionRefused, .timedOut, .networkUnreachable]
        self = order.first(where: reasons.contains) ?? .networkUnreachable
    }

    private init?(connecting code: CInt) {
        switch code {
        case ECONNREFUSED: self = .connectionRefused
        case ETIMEDOUT: self = .timedOut
        case ENETUNREACH, EHOSTUNREACH, ENETDOWN, EHOSTDOWN, EADDRNOTAVAIL, EACCES, EPERM: self = .networkUnreachable
        default: return nil
        }
    }
}
