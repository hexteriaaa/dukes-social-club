//
//  AuthView.swift
//  Dukes
//
//  Email + password sign in / sign up, and Forgot password (a 6-digit code
//  by email) from sign-in.
//

import SwiftUI

struct AuthView: View {
    @Environment(SessionViewModel.self) private var session
    @State private var vm = AuthViewModel()
    @State private var showForgotPassword = false
    @FocusState private var focus: Field?

    private enum Field { case firstName, email, password }

    var body: some View {
        ScrollView {
            VStack(spacing: DukesTheme.Spacing.xl) {
                header

                VStack(spacing: DukesTheme.Spacing.md) {
                    if vm.mode == .signUp {
                        DukesTextField(
                            title: "First Name",
                            text: $vm.firstName,
                            placeholder: "Alexander",
                            autocap: .words
                        )
                        .focused($focus, equals: .firstName)
                    }

                    DukesTextField(
                        title: "Email",
                        text: $vm.email,
                        placeholder: "you@example.com",
                        keyboard: .emailAddress,
                        autocap: .never
                    )
                    .focused($focus, equals: .email)

                    DukesTextField(
                        title: "Password",
                        text: $vm.password,
                        placeholder: vm.mode == .signUp ? "At least 6 characters" : "••••••••",
                        isSecure: true
                    )
                    .focused($focus, equals: .password)

                    if vm.mode == .signIn {
                        Button {
                            focus = nil
                            showForgotPassword = true
                        } label: {
                            Text("Forgot password?")
                                .font(.dukesCaption())
                                .foregroundStyle(DukesTheme.textSecondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    }

                    if vm.mode == .signUp {
                        Text("Dukes Social Club is for members 21 and over.")
                            .font(.dukesCaption())
                            .foregroundStyle(DukesTheme.textTertiary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                if let error = vm.errorMessage {
                    Text(error)
                        .font(.dukesCaption())
                        .foregroundStyle(DukesTheme.error)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .transition(.opacity)
                }

                if let info = vm.infoMessage {
                    Text(info)
                        .font(.dukesCaption())
                        .foregroundStyle(DukesTheme.accent)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .transition(.opacity)
                }

                VStack(spacing: DukesTheme.Spacing.md) {
                    DukesPrimaryButton(
                        title: vm.mode.actionTitle,
                        isLoading: vm.isSubmitting,
                        isEnabled: vm.isValid
                    ) {
                        focus = nil
                        Task { await vm.submit(using: session) }
                    }

                    Button {
                        withAnimation { vm.toggleMode() }
                    } label: {
                        Text(vm.mode.togglePrompt)
                            .font(.dukesCaption())
                            .foregroundStyle(DukesTheme.textSecondary)
                    }
                }

                if vm.mode == .signUp {
                    Text("Membership is reviewed by the club. You'll gain access once approved.")
                        .font(.dukesCaption())
                        .multilineTextAlignment(.center)
                        .foregroundStyle(DukesTheme.textTertiary)
                        .padding(.top, DukesTheme.Spacing.sm)
                }
            }
            .padding(.horizontal, DukesTheme.Spacing.lg)
            .padding(.top, DukesTheme.Spacing.xxl)
            .padding(.bottom, DukesTheme.Spacing.xl)
        }
        .scrollDismissesKeyboard(.interactively)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dukesBackground()
        .animation(.easeInOut(duration: 0.2), value: vm.mode)
        .sheet(isPresented: $showForgotPassword, onDismiss: {
            // Closed after the code was accepted but before a new password
            // was saved: sign that half-finished session out again.
            Task { await session.cancelPasswordReset() }
        }) {
            ForgotPasswordView(email: vm.email)
                .environment(session)
        }
    }

    private var header: some View {
        VStack(spacing: DukesTheme.Spacing.md) {
            DukesWordmark(size: 42)
            Text("Curated experiences for New York’s finest.")
                .font(.dukesSerifItalic(16))
                .multilineTextAlignment(.center)
                .foregroundStyle(DukesTheme.textSecondary)
            Text(vm.mode == .signIn ? "Welcome back" : "Request access")
                .sectionHeaderStyle()
                .padding(.top, DukesTheme.Spacing.xs)
        }
        .padding(.bottom, DukesTheme.Spacing.sm)
    }
}

#if DEBUG
#Preview {
    AuthView()
        .environment(SessionViewModel(previewRoute: .signedOut))
}
#endif
