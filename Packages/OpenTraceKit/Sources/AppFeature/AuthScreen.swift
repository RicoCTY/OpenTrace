import SwiftUI
import UIKit
import WTCore
import WTDesignSystem

/// Email sign-in, registration with a 6-digit email code, and password reset.
struct AuthScreen: View {
    let session: SessionStore

    private enum Step: Equatable {
        case signIn, signUp, verify(email: String), forgot, reset(email: String)
    }

    private enum Field: Hashable { case name, email, password, code, newPassword }

    @Environment(\.locale) private var locale
    @State private var step = Step.signIn
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var code = ""
    @State private var newPassword = ""
    @State private var showsPassword = false
    @State private var busy = false
    @State private var message: String?
    @State private var notice: String?
    @State private var resendAvailableAt = Date.distantPast
    @FocusState private var focus: Field?

    private var chinese: Bool { locale.prefersChinese }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                AppLogoMark(size: 44)
                    .padding(.top, 24)
                Text(title)
                    .font(.system(size: 31, weight: .heavy))
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 28)
                Text(subtitle)
                    .font(.body)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
                VStack(spacing: 14) { fields }
                    .padding(.top, 28)
                if let message {
                    Label(message, systemImage: "exclamationmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(Theme.danger)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 14)
                        .accessibilityAddTraits(.updatesFrequently)
                }
                if let notice {
                    Label(notice, systemImage: "checkmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(Theme.success)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 14)
                }
                InkButton(primaryTitle, isLoading: busy, action: submit)
                    .disabled(!canSubmit)
                    .opacity(canSubmit || busy ? 1 : 0.4)
                    .padding(.top, 24)
                footer
                    .padding(.top, 18)
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.background.ignoresSafeArea())
        .animation(.easeOut(duration: 0.2), value: step)
        .onChange(of: step) { _, _ in
            message = nil
            focus = nil
        }
    }

    // MARK: Copy

    private var title: String {
        switch step {
        case .signIn: chinese ? zh("登入 OpenTrace") : "Sign in to OpenTrace"
        case .signUp: chinese ? zh("建立帳戶") : "Create your account"
        case .verify: chinese ? zh("確認你的電郵") : "Check your email"
        case .forgot: chinese ? zh("重設密碼") : "Reset your password"
        case .reset: chinese ? zh("設定新密碼") : "Set a new password"
        }
    }

    private var subtitle: String {
        switch step {
        case .signIn: chinese ? zh("用電郵登入，繼續規劃你的香港路線。") : "Use your email to pick up your Hong Kong routes."
        case .signUp: chinese ? zh("只需電郵和密碼。你的路線和收藏會在所有裝置同步。") : "Just an email and a password. Your routes and saves follow you to any device."
        case .verify(let email): chinese ? zh("我們已把 6 位數驗證碼寄到 \(email)。") : "We sent a 6-digit code to \(email)."
        case .forgot: chinese ? zh("輸入帳戶電郵，我們會寄上驗證碼。") : "Enter your account email and we'll send you a code."
        case .reset(let email): chinese ? zh("輸入寄到 \(email) 的驗證碼及新密碼。") : "Enter the code sent to \(email) and choose a new password."
        }
    }

    private var primaryTitle: String {
        switch step {
        case .signIn: chinese ? zh("登入") : "Sign in"
        case .signUp: chinese ? zh("建立帳戶") : "Create account"
        case .verify: chinese ? zh("確認") : "Confirm"
        case .forgot: chinese ? zh("寄出驗證碼") : "Send code"
        case .reset: chinese ? zh("更新密碼") : "Update password"
        }
    }

    // MARK: Fields

    @ViewBuilder
    private var fields: some View {
        switch step {
        case .signIn:
            emailField
            passwordField(text: $password, field: .password, content: .password)
            Button(chinese ? zh("忘記密碼？") : "Forgot password?") { step = .forgot }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.brandText)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .trailing)
        case .signUp:
            box(label: chinese ? zh("名稱") : "Name", field: .name) {
                TextField(chinese ? zh("其他人會看到的名稱") : "What people see", text: $name)
                    .textContentType(.name)
                    .submitLabel(.next)
                    .onSubmit { focus = .email }
            }
            emailField
            passwordField(text: $password, field: .password, content: .newPassword)
            Text(chinese ? zh("密碼至少 8 個字元。") : "At least 8 characters.")
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .verify:
            codeField
        case .forgot:
            emailField
        case .reset:
            codeField
            passwordField(text: $newPassword, field: .newPassword, content: .newPassword)
        }
    }

    private var emailField: some View {
        box(label: chinese ? zh("電郵") : "Email", field: .email) {
            TextField("name@example.com", text: $email)
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(step == .forgot ? .send : .next)
                .onSubmit { if step == .forgot { submit() } else { focus = .password } }
        }
    }

    private func passwordField(text: Binding<String>, field: Field, content: UITextContentType) -> some View {
        box(label: field == .newPassword ? (chinese ? zh("新密碼") : "New password") : (chinese ? zh("密碼") : "Password"), field: field) {
            HStack(spacing: 8) {
                Group {
                    if showsPassword {
                        TextField(chinese ? zh("密碼") : "Password", text: text)
                    } else {
                        SecureField(chinese ? zh("密碼") : "Password", text: text)
                    }
                }
                .textContentType(content)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .onSubmit(submit)
                Button {
                    showsPassword.toggle()
                } label: {
                    Image(systemName: showsPassword ? "eye.slash" : "eye")
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(showsPassword ? (chinese ? zh("隱藏密碼") : "Hide password") : (chinese ? zh("顯示密碼") : "Show password"))
            }
        }
    }

    private var codeField: some View {
        box(label: chinese ? zh("驗證碼") : "Code", field: .code) {
            TextField("123456", text: $code)
                .textContentType(.oneTimeCode)
                .keyboardType(.numberPad)
                .font(.title3.monospacedDigit().weight(.semibold))
                .onChange(of: code) { _, value in
                    let digits = String(value.filter(\.isNumber).prefix(6))
                    if digits != value { code = digits }
                    if digits.count == 6, case .verify = step { submit() }
                }
        }
        .onAppear { focus = .code }
    }

    private func box<Content: View>(label: String, field: Field, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
            content()
                .font(.body)
                .focused($focus, equals: field)
                .padding(.horizontal, 14)
                .frame(minHeight: 50)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(focus == field ? Theme.brand : Theme.stroke, lineWidth: focus == field ? 2 : 1)
                )
        }
    }

    // MARK: Footer

    @ViewBuilder
    private var footer: some View {
        switch step {
        case .signIn:
            switchLink(chinese ? zh("未有帳戶？") : "Don't have an account?", action: chinese ? zh("註冊") : "Sign up") { step = .signUp }
        case .signUp:
            switchLink(chinese ? zh("已有帳戶？") : "Have an account already?", action: chinese ? zh("登入") : "Sign in") { step = .signIn }
        case .verify(let email):
            VStack(alignment: .leading, spacing: 4) {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let wait = Int(resendAvailableAt.timeIntervalSince(context.date).rounded(.up))
                    Button(wait > 0
                           ? (chinese ? zh("\(wait) 秒後可重新寄出") : "Resend code in \(wait)s")
                           : (chinese ? zh("重新寄出驗證碼") : "Resend code")) {
                        resend(email)
                    }
                    .disabled(wait > 0 || busy)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(wait > 0 ? Theme.textSecondary : Theme.brandText)
                    .frame(minHeight: 44)
                }
                Button(chinese ? zh("用另一個電郵") : "Use a different email") { step = .signUp }
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .frame(minHeight: 44)
            }
        case .forgot, .reset:
            Button(chinese ? zh("返回登入") : "Back to sign in") { step = .signIn }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.brandText)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
    }

    private func switchLink(_ prompt: String, action: String, perform: @escaping () -> Void) -> some View {
        HStack(spacing: 4) {
            Text(prompt).foregroundStyle(Theme.textSecondary)
            Button(action, action: perform)
                .fontWeight(.semibold)
                .foregroundStyle(Theme.brandText)
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, minHeight: 44)
    }

    // MARK: Actions

    private var validEmail: Bool {
        let value = email.trimmingCharacters(in: .whitespaces)
        return value.contains("@") && value.split(separator: "@").last?.contains(".") == true
    }

    private var canSubmit: Bool {
        guard !busy else { return false }
        switch step {
        case .signIn: return validEmail && !password.isEmpty
        case .signUp: return validEmail && password.count >= 8
        case .verify: return code.count == 6
        case .forgot: return validEmail
        case .reset: return code.count == 6 && newPassword.count >= 8
        }
    }

    private func submit() {
        guard canSubmit else { return }
        let current = step
        busy = true
        message = nil
        notice = nil
        Task {
            defer { busy = false }
            do {
                switch current {
                case .signIn:
                    try await session.signIn(email: email, password: password)
                case .signUp:
                    if try await session.signUp(email: email, password: password, name: name) {
                        resendAvailableAt = Date().addingTimeInterval(60)
                        step = .verify(email: email.trimmingCharacters(in: .whitespaces).lowercased())
                    }
                case .verify(let address):
                    try await session.verifySignUp(email: address, code: code)
                case .forgot:
                    try await session.sendPasswordReset(email: email)
                    code = ""
                    step = .reset(email: email.trimmingCharacters(in: .whitespaces).lowercased())
                case .reset(let address):
                    try await session.resetPassword(email: address, code: code, newPassword: newPassword)
                }
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch {
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                message = (error as? AuthMessage)?.text(chinese: chinese) ?? AuthMessage(error).text(chinese: chinese)
                if case .verify = current { code = "" }
            }
        }
    }

    private func resend(_ address: String) {
        busy = true
        Task {
            defer { busy = false }
            do {
                try await session.resendSignUpCode(email: address)
                resendAvailableAt = Date().addingTimeInterval(60)
                notice = chinese ? zh("已重新寄出驗證碼。") : "We sent a new code."
            } catch {
                message = AuthMessage(error).text(chinese: chinese)
            }
        }
    }
}
