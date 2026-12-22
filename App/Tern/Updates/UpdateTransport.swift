import Foundation
import UIKit

nonisolated enum UpdateTransport {
    enum Failure: Error { case notPublished, badAnswer }

    /// Reads `version.json` with a request that says nothing about the person or the phone: no cookies, no cache, no
    /// credentials, and general values for the headers that iOS would fill with the app, system and language.
    @concurrent static func versionFile() async throws -> Data {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.httpAdditionalHeaders = ["User-Agent": "Tern", "Accept-Language": "en"]
        configuration.timeoutIntervalForRequest = UpdateChannel.timeout
        configuration.timeoutIntervalForResource = UpdateChannel.timeout
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }

        let request = URLRequest(url: UpdateChannel.versionFile, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData)
        let (bytes, response) = try await session.bytes(for: request, delegate: RedirectRefusal())
        guard let status = (response as? HTTPURLResponse)?.statusCode, status != 404 else { throw Failure.notPublished }
        guard status == 200, response.expectedContentLength <= UpdateChannel.responseLimit else { throw Failure.badAnswer }

        // The announced length can be wrong, so count what really arrives.
        var data = Data()
        for try await byte in bytes {
            guard data.count < UpdateChannel.responseLimit else { throw Failure.badAnswer }
            data.append(byte)
        }
        return data
    }

    /// Shows the install dialog of iOS. False if this system cannot do that.
    @MainActor static func openInstallLink() async -> Bool {
        #if targetEnvironment(simulator)
            return false
        #else
            return await UIApplication.shared.open(UpdateChannel.install)
        #endif
    }
}

/// The address of the file is constant, so a redirect is never correct.
nonisolated private final class RedirectRefusal: NSObject, URLSessionTaskDelegate {
    // The `async` form of this function crashes the compiler of Xcode 26.6.
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
