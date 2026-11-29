import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit
import WTCore
import WTDesignSystem

/// The illustration behind both auth steps. It takes no inputs for the base artwork, so typing
/// never re-renders the blur, while subtle ambient motion and an animated walking trace bring
/// the Hong Kong waterfront backdrop to life.
private struct AuthHeroBackdrop: View {
    var showsEmail: Bool
    var traceProgress: CGFloat
    var reduceMotion: Bool

    @State private var drift = false

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let band = size.height * 0.54
            ZStack(alignment: .bottom) {
                Color(hex: 0x7ECBFA)

                ZStack {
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
                }
                .scaleEffect(reduceMotion ? 1 : (showsEmail ? 1.0 : (drift ? 1.045 : 1.01)))
                .offset(y: reduceMotion ? 0 : (drift && !showsEmail ? -6 : 0))
                .animation(
                    reduceMotion ? nil : .easeInOut(duration: 11).repeatForever(autoreverses: true),
                    value: drift
                )
                .animation(reduceMotion ? nil : .smooth(duration: 0.4), value: showsEmail)

                AuthRouteTrace(progress: traceProgress, reduceMotion: reduceMotion)
                    .frame(width: size.width, height: size.height * 0.46)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, size.height * 0.08)
                    .opacity(showsEmail ? 0.35 : 1)
                    .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: showsEmail)

                LinearGradient(
                    stops: [
                        .init(color: .white.opacity(0), location: 0),
                        .init(color: .white.opacity(0.5), location: 0.28),
                        .init(color: .white.opacity(0.92), location: 0.54),
                        .init(color: .white, location: 0.74),
                        .init(color: .white, location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: band)

                if showsEmail {
                    Color.black.opacity(0.14)
                        .transition(.opacity)
                }
            }
            .frame(width: size.width, height: size.height)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else { return }
            drift = true
        }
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

/// Delicate animated walking trail drawn across the upper sky, echoing OpenTrace's route lines
/// with softly pulsing waypoint pins.
private struct AuthRouteTrace: View {
    var progress: CGFloat
    var reduceMotion: Bool

    @State private var pulse = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let p0 = CGPoint(x: w * 0.08, y: h * 0.78)
            let p1 = CGPoint(x: w * 0.34, y: h * 0.48)
            let p2 = CGPoint(x: w * 0.66, y: h * 0.62)
            let p3 = CGPoint(x: w * 0.90, y: h * 0.28)

            let path = Path { path in
                path.move(to: p0)
                path.addCurve(
                    to: p1,
                    control1: CGPoint(x: w * 0.16, y: h * 0.56),
                    control2: CGPoint(x: w * 0.24, y: h * 0.44)
                )
                path.addCurve(
                    to: p2,
                    control1: CGPoint(x: w * 0.46, y: h * 0.52),
                    control2: CGPoint(x: w * 0.54, y: h * 0.68)
                )
                path.addCurve(
                    to: p3,
                    control1: CGPoint(x: w * 0.78, y: h * 0.54),
                    control2: CGPoint(x: w * 0.84, y: h * 0.36)
                )
            }

            ZStack {
                path
                    .trim(from: 0, to: progress)
                    .stroke(
                        Color.white.opacity(0.65),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [6, 7])
                    )

                waypoint(at: p0, visible: progress >= 0.05, highlight: false)
                waypoint(at: p1, visible: progress >= 0.38, highlight: false)
                waypoint(at: p2, visible: progress >= 0.72, highlight: false)
                waypoint(at: p3, visible: progress >= 0.96, highlight: true)
            }
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }

    @ViewBuilder
    private func waypoint(at point: CGPoint, visible: Bool, highlight: Bool) -> some View {
        ZStack {
            if highlight {
                Circle()
                    .fill(Color.white.opacity(pulse ? 0.14 : 0.35))
                    .frame(width: pulse ? 28 : 16, height: pulse ? 28 : 16)
            }
            Circle()
                .fill(Color.white)
                .frame(width: highlight ? 11 : 8, height: highlight ? 11 : 8)
                .overlay {
                    Circle()
                        .fill(Theme.brand)
                        .frame(width: highlight ? 6 : 4, height: highlight ? 6 : 4)
                }
                .shadow(color: Color(hex: 0x0B78C2).opacity(0.25), radius: 4, y: 2)
        }
        .scaleEffect(visible ? 1 : 0.01)
        .opacity(visible ? 1 : 0)
        .animation(reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.35), value: visible)
        .position(point)
    }
}

/// Floating OpenTrace logo with ambient breathing halo and gentle levitation on welcome,
/// transitioning to a clean, background-free mark when the email sheet is open.
private struct AuthBrandBadge: View {
    var showsBackground: Bool
    var reduceMotion: Bool

    @State private var breathe = false
    @State private var float = false

