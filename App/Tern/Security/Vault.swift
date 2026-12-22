import CryptoKit
import Foundation
import LocalAuthentication
import Observation
import TernCore

/// The encrypted store for servers, snippets, known hosts and the names of the keys.
///
/// The lock is not only a screen. While the vault is locked, the key is not in memory and the contents are empty.
@Observable
final class Vault {
    nonisolated enum State: Equatable, Sendable {
        /// First start: there is no vault yet.
        case empty
        case locked
        case unlocked
        case unavailable(VaultProblem)
    }

    nonisolated enum VaultProblem: Equatable, Sendable {
        case noPasscode
        case damaged
        /// The file is there and its key is not, for example after a restore to another phone.
        case keyMissing
        case newerVersion
        /// The text has only an error code. It has no user data.
        case storage(String)
    }

    private(set) var state: State {
        didSet { if state != oldValue { stateDidChange() } }
    }
    /// Empty while the vault is locked.
    private(set) var contents = VaultContents()

    /// ``AppLock`` uses this and not Observation, because Observation reports a change too late: the cover must be
    /// on the screen before iOS draws the next picture.
    @ObservationIgnored var stateDidChange: () -> Void = {}
    /// The authenticated context while the vault is unlocked. With it, passwords and keys do not ask again.
    @ObservationIgnored private(set) var context: LAContext?
    @ObservationIgnored let secrets: any SecretStore
    @ObservationIgnored let prompts: PromptCoordinator

    @ObservationIgnored private var key: SymmetricKey?
    @ObservationIgnored private let file: VaultFile
    @ObservationIgnored private let isProtectedDataAvailable: () -> Bool
    @ObservationIgnored private let eraseLocalData: () throws -> Void
    /// The `unlock()` or `create()` that runs now. A second caller waits for the same result.
    @ObservationIgnored private var opening: Task<Void, any Error>?
    /// Increases with each lock, so that a lock always wins against an unlock that is not complete.
    @ObservationIgnored private var lockCount = 0

    private static let keyAccount = "vault"

    init(
        secrets: any SecretStore, authenticator: any Authenticator, file: VaultFile,
        isProtectedDataAvailable: @escaping () -> Bool, eraseLocalData: @escaping () throws -> Void
    ) {
        self.secrets = secrets
        self.prompts = PromptCoordinator(authenticator: authenticator)
        self.file = file
        self.isProtectedDataAvailable = isProtectedDataAvailable
        self.eraseLocalData = eraseLocalData
        // iOS can start the app in the background while the phone is locked. Then "key not found" proves nothing, and
        // `UIApplication.shared` does not exist yet. `refresh()` looks for the key when the app becomes active.
        self.state = Self.startState(hasPasscode: authenticator.hasPasscode(), hasFile: file.exists, hasKey: nil)
    }

    /// `hasKey` is nil if the app cannot know it now.
    static func startState(hasPasscode: Bool, hasFile: Bool, hasKey: Bool?) -> State {
        guard hasPasscode else { return .unavailable(.noPasscode) }
        // A key without a file is from an app that the user deleted. `create()` replaces it.
        guard hasFile else { return .empty }
        return hasKey == false ? .unavailable(.keyMissing) : .locked
    }

    /// Call this when the app becomes active: the user can add or remove the passcode while the app is away.
    func refresh() {
        guard opening == nil else { return }
        guard prompts.authenticator.hasPasscode() else {
            if state == .unlocked { lock() }
            state = .unavailable(.noPasscode)
            return
        }
        switch state {
        case .unlocked: break
        // Only another attempt to unlock can change these. If they became `.locked` here, the lock screen would ask
        // for Face ID again and again.
        case .unavailable(.damaged), .unavailable(.newerVersion), .unavailable(.storage): break
        case .empty, .locked, .unavailable(.noPasscode), .unavailable(.keyMissing): state = currentState()
        }
    }

    /// Makes a new key and an empty vault, then unlocks it. If the user closes the Face ID dialog, the function
    /// returns without an error and the state stays `.empty`.
    func create() async throws {
        try await open { try await self.performCreate() }
    }

    /// Shows Face ID or the passcode. If the user closes the dialog, the function returns without an error and the
    /// state stays `.locked`.
    func unlock() async throws {
        try await open { try await self.performUnlock() }
    }

    /// Removes the key and the contents from memory, and closes all Face ID dialogs.
    func lock() {
        lockCount += 1
        prompts.cancelAll()
        context?.invalidate()
        context = nil
        key = nil
        contents = VaultContents()
        if state == .unlocked { state = .locked }
    }

    /// Changes the contents and saves them. If this throws, the old contents stay in memory and in the file.
    func update(_ change: (inout VaultContents) -> Void) throws {
        guard state == .unlocked, let key else { throw VaultError.locked }
        var new = contents
        change(&new)
        guard new != contents else { return }
        do {
            try file.write(VaultEnvelope.seal(new, with: key))
        } catch {
            throw VaultError.saveFailed
        }
        contents = new
    }

