//
//  DeleteAccountButton.swift
//  Dukes
//
//  The Delete Account control: a quiet text button, its confirmation dialog,
//  and an inline error. Apple Guideline 5.1.1(v) requires every signed-in
//  account to be able to delete itself from wherever it lands, so this sits
//  on My Profile and on every gate before the club (pending, guidelines,
//  payment).
//

import SwiftUI

struct DeleteAccountButton: View {
    @Environment(SessionViewModel.self) private var session
    @State private var showConfirm = false
    @State private var isDeleting = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: DukesTheme.Spacing.sm) {
            if let errorMessage {
                Text(errorMessage)
                    .font(.dukesCaption())
                    .multilineTextAlignment(.center)
                    .foregroundStyle(DukesTheme.error)
            }

            Button {
                showConfirm = true
            } label: {
                Text(isDeleting ? "Deleting…" : "Delete Account")
                    .font(.dukesCaption())
                    .foregroundStyle(DukesTheme.textTertiary)
            }
            .disabled(isDeleting)
        }
        .confirmationDialog(
            "Delete your account?",
            isPresented: $showConfirm,
            titleVisibility: .visible
        ) {
            Button("Delete Account", role: .destructive) {
                Task { await deleteAccount() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if session.profile?.hasLiveSubscription == true {
                Text("This permanently deletes your account, profile, and data, and cancels your subscription so you won't be charged again. This can't be undone.")
            } else {
                Text("This permanently deletes your account, profile, and data. This can't be undone.")
            }
        }
    }

    private func deleteAccount() async {
        errorMessage = nil
        isDeleting = true
        defer { isDeleting = false }
        do {
            // Deletes server-side, then signs out (routes to sign-in). A
            // refusal — e.g. the club's only admin — shows its own sentence.
            try await session.deleteAccount()
        } catch {
            errorMessage = friendlyMessage(for: error)
        }
    }
}

#if DEBUG
#Preview {
    DeleteAccountButton()
        .padding()
        .dukesBackground()
        .environment(SessionViewModel(previewRoute: .payment, profile: .preview))
}
#endif