    private let tileSize: CGFloat = 96
    private let cornerRadius: CGFloat = 26

    var body: some View {
        ZStack {
            if showsBackground {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color(hex: 0x2EC5FF).opacity(0.32), Color(hex: 0x1D9BF0).opacity(0)],
                            center: .center,
                            startRadius: 24,
                            endRadius: 76
                        )
                    )
                    .frame(width: 152, height: 152)
                    .scaleEffect(reduceMotion ? 1 : (breathe ? 1.12 : 0.92))
                    .opacity(reduceMotion ? 0.7 : (breathe ? 0.9 : 0.55))
                    .transition(.opacity.combined(with: .scale(scale: 0.85)))

                RoundedRectangle(cornerRadius: cornerRadius + 6, style: .continuous)
                    .stroke(Color.white.opacity(0.55), lineWidth: 1.5)
                    .frame(width: tileSize + 14, height: tileSize + 14)
                    .scaleEffect(reduceMotion ? 1 : (breathe ? 1.06 : 0.98))
                    .opacity(reduceMotion ? 0.45 : (breathe ? 0.2 : 0.55))
                    .transition(.opacity.combined(with: .scale(scale: 0.85)))

                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(Color.white.opacity(0.84))
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.white, Color.white.opacity(0.35)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1.2
                            )
                    }
                    .frame(width: tileSize, height: tileSize)
                    .shadow(color: Color(hex: 0x0B78C2).opacity(0.22), radius: 22, y: 12)
                    .transition(.opacity.combined(with: .scale(scale: 0.85)))
            }

            AppLogoMark(size: showsBackground ? 66 : 84)
        }
        .frame(width: tileSize, height: tileSize)
        .offset(y: (reduceMotion || !showsBackground) ? 0 : (float ? -4 : 4))
        .animation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.14), value: showsBackground)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 2.8).repeatForever(autoreverses: true)) {
                breathe = true
            }
            withAnimation(.easeInOut(duration: 3.2).repeatForever(autoreverses: true)) {
                float = true
            }
        }
    }
}

/// Subtle horizontal shake applied to the form on authentication errors.
private struct ShakeEffect: GeometryEffect {
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        let translation = sin(animatableData * .pi * 4) * 7
        return ProjectionTransform(CGAffineTransform(translationX: translation, y: 0))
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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

    // Entrance & interaction animation states
    @State private var logoVisible = false
    @State private var traceProgress: CGFloat = 0
    @State private var copyVisible = false
    @State private var actionsVisible = false
    @State private var sheetDragOffset: CGFloat = 0
    @State private var errorShake: CGFloat = 0

    private var chinese: Bool { locale.prefersChinese }

    var body: some View {
        ZStack {
            if showsEmail {
                Color.clear
                    .contentShape(Rectangle())
                    .ignoresSafeArea(.container)
                    .onTapGesture {
                        if focus != nil {
                            focus = nil
                        } else {
                            dismissSheet()
                        }
                    }
            }

            VStack(spacing: 0) {
                Spacer(minLength: 8)

                AuthBrandBadge(showsBackground: !showsEmail, reduceMotion: reduceMotion)
                    .opacity(logoVisible ? 1 : 0)
                    .scaleEffect(logoVisible ? 1 : 0.82)
                    .offset(y: logoVisible ? 0 : 18)
                    .allowsHitTesting(false)

                Spacer(minLength: showsEmail ? 8 : 24)

                if showsEmail {
                    sheet
                        .offset(y: max(0, sheetDragOffset))
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else {
                    VStack(spacing: 0) {
                        welcomeCopy
                            .opacity(copyVisible ? 1 : 0)
                            .offset(y: copyVisible ? 0 : 20)

                        welcomeActions
                            .padding(.top, 26)
                            .padding(.bottom, 16)
                            .opacity(actionsVisible ? 1 : 0)
                            .offset(y: actionsVisible ? 0 : 24)
                    }
                    .padding(.horizontal, 24)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            AuthHeroBackdrop(
                showsEmail: showsEmail,
                traceProgress: traceProgress,
                reduceMotion: reduceMotion
            )
        }
        .environment(\.colorScheme, .light)
        .onAppear(perform: runEntrance)
        .onChange(of: step) { _, _ in
            message = nil
            focus = nil
        }
    }

    private func runEntrance() {
        if reduceMotion {
            logoVisible = true
            traceProgress = 1
            copyVisible = true
            actionsVisible = true
            return
        }
        withAnimation(.spring(duration: 0.65, bounce: 0.24)) {
            logoVisible = true
        }
        withAnimation(.easeInOut(duration: 1.45).delay(0.12)) {
            traceProgress = 1
        }
        withAnimation(.spring(duration: 0.6, bounce: 0.14).delay(0.18)) {
            copyVisible = true
        }
        withAnimation(.spring(duration: 0.62, bounce: 0.14).delay(0.3)) {
            actionsVisible = true
        }
    }

    private func openSheet(for target: Step) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        step = target
        message = nil
        notice = nil
        sheetDragOffset = 0
        withAnimation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.12)) {
            showsEmail = true
        }
    }

