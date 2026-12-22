import Foundation
import Testing

@testable import Tern

private func json(
    build: String = "701", version: String = "\"0.2.0\"", minimumOS: String = "\"26.0\"", notes: String = "\"Faster\""
) -> Data {
    Data(#"{"version":\#(version),"build":\#(build),"minimumOS":\#(minimumOS),"notes":\#(notes),"size":1}"#.utf8)
}

@Suite struct UpdateInfoTests {
    @Test func readsOnlyTheKnownFields() throws {
        let info = try UpdateInfo(json: Data(#"{"build":7,"version":"1.2","minimumOS":"26.0","url":"https://evil.example"}"#.utf8))
        #expect(info.build == 7)
        #expect(info.version == "1.2")
        #expect(info.notes.isEmpty)
        #expect(!"\(info)".contains("evil"))
    }

    @Test(arguments: ["0", "-1", "1.5", "true", "null", "\"701\"", "99999999999999999999", "1e400", "[]"])
    func refusesBuild(_ build: String) {
        #expect(throws: UpdateInfo.ParseError.notValid) { try UpdateInfo(json: json(build: build)) }
    }

    @Test(arguments: [
        "", ".", "1.", ".1", "1..2", "1.2.3.4.5", "123456", "1.0-beta", "1.0 ", "1.0\\n", "v1", "١.٢", "1.0\\u202e", "<b>1</b>",
    ])
    func refusesVersion(_ version: String) {
        #expect(throws: UpdateInfo.ParseError.notValid) { try UpdateInfo(json: json(version: "\"\(version)\"")) }
        #expect(throws: UpdateInfo.ParseError.notValid) { try UpdateInfo(json: json(minimumOS: "\"\(version)\"")) }
    }

    @Test func refusesOtherContent() {
        let deep = String(repeating: "[", count: 30_000)
        for text in ["", "null", "[]", "{}", "<!DOCTYPE html>", #"{"build":1}"#, #"{"build":1,"version":"1.0""#, deep] {
            #expect(throws: UpdateInfo.ParseError.notValid) { try UpdateInfo(json: Data(text.utf8)) }
        }
        #expect(throws: UpdateInfo.ParseError.notValid) { try UpdateInfo(json: Data([0xff, 0xfe, 0x00])) }
        #expect(throws: UpdateInfo.ParseError.notValid) { try UpdateInfo(json: json(notes: "{}")) }
        let large = json() + Data(repeating: 0x20, count: UpdateChannel.responseLimit)
        #expect(throws: UpdateInfo.ParseError.tooLarge) { try UpdateInfo(json: large) }
    }

    @Test func cleansTheNotes() throws {
        let notes = try UpdateInfo(json: json(notes: #""• One\n• Two\u001b[31m\u202e\u0000""#)).notes
        #expect(notes == "• One\n• Two[31m")
        let long = String(repeating: "x", count: 50_000)
        #expect(try UpdateInfo(json: json(notes: "\"\(long)\"")).notes.count <= 2001)
    }

    @Test func neverOffersADowngrade() throws {
        // Only the build number counts, not the version text.
        let info = try UpdateInfo(json: json(build: "700", version: "\"99.0\""))
        #expect(info.isNewer(than: 699))
        #expect(!info.isNewer(than: 700))
        #expect(!info.isNewer(than: 701))
    }

    @Test(arguments: [("26", true), ("26.0", true), ("27.1", true), ("27.1.0", true), ("27.1.1", false), ("27.2", false), ("28", false)])
    func comparesTheSystem(_ minimum: String, _ isSupported: Bool) throws {
        let info = try UpdateInfo(json: json(minimumOS: "\"\(minimum)\""))
        #expect(info.runs(on: .init(majorVersion: 27, minorVersion: 1, patchVersion: 0)) == isSupported)
    }

    @Test func addressesAreConstantAndSecure() throws {
        #expect(UpdateChannel.versionFile.scheme == "https")
        #expect(UpdateChannel.versionFile.host() == UpdateChannel.page.host())
        let parts = try #require(URLComponents(url: UpdateChannel.install, resolvingAgainstBaseURL: false))
        #expect(parts.scheme == "itms-services")
        #expect(parts.queryItems?.first { $0.name == "url" }?.value == "\(UpdateChannel.page)manifest.plist")
    }
}

/// Gives prepared answers in place of the network, and counts the requests.
private actor FakePage {
    var answer: Result<Data, any Error>
    private(set) var requests = 0

    init(_ answer: Result<Data, any Error>) { self.answer = answer }
    func set(_ answer: Result<Data, any Error>) { self.answer = answer }
    func load() throws -> Data {
        requests += 1
        return try answer.get()
    }
}

@MainActor @Suite struct UpdateCheckerTests {
    private let defaults: UserDefaults

    init() throws {
        defaults = try #require(UserDefaults(suiteName: "UpdateCheckerTests.\(UUID().uuidString)"))
    }

    private func checker(_ page: FakePage, automatic: Bool = false, build: String = "700", opens: Bool = true) -> UpdateChecker {
        UpdateChecker(
            checksAutomatically: { automatic },
            info: ["CFBundleShortVersionString": "0.1.0", "CFBundleVersion": build],
            defaults: defaults,
            load: { try await page.load() },
            openInstallLink: { opens }
        )
    }

    @Test func findsAnUpdateAndRemembersIt() async throws {
        let page = FakePage(.success(json()))
        let first = checker(page)
        #expect(first.state == .idle)
        await first.check()
        #expect(first.availableUpdate?.build == 701)

        #expect(checker(page).availableUpdate?.build == 701)
        #expect(checker(page, build: "701").state == .idle)  // after the installation
        #expect(await page.requests == 1)
    }

    @Test func sameOrOlderBuildIsUpToDate() async {
        for build in ["701", "702"] {
            let updates = checker(FakePage(.success(json())), build: build)
            await updates.check()
            #expect(updates.state == .upToDate)
        }
    }

    @Test func manualCheckShowsTheFailure() async {
        let updates = checker(FakePage(.success(Data("<html>".utf8))))
        await updates.check()
        guard case .failed(let text) = updates.state else {
            Issue.record("no failure")
            return
        }
        #expect(!text.isEmpty)
    }

    @Test func automaticCheckNeedsPermission() async {
        let page = FakePage(.success(json()))
        await checker(page, automatic: false).checkAutomaticallyIfNeeded()
        #expect(await page.requests == 0)
    }

    @Test func automaticCheckRunsOnceADay() async {
        let page = FakePage(.failure(URLError(.timedOut)))
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        for hours in [0, 1, 23.9] {
            let updates = checker(page, automatic: true)
            await updates.checkAutomaticallyIfNeeded(now: start + hours * 3600)
            #expect(updates.state == .idle)  // a failure in the background is not shown
        }
        #expect(await page.requests == 1)
        await checker(page, automatic: true).checkAutomaticallyIfNeeded(now: start + 24 * 3600)
        #expect(await page.requests == 2)
        // The clock was moved back.
        await checker(page, automatic: true).checkAutomaticallyIfNeeded(now: start)
        #expect(await page.requests == 3)
    }

    @Test func failedAutomaticCheckKeepsTheKnownUpdate() async {
        let page = FakePage(.success(json()))
        await checker(page).check()
        await page.set(.failure(URLError(.notConnectedToInternet)))
        let updates = checker(page, automatic: true)
        await updates.checkAutomaticallyIfNeeded(now: .now + 48 * 3600)
        #expect(updates.availableUpdate?.build == 701)
    }

    @Test func installNeedsAnUpdate() async {
        let page = FakePage(.success(json()))
        let updates = checker(page)
        await updates.install()
        #expect(updates.installation == .notStarted)
        await updates.check()
        await updates.install()
        #expect(updates.installation == .requested)

        let refused = checker(page, opens: false)
        await refused.install()
        #expect(refused.installation == .impossible)
    }
}
