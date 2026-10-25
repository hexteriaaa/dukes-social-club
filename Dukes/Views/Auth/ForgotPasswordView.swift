//
//  ForgotPasswordView.swift
//  Dukes
//
//  Forgot password, from the sign-in screen: (1) enter the email and get a
//  6-digit code; (2) enter the code and a new password twice. Saving signs
//  the member in. Needs the Supabase Reset Password email template to
//  include {{ .Token }}.
//

import SwiftUI

struct ForgotPasswordView: View {
    @Environment(SessionViewModel.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var vm: ForgotPasswordViewModel
    @FocusState private var focus: Field?

    private enum Field { case email, code, newPassword, confirmPassword }

    init(email: String) {
        _vm = State(initialValue: ForgotPasswordViewModel(email: email))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DukesTheme.Spacing.lg) {
                    switch vm.step {
                    case .email:
                        emailStep
                    case .code:
                        codeStep
                    }
                }
                .padding(.horizontal, DukesTheme.Spacing.lg)
                .padding(.vertical, DukesTheme.Spacing.lg)
            }
            .scrollDismissesKeyboard(.interactively)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .dukesBackground()
            .navigationTitle("Reset Password")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(DukesTheme.background, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(DukesTheme.textSecondary)
                        .disabled(vm.isWorking)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: vm.step)
        }
        .interactiveDismissDisabled(vm.isWorking)
    }

    // MARK: Step 1 — email

    private var emailStep: some View {
        VStack(alignment: .leading, spacing: DukesTheme.Spacing.lg) {
            Text("Enter the email you use for Dukes. We'll send you a 6-digit code to reset your password.")
                .font(.dukesBody())
                .foregroundStyle(DukesTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            DukesTextField(
                title: "Email",
                text: $vm.email,
                placeholder: "you@example.com",
                keyboard: .emailAddress,
                autocap: .never
            )
            .textContentType(.emailAddress)
            .focused($focus, equals: .email)
            .onSubmit { Task { await vm.sendCode(using: session) } }

            messages

            DukesPrimaryButton(title: "Send Code", isLoading: vm.isWorking, isEnabled: vm.emailIsValid) {
                focus = nil
                Task { await vm.sendCode(using: session) }
            }
        }
    }

    // MARK: Step 2 — code and new password

    private var codeStep: some View {
        VStack(alignment: .leading, spacing: DukesTheme.Spacing.lg) {
            Text("If \(vm.cleanEmail) has a Dukes account, we've emailed it a 6-digit code. Enter it below with your new password.")
                .font(.dukesBody())
                .foregroundStyle(DukesTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: DukesTheme.Spacing.md) {
                DukesTextField(title: "Code", text: $vm.code, placeholder: "123456", keyboard: .numberPad)
                    .textContentType(.oneTimeCode)
                    .focused($focus, equals: .code)

                DukesTextField(title: "New Password", text: $vm.newPassword,
                               placeholder: "At least 6 characters", isSecure: true)
                    .textContentType(.newPassword)
                    .focused($focus, equals: .newPassword)

                DukesTextField(title: "Confirm New Password", text: $vm.confirmPassword,
                               placeholder: "Type it again", isSecure: true)
                    .textContentType(.newPassword)
                    .focused($focus, equals: .confirmPassword)

                if !vm.confirmPassword.isEmpty, !vm.passwordsMatch {
                    Text("The passwords don't match.")
                        .font(.dukesCaption())
                        .foregroundStyle(DukesTheme.error)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            messages

            DukesPrimaryButton(title: "Reset Password", isLoading: vm.isWorking, isEnabled: vm.canReset) {
                focus = nil
                Task {
                    // On success the session routes into the app, which
                    // closes this sheet along with the sign-in screen.
                    if await vm.resetPassword(using: session) { dismiss() }
                }
            }

            HStack {
                Button("Use a different email") {
                    focus = nil
                    Task { await vm.changeEmail(using: session) }
                }
                Spacer()
                Button("Send a new code") {
                    Task { await vm.resendCode(using: session) }
                }
            }
            .font(.dukesCaption())
            .foregroundStyle(DukesTheme.textSecondary)
            .disabled(vm.isWorking)
        }
    }

    @ViewBuilder
    private var messages: some View {
        if let error = vm.errorMessage {
            Text(error)
                .font(.dukesCaption())
                .foregroundStyle(DukesTheme.error)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        if let info = vm.infoMessage {
            Text(info)
                .font(.dukesCaption())
                .foregroundStyle(DukesTheme.accent)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

#if DEBUG
#Preview {
    ForgotPasswordView(email: "you@example.com")
        .environment(SessionViewModel(previewRoute: .signedOut))
}
#endif