    private func dismissSheet() {
        focus = nil
        withAnimation(reduceMotion ? nil : .spring(duration: 0.36, bounce: 0.08)) {
            showsEmail = false
            sheetDragOffset = 0
        }
    }

    // MARK: Welcome Stage

    private var welcomeCopy: some View {
        Text(chinese ? zh("探索香港，\n一步一足跡") : "Explore Hong Kong,\none step at a time")
            .font(.system(size: 34, weight: .bold))
            .tracking(-0.6)
            .multilineTextAlignment(.center)
            .foregroundStyle(Color(hex: 0x0F1419))
            .fixedSize(horizontal: false, vertical: true)
    }

    private var welcomeActions: some View {
        VStack(spacing: 11) {
            InkButton(chinese ? zh("用電郵登入") : "Sign in with email", symbol: "envelope.fill") {
                openSheet(for: .signIn)
            }
            .shadow(color: Color(hex: 0x1D9BF0).opacity(0.28), radius: 14, y: 6)

            Button {
                openSheet(for: .signUp)
            } label: {
                Text(chinese ? zh("建立新帳戶") : "Create an account")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color(hex: 0x0F1419))
                    .frame(maxWidth: .infinity)
                    .frame(height: Theme.buttonHeight)
                    .background(Color(hex: 0xF2F4F7), in: Capsule())
                    .overlay {
                        Capsule().strokeBorder(Color(hex: 0xE2E8F0), lineWidth: 1)
                    }
                    .contentShape(Capsule())
            }
            .buttonStyle(XPress())
            .accessibilityLabel(chinese ? zh("建立新帳戶") : "Create an account")
        }
    }

    // MARK: Auth Bottom Sheet

    private var sheet: some View {
        VStack(alignment: .leading, spacing: 0) {
            Capsule()
                .fill(Color(hex: 0xD6D9DD))
                .frame(width: 38, height: 4)
                .frame(maxWidth: .infinity)
                .padding(.top, 10)
                .padding(.bottom, 14)
                .accessibilityHidden(true)

            sheetHeader

            VStack(spacing: 12) { fields }
                .padding(.top, 18)

            if let message {
                Label(message, systemImage: "exclamationmark.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(Theme.danger)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                    .accessibilityAddTraits(.updatesFrequently)
            }
            if let notice {
                Label(notice, systemImage: "checkmark.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(Theme.success)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            InkButton(primaryTitle, isLoading: busy, action: submit)
                .disabled(!canSubmit)
                .opacity(canSubmit || busy ? 1 : 0.42)
                .padding(.top, 18)

            footer
            sheetSwitch
        }
        .modifier(ShakeEffect(animatableData: errorShake))
        .padding(.horizontal, 24)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity)
        .fixedSize(horizontal: false, vertical: true)
        .background {
            UnevenRoundedRectangle(
                topLeadingRadius: 30,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 0,
                topTrailingRadius: 30,
                style: .continuous
            )
            .fill(Color.white)
            .shadow(color: Color.black.opacity(0.12), radius: 24, y: -6)
            .ignoresSafeArea(.container, edges: .bottom)
        }
        .gesture(
            DragGesture(minimumDistance: 12)
                .onChanged { value in
                    guard value.translation.height > 0 else { return }
                    sheetDragOffset = value.translation.height
                }
                .onEnded { value in
                    if value.translation.height > 90 || value.predictedEndTranslation.height > 180 {
                        dismissSheet()
                    } else {
                        withAnimation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.15)) {
                            sheetDragOffset = 0
                        }
                    }
                }
        )
        .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: step)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: message)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: notice)
    }

    private var sheetHeader: some View {
        HStack(alignment: .top, spacing: 12) {
            if showsBackButton {
                Button(action: goBackStep) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(width: 34, height: 34)
                        .background(Color(hex: 0xF2F4F7), in: Circle())
                }
                .buttonStyle(XPress())
                .accessibilityLabel(chinese ? zh("返回") : "Back")
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 24, weight: .heavy))
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            Button(action: dismissSheet) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 34, height: 34)
                    .background(Color(hex: 0xF2F4F7), in: Circle())
            }
            .buttonStyle(XPress())
            .accessibilityLabel(chinese ? zh("關閉") : "Close")
        }
    }

    private var showsBackButton: Bool {
        switch step {
        case .signIn, .signUp: false
        case .verify, .forgot, .reset: true
        }
    }

    private func goBackStep() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        switch step {
        case .verify: step = .signUp
        case .forgot, .reset: step = .signIn
        case .signIn, .signUp: dismissSheet()
        }
    }

    @ViewBuilder
    private var sheetSwitch: some View {
        switch step {
        case .signIn:
            switchLink(chinese ? zh("未有帳戶？") : "Don't have an account?", action: chinese ? zh("註冊") : "Sign up") {
                step = .signUp
            }
        case .signUp:
            switchLink(chinese ? zh("已有帳戶？") : "Have an account already?", action: chinese ? zh("登入") : "Sign in") {
                step = .signIn
            }
        default:
            EmptyView()
        }
    }

    // MARK: Copy

    private var title: String {
        switch step {
        case .signIn: chinese ? zh("歡迎回來") : "Welcome back"
        case .signUp: chinese ? zh("建立帳戶") : "Create your account"
        case .verify: chinese ? zh("確認你的電郵") : "Check your email"
        case .forgot: chinese ? zh("重設密碼") : "Reset your password"
        case .reset: chinese ? zh("設定新密碼") : "Set a new password"
        }
    }

    private var subtitle: String {
        switch step {
        case .signIn: chinese ? zh("登入 OpenTrace，繼續你的香港路線。") : "Sign in to pick up your Hong Kong routes."
        case .signUp: chinese ? zh("你的路線和收藏會在所有裝置同步。") : "Your routes and saves follow you to every device."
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
                .frame(maxWidth: .infinity, minHeight: 36, alignment: .trailing)
        case .signUp:
            emailField
            passwordField(text: $password, field: .password, content: .newPassword)
            HStack(spacing: 6) {
                Image(systemName: password.count >= 8 ? "checkmark.circle.fill" : "circle")
                    .font(.caption)
                    .foregroundStyle(password.count >= 8 ? Theme.success : Theme.textSecondary)
                Text(chinese ? zh("密碼至少 8 個字元") : "At least 8 characters")
                    .font(.footnote)
                    .foregroundStyle(password.count >= 8 ? Theme.success : Theme.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: password.count >= 8)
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
        box(label: chinese ? zh("電郵") : "Email", symbol: "envelope", field: .email) {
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
        box(
            label: field == .newPassword ? (chinese ? zh("新密碼") : "New password") : (chinese ? zh("密碼") : "Password"),
            symbol: "lock",
            field: field
        ) {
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

    /// Six visual digit boxes backed by a standard `.oneTimeCode` text field so iOS AutoFill works seamlessly.
    private var codeField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(chinese ? zh("6 位數驗證碼") : "6-digit code")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)

            ZStack {
                TextField("", text: $code)
                    .textContentType(.oneTimeCode)
                    .keyboardType(.numberPad)
                    .focused($focus, equals: .code)
                    .frame(width: 1, height: 1)
                    .opacity(0.01)
                    .onChange(of: code) { _, value in
                        let digits = String(value.filter(\.isNumber).prefix(6))
                        if digits != value { code = digits }
                        if digits.count == 6, case .verify = step { submit() }
                    }

                HStack(spacing: 8) {
                    let chars = Array(code)
                    ForEach(0..<6, id: \.self) { index in
                        let active = focus == .code && index == min(chars.count, 5)
                        let filled = index < chars.count
                        Text(filled ? String(chars[index]) : "")
                            .font(.title3.monospacedDigit().weight(.bold))
                            .foregroundStyle(Theme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 54)
                            .background(
                                active ? Color.white : Color(hex: 0xF4F6F8),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(
                                        active ? Theme.brand : (filled ? Color(hex: 0xCBD5E1) : Color.clear),
                                        lineWidth: active ? 2 : 1
                                    )
                            }
                            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: filled)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { focus = .code }
            }
        }
        .task { focus = .code }
    }

    private func box<Content: View>(label: String, symbol: String, field: Field, @ViewBuilder content: () -> Content) -> some View {
        let isFocused = focus == field
        return VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(isFocused ? Theme.brandText : Theme.textSecondary)

            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(isFocused ? Theme.brand : Theme.textSecondary)
                    .frame(width: 20)

                content()
                    .font(.body)
                    .focused($focus, equals: field)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 52)
            .background(
                isFocused ? Color.white : Color(hex: 0xF4F6F8),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isFocused ? Theme.brand : Color(hex: 0xE6E9EE), lineWidth: isFocused ? 1.8 : 1)
            }
            .shadow(color: isFocused ? Color(hex: 0x1D9BF0).opacity(0.12) : .clear, radius: 8, y: 2)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isFocused)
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
            .padding(.top, 4)
        case .forgot, .reset:
            Button(chinese ? zh("返回登入") : "Back to sign in") { step = .signIn }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.brandText)
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.top, 4)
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
        .padding(.top, 4)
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
                if !reduceMotion {
                    withAnimation(.easeOut(duration: 0.4)) {
                        errorShake += 1
                    }
                }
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
