import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit
import WTCore
import WTDesignSystem

/// The illustration behind both auth steps. It takes no inputs, so typing never re-evaluates it,
/// and its soft lower edge is a blur baked once rather than a live filter redrawn every frame.
private struct AuthHeroBackdrop: View {
    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let band = size.height * 0.52
            ZStack(alignment: .bottom) {
                Color(hex: 0x7ECBFA)
                fill(Self.sharp, size)
                fill(Self.blurred, size)
                    .mask(alignment: .bottom) {
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0),
                                .init(color: .black.opacity(0.35), location: 0.28),
                                .init(color: .black, location: 0.55),
                                .init(color: .black, location: 1),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: band)
                    }
                LinearGradient(
                    stops: [
                        .init(color: .white.opacity(0), location: 0),
                        .init(color: .white.opacity(0.45), location: 0.32),
                        .init(color: .white.opacity(0.9), location: 0.58),
                        .init(color: .white, location: 0.78),
                        .init(color: .white, location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: band)
            }
            .frame(width: size.width, height: size.height)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func fill(_ image: UIImage?, _ size: CGSize) -> some View {
        if let image {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .clipped()
        }
    }

    @MainActor private static let sharp = UIImage(named: "AuthHero", in: .main, with: nil)
    @MainActor private static let blurred: UIImage? = sharp.flatMap { blur($0) }

    private nonisolated static func blur(_ image: UIImage) -> UIImage? {
        guard let input = CIImage(image: image) else { return nil }
        let filter = CIFilter.gaussianBlur()
        filter.inputImage = input.clampedToExtent()
        // Pixels in the asset, roughly matching a 22 pt blur once the image is scaled to fill the screen.
        filter.radius = 32
        guard let output = filter.outputImage?.cropped(to: input.extent),
              let cgImage = CIContext(options: [.cacheIntermediates: false]).createCGImage(output, from: input.extent)
        else { return nil }
        return UIImage(cgImage: cgImage, scale: image.scale, orientation: image.imageOrientation)
    }
}

/// Email sign-in, registration with a 6-digit email code, and password reset.
struct AuthScreen: View {
    let session: SessionStore

    private enum Step: Equatable {
        case signIn, signUp, verify(email: String), forgot, reset(email: String)
    }

    private enum Field: Hashable { case email, password, code, newPassword }

    @Environment(\.locale) private var locale
    @State private var showsEmail = false
    @State private var step = Step.signIn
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
        ZStack(alignment: .bottom) {
            if showsEmail {
                Color.clear
                    .contentShape(Rectangle())
                    .ignoresSafeArea(.container)
                    .onTapGesture { focus = nil }
            }
            welcome
                .ignoresSafeArea(.keyboard)
            if showsEmail {
                sheet
                    .transition(.move(edge: .bottom))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            AuthHeroBackdrop()
        }
        .environment(\.colorScheme, .light)
        .onChange(of: step) { _, _ in
            message = nil
            focus = nil
        }
    }

    private var welcome: some View {
        GeometryReader { proxy in
            VStack(spacing: 0) {
                AppLogoMark(size: 84)
                    .padding(.top, proxy.size.height * 0.22)
                    .animation(nil, value: showsEmail)
                    .allowsHitTesting(!showsEmail)
                if showsEmail {
                    Spacer(minLength: 16)
                        .allowsHitTesting(false)
                } else {
                    Spacer(minLength: 16)
                    welcomeTitle
                    continueButton
                        .padding(.top, 28)
                        .padding(.bottom, 16)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(!showsEmail)
        .animation(nil, value: showsEmail)
    }

    private var welcomeTitle: some View {
        Text(chinese ? zh("歡迎使用\nOpenTrace") : "Welcome to\nOpenTrace")
            .font(.system(size: 40, weight: .bold))
            .multilineTextAlignment(.center)
            .foregroundStyle(Color(hex: 0x0F1419))
    }

    private var continueButton: some View {
        Button {
            withAnimation(.smooth(duration: 0.28)) {
                showsEmail = true
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "envelope")
                Text(chinese ? zh("用電郵繼續") : "Continue with email")
            }
            .font(.body.weight(.semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background(Color(hex: 0x0F1419), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private var sheet: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.system(size: 22, weight: .heavy))
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if showsSubtitle {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
            }
            VStack(spacing: 12) { fields }
                .padding(.top, 16)
            if let message {
                Label(message, systemImage: "exclamationmark.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(Theme.danger)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)
                    .accessibilityAddTraits(.updatesFrequently)
            }
            if let notice {
                Label(notice, systemImage: "checkmark.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(Theme.success)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)
            }
            InkButton(primaryTitle, isLoading: busy, action: submit)
                .disabled(!canSubmit)
                .opacity(canSubmit || busy ? 1 : 0.4)
                .padding(.top, 16)
            footer
            sheetSwitch
        }
        .padding(.horizontal, 24)
        .padding(.top, 22)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity)
        .fixedSize(horizontal: false, vertical: true)
        .background {
            UnevenRoundedRectangle(
                topLeadingRadius: 28,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 0,
                topTrailingRadius: 28,
                style: .continuous
            )
            .fill(Color.white)
            .ignoresSafeArea(.container, edges: .bottom)
        }
        .animation(.easeOut(duration: 0.2), value: step)
    }

    private var showsSubtitle: Bool {
        switch step {
        case .signIn, .signUp: false
        case .verify, .forgot, .reset: true
        }
    }

    @ViewBuilder
    private var sheetSwitch: some View {
        switch step {
        case .signIn:
            switchLink(chinese ? zh("未有帳戶？") : "Don't have an account?", action: chinese ? zh("註冊") : "Sign up") { step = .signUp }
        case .signUp:
            switchLink(chinese ? zh("已有帳戶？") : "Have an account already?", action: chinese ? zh("登入") : "Sign in") { step = .signIn }
        default:
            EmptyView()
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
        .task { focus = .code }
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
        case .signIn, .signUp:
            EmptyView()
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
                    if try await session.signUp(email: email, password: password, name: "") {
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
