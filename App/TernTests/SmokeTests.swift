import Foundation
import Testing

@testable import Tern

@Suite struct SmokeTests {
    @Test func hosts() { #expect(Bundle.main.bundleIdentifier != nil) }
}
