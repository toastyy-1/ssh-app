import Foundation
import Network

/// Reports when the phone gets a network or changes from one network to another.
final class NetworkMonitor {
    var onChange: (() -> Void)?

    private var monitor: NWPathMonitor?
    private var lastPath: String?

    func start() {
        guard monitor == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            // Nil = no network. The interface names tell Wi-Fi from mobile data and VPN.
            let summary = path.status == .satisfied
                ? path.availableInterfaces.map(\.name).joined(separator: ",") : nil
            Task { @MainActor in self?.update(summary) }
        }
        monitor.start(queue: DispatchQueue(label: "tern.network-monitor"))
        self.monitor = monitor
    }

    private var isFirst = true

    private func update(_ path: String?) {
        defer {
            lastPath = path
            isFirst = false
        }
        guard !isFirst, path != nil, path != lastPath else { return }
        onChange?()
    }
}
