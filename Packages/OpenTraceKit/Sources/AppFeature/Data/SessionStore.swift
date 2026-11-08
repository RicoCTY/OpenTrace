import Foundation
import Observation
import Supabase
import WTCore

/// Email and password accounts on Supabase Auth.
@Observable
@MainActor
final class SessionStore {
    enum Phase: Equatable {
        case starting
        case signedOut
        case signedIn(userID: UUID, email: String)
    }

    private(set) var phase: Phase = .starting
    private let client: SupabaseClient?
    private var listener: Task<Void, Never>?

    init(client: SupabaseClient?) {
        self.client = client
    }

    var userID: UUID? {
        if case .signedIn(let id, _) = phase { return id }
        return nil
    }

    var email: String? {
        if case .signedIn(_, let email) = phase { return email }
        return nil
    }

    func start() {
        guard listener == nil else { return }
        guard let client else {
            phase = .signedOut
            return
        }
        listener = Task { [weak self] in
            for await (_, session) in client.auth.authStateChanges {
                self?.apply(session)
            }
        }
    }

    private func apply(_ session: Session?) {
        if let session {
            phase = .signedIn(userID: session.user.id, email: session.user.email ?? "")
        } else {
            phase = .signedOut
        }
    }

    // MARK: Email and password

    func signIn(email: String, password: String) async throws {
        let client = try requireClient()
        do {
            let session = try await client.auth.signIn(email: normalized(email), password: password)
            apply(session)
        } catch {
            throw AuthMessage(error)
        }
    }

    /// Returns true when the account still needs its email code before it can sign in.
    func signUp(email: String, password: String, name: String) async throws -> Bool {
        let client = try requireClient()
        do {
            let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
            let response = try await client.auth.signUp(
                email: normalized(email),
                password: password,
                data: trimmedName.isEmpty ? nil : ["display_name": .string(trimmedName), "full_name": .string(trimmedName)]
            )
            switch response {
            case .session(let session):
                apply(session)
                return false
            case .user(let user):
                // An existing email comes back with no identity, and no code is sent.
                if user.identities?.isEmpty == true {
                    throw AuthMessage(
                        english: "There's already an account with this email. Sign in instead.",
                        chinese: zh("此電郵已有帳戶，請直接登入。")
                    )
                }
                return true
            }
        } catch {
            throw AuthMessage(error)
        }
    }

    func verifySignUp(email: String, code: String) async throws {
        let client = try requireClient()
        do {
            let response = try await client.auth.verifyOTP(email: normalized(email), token: code, type: .signup)
            if case .session(let session) = response { apply(session) }
        } catch {
            throw AuthMessage(error)
        }
    }

    func resendSignUpCode(email: String) async throws {
        let client = try requireClient()
        do {
            try await client.auth.resend(email: normalized(email), type: .signup)
        } catch {
            throw AuthMessage(error)
        }
    }

    func sendPasswordReset(email: String) async throws {
        let client = try requireClient()
        do {
            try await client.auth.resetPasswordForEmail(normalized(email))
        } catch {
            throw AuthMessage(error)
        }
    }

    func resetPassword(email: String, code: String, newPassword: String) async throws {
        let client = try requireClient()
        do {
            let response = try await client.auth.verifyOTP(email: normalized(email), token: code, type: .recovery)
            if case .session(let session) = response { apply(session) }
            _ = try await client.auth.update(user: UserAttributes(password: newPassword))
        } catch {
            throw AuthMessage(error)
        }
    }

    func signOut() async {
        try? await client?.auth.signOut()
        phase = .signedOut
    }

    private func requireClient() throws -> SupabaseClient {
        guard let client else { throw AppDataError.offline }
        return client
    }

    private func normalized(_ email: String) -> String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

/// Plain-language messages for the auth errors people actually hit.
struct AuthMessage: LocalizedError {
    let english: String
    let chinese: String

    init(english: String, chinese: String) {
        self.english = english
        self.chinese = chinese
    }

    init(_ error: Error) {
        if let message = error as? AuthMessage {
            self = message
            return
        }
        if let auth = error as? AuthError {
            switch auth.errorCode {
            case .invalidCredentials:
                english = "That email and password don't match."
                chinese = zh("電郵或密碼不正確。")
            case .emailNotConfirmed:
                english = "Confirm your email first. Enter the code we sent you."
                chinese = zh("請先確認電郵，輸入我們寄給你的驗證碼。")
            case .userAlreadyExists, .emailExists:
                english = "There's already an account with this email. Sign in instead."
                chinese = zh("此電郵已有帳戶，請直接登入。")
            case .weakPassword:
                english = "Choose a stronger password: at least 8 characters."
                chinese = zh("請使用較安全的密碼，至少 8 個字元。")
            case .otpExpired:
                english = "That code is wrong or has expired. Ask for a new one."
                chinese = zh("驗證碼不正確或已過期，請重新索取。")
            case .overEmailSendRateLimit:
                english = "Too many emails were sent just now. Wait a little and try again."
                chinese = zh("電郵寄出次數已達上限，請稍後再試。")
            case .overRequestRateLimit:
                english = "Too many tries. Wait a minute and try again."
                chinese = zh("嘗試次數太多，請稍候一分鐘再試。")
            case .signupDisabled:
                english = "New accounts are turned off right now."
                chinese = zh("目前暫停建立新帳戶。")
            case .emailAddressNotAuthorized:
                english = "That email can't be used to sign up yet."
                chinese = zh("這個電郵暫時不能用來註冊。")
            case .samePassword:
                english = "Choose a password you haven't used before."
                chinese = zh("請使用一個新的密碼。")
            default:
                english = auth.localizedDescription
                chinese = auth.localizedDescription
            }
        } else if (error as? URLError) != nil || error is AppDataError {
            english = "Can't reach OpenTrace. Check your connection and try again."
            chinese = zh("無法連線，請檢查網絡後再試。")
        } else {
            english = error.localizedDescription
            chinese = error.localizedDescription
        }
    }

    func text(chinese: Bool) -> String { chinese ? self.chinese : english }
    var errorDescription: String? { english }
}