    /// Removes the vault, all Keychain items, the downloads and the preferences.
    func eraseEverything() throws {
        lock()
        // Do all steps, also after an error. The Keychain is first, because without the key the file is useless.
        var firstError: (any Error)?
        for step in [secrets.deleteAll, file.delete, eraseLocalData] as [() throws -> Void] {
            do { try step() } catch { firstError = firstError ?? error }
        }
        state = currentState()
        if firstError != nil { throw VaultError.eraseFailed }
    }

    // MARK: - Private

    private func currentState() -> State {
        let hasKey = isProtectedDataAvailable() ? try? secrets.contains(.vaultKey, account: Self.keyAccount) : nil
        return Self.startState(hasPasscode: prompts.authenticator.hasPasscode(), hasFile: file.exists, hasKey: hasKey)
    }

    private func open(_ work: @escaping () async throws -> Void) async throws {
        if let opening { return try await opening.value }
        let task = Task {
            defer { opening = nil }
            try await work()
        }
        opening = task
        try await task.value
    }

    private func performCreate() async throws {
        // Do not trust the old state: this function replaces the key, and that would destroy an existing vault.
        guard isProtectedDataAvailable() else { throw VaultError.deviceLocked }
        state = currentState()
        guard state == .empty else { throw VaultError.alreadyExists }

        guard let context = try await authenticatedContext(reason: "Protect your servers and keys") else { return }
        let key = SymmetricKey(size: .bits256)
        do {
            // iOS keeps Keychain items when the user deletes the app. They are useless without the old vault.
            try secrets.deleteAll()
            let bytes = key.withUnsafeBytes { Data($0) }
            try secrets.save(bytes, kind: .vaultKey, account: Self.keyAccount)
            // Make sure that the key comes back before the user puts data in the vault.
            guard try secrets.read(.vaultKey, account: Self.keyAccount, context: context) == bytes else {
                throw KeychainError.unexpectedData
            }
            try file.write(VaultEnvelope.seal(VaultContents(), with: key))
        } catch {
            context.invalidate()
            try? secrets.delete(.vaultKey, account: Self.keyAccount)
            throw VaultError.saveFailed
        }
        becomeUnlocked(VaultContents(), key: key, context: context)
    }

    private func performUnlock() async throws {
        if state == .unlocked { return }
        if state == .empty { throw VaultError.locked }
        guard let context = try await authenticatedContext(reason: "Unlock your servers and keys") else { return }
        do {
            let key = try readKey(context)
            becomeUnlocked(try readContents(key), key: key, context: context)
        } catch {
            context.invalidate()
            switch error {
            case .cancelled: return
            case .unavailable(let problem): state = .unavailable(problem)
            default: break
            }
            throw error
        }
    }

    /// Returns nil if the user closed the dialog or if the vault was locked at the same time.
    private func authenticatedContext(reason: String) async throws(VaultError) -> LAContext? {
        let context = LAContext()
        let count = lockCount
        do {
            try await prompts.authenticate(context, reason: reason)
        } catch .cancelled {
            return nil
        } catch .noPasscode {
            state = .unavailable(.noPasscode)
            throw .unavailable(.noPasscode)
        } catch {
            throw .authenticationFailed
        }
        guard count == lockCount else {
            context.invalidate()
            return nil
        }
        return context
    }

    private func readKey(_ context: LAContext) throws(VaultError) -> SymmetricKey {
        let bytes: Data?
        do {
            bytes = try secrets.read(.vaultKey, account: Self.keyAccount, context: context)
        } catch {
            switch error {
            case .deviceLocked: throw .deviceLocked
            case .cancelled: throw .cancelled
            case .unexpectedData: throw .unavailable(.damaged)
            case .status(let status): throw .unavailable(.storage("Keychain error \(status)"))
            }
        }
        guard let bytes else {
            throw isProtectedDataAvailable() ? .unavailable(.keyMissing) : .deviceLocked
        }
        guard bytes.count == 32 else { throw .unavailable(.damaged) }
        return SymmetricKey(data: bytes)
    }

    private func readContents(_ key: SymmetricKey) throws(VaultError) -> VaultContents {
        let data: Data
        do {
            data = try file.read()
        } catch {
            // Data Protection refuses the file while the phone is locked. That is not damage.
            if !isProtectedDataAvailable() || (error as? CocoaError)?.code == .fileReadNoPermission {
                throw .deviceLocked
            }
            throw .unavailable(.storage("File error \((error as NSError).code)"))
        }
        do {
            return try VaultEnvelope.open(data, with: key)
        } catch {
            throw .unavailable(error == .newerVersion ? .newerVersion : .damaged)
        }
    }

    private func becomeUnlocked(_ contents: VaultContents, key: SymmetricKey, context: LAContext) {
        self.contents = contents
        self.key = key
        self.context = context
        state = .unlocked
    }
}
