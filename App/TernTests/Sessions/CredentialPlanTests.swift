import Foundation
import TernCore
import TernSSH
import Testing

@testable import Tern

struct CredentialPlanTests {
    private let all: Set<SSHAuthMethod> = [.publicKey, .password, .keyboardInteractive]
    private let keyID = UUID()

    private func challenge(_ prompts: (String, Bool)...) -> SSHChallenge {
        SSHChallenge(
            name: "", instruction: "", prompts: prompts.map { SSHChallenge.Prompt(text: $0.0, isSecret: $0.1) })
    }

    @Test func offersTheKeyOnceThenAsksForAPassword() {
        var plan = CredentialPlan(authentication: .key(keyID))
        #expect(plan.next(available: all) == .key(keyID))
        #expect(plan.next(available: all) == .askPassword(isRetry: false))
        #expect(plan.next(available: all) == .askPassword(isRetry: true))
    }

    @Test func stopsIfTheServerAcceptsOnlyKeysAndRefusedOurs() {
        var plan = CredentialPlan(authentication: .key(keyID))
        #expect(plan.next(available: [.publicKey]) == .key(keyID))
        #expect(plan.next(available: [.publicKey]) == .stop)
    }

    @Test func continuesWithASecondFactorAfterTheKey() {
        var plan = CredentialPlan(authentication: .key(keyID))
        #expect(plan.next(available: [.publicKey]) == .key(keyID))
        #expect(plan.next(available: [.keyboardInteractive]) == .keyboardInteractive)
    }

    @Test func sendsTheSavedPasswordOnlyOnce() {
        var plan = CredentialPlan(authentication: .savedPassword)
        #expect(plan.next(available: all) == .savedPassword)
        #expect(plan.next(available: [.password]) == .askPassword(isRetry: true))
        #expect(plan.next(available: [.password]) == .askPassword(isRetry: true))
    }

    @Test func asksWithoutAnErrorIfNoPasswordIsSaved() {
        var plan = CredentialPlan(authentication: .savedPassword)
        #expect(plan.next(available: [.password]) == .savedPassword)
        plan.savedPasswordWasMissing()
        #expect(plan.next(available: [.password]) == .askPassword(isRetry: false))
    }

    @Test func neverMakesMoreThanFourAttempts() {
        var plan = CredentialPlan(authentication: .askEveryTime)
        for _ in 0..<4 { #expect(plan.next(available: [.password]) != .stop) }
        #expect(plan.next(available: [.password]) == .stop)
    }

    @Test func triesKeyboardInteractiveAfterTwoWrongPasswords() {
        var plan = CredentialPlan(authentication: .askEveryTime)
        _ = plan.next(available: all)
        _ = plan.next(available: all)
        #expect(plan.next(available: all) == .keyboardInteractive)
    }

    @Test func doesNotRepeatKeyboardInteractiveWithoutQuestions() {
        var plan = CredentialPlan(authentication: .askEveryTime)
        #expect(plan.next(available: [.keyboardInteractive]) == .keyboardInteractive)
        #expect(plan.next(available: [.keyboardInteractive]) == .stop)
    }

    @Test func answersOnePasswordPromptWithTheSavedPassword() {
        var plan = CredentialPlan(authentication: .savedPassword)
        _ = plan.next(available: [.keyboardInteractive])
        #expect(plan.answersWithSavedPassword(challenge(("Password: ", true))) == true)
        // The server asks again, so the password was wrong.
        #expect(plan.answersWithSavedPassword(challenge(("Password: ", true))) == false)
    }

    @Test func doesNotSendTheSavedPasswordWithTwoMethods() {
        var plan = CredentialPlan(authentication: .savedPassword)
        #expect(plan.next(available: all) == .savedPassword)
        #expect(plan.answersWithSavedPassword(challenge(("Password: ", true))) == false)
    }

    @Test func doesNotUseASavedPasswordThatTheUserDidNotSelect() {
        var plan = CredentialPlan(authentication: .askEveryTime)
        #expect(plan.answersWithSavedPassword(challenge(("Password: ", true))) == false)
    }

    @Test(arguments: [
        "Verification code: ", "One-time password (OTP) for ana: ", "New password: ", "Passcode or option: ",
    ])
    func leavesOtherPromptsToTheUser(_ prompt: String) {
        #expect(!CredentialPlan.asksOnlyForPassword(challenge((prompt, true))))
    }

    @Test func leavesVisibleAndMultiplePromptsToTheUser() {
        #expect(!CredentialPlan.asksOnlyForPassword(challenge(("Password: ", false))))
        #expect(!CredentialPlan.asksOnlyForPassword(challenge(("Password: ", true), ("Token: ", true))))
        #expect(CredentialPlan.asksOnlyForPassword(challenge(("ana@server's password: ", true))))
    }

    @Test func recognisesPromptsForCodes() {
        #expect(ChallengeText.asksForCode("Verification code:"))
        #expect(!ChallengeText.asksForCode("Password:"))
    }
}
