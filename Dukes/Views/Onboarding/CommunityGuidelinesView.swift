//
//  CommunityGuidelinesView.swift
//  Dukes
//
//  Post-approval onboarding step 1: the member must read and accept the
//  community guidelines before continuing.
//

import SwiftUI

struct CommunityGuidelinesView: View {
    @Environment(SessionViewModel.self) private var session

    @State private var isSubmitting = false
    @State private var isSigningOut = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: DukesTheme.Spacing.lg) {
                    header
                    CommunityGuidelinesContent()
                }
                .padding(.horizontal, DukesTheme.Spacing.lg)
                .padding(.top, DukesTheme.Spacing.xl)
                .padding(.bottom, DukesTheme.Spacing.lg)
            }

            footer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dukesBackground()
    }

    private var header: some View {
        VStack(spacing: DukesTheme.Spacing.md) {
            DukesWordmark(size: 34)
            Text("Community Guidelines")
                .font(.dukesTitle())
                .foregroundStyle(DukesTheme.textPrimary)
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, DukesTheme.Spacing.sm)
    }

    private var footer: some View {
        VStack(spacing: DukesTheme.Spacing.sm) {
            if let errorMessage {
                Text(errorMessage)
                    .font(.dukesCaption())
                    .foregroundStyle(DukesTheme.error)
            }
            Text("By continuing, you agree to the Community Guidelines and Privacy Policy.")
                .font(.system(size: 11))
                .multilineTextAlignment(.center)
                .foregroundStyle(DukesTheme.textTertiary)
            DukesPrimaryButton(title: "I Agree & Continue", isLoading: isSubmitting) {
                Task { await accept() }
            }
            Button {
                Task {
                    isSigningOut = true
                    try? await session.signOut()
                    isSigningOut = false
                }
            } label: {
                Text("Sign Out")
                    .font(.dukesCaption())
                    .foregroundStyle(DukesTheme.textSecondary)
            }
            .disabled(isSigningOut)
            DeleteAccountButton()
        }
        .padding(.horizontal, DukesTheme.Spacing.lg)
        .padding(.top, DukesTheme.Spacing.md)
        .padding(.bottom, DukesTheme.Spacing.lg)
        .frame(maxWidth: .infinity)
        .background(
            DukesTheme.background
                .overlay(Rectangle().fill(DukesTheme.hairline).frame(height: 1), alignment: .top)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    private func accept() async {
        errorMessage = nil
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            try await session.acceptGuidelines()
        } catch {
            errorMessage = friendlyMessage(for: error)
        }
    }
}

// MARK: - Shared content

/// The guidelines themselves, shared by the onboarding screen and the
/// read-only sheet in My Profile, so members can reread what they agreed to.
struct CommunityGuidelinesContent: View {
    @State private var showPrivacy = false

    private struct Guideline: Identifiable {
        let id = UUID()
        let title: String
        let detail: String
    }

    private let guidelines: [Guideline] = [
        .init(title: "Respect the Community",
              detail: "Treat every member, guest, partner, and venue staff with respect."),
        .init(title: "Create Meaningful Connections",
              detail: "Dukes is about meeting people, sharing ideas, and building relationships — not collecting contacts."),
        .init(title: "Represent Dukes Well",
              detail: "Members are ambassadors of the community at every event and partner location."),
        .init(title: "Respect Personal Boundaries",
              detail: "Be thoughtful and kind in all interactions with fellow members and guests."),
        .init(title: "Keep the Experience Authentic",
              detail: "Dukes is built on trust. Avoid behavior that disrupts the welcoming environment we're building together."),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: DukesTheme.Spacing.lg) {
            Text("Dukes exists to bring together people who value genuine connection, good conversation, and the energy that makes New York unique.")
                .font(.dukesBody())
                .foregroundStyle(DukesTheme.textSecondary)

            Text("As a member of Dukes, we ask that you:")
                .font(.dukesSerifItalic(17))
                .foregroundStyle(DukesTheme.textPrimary)

            VStack(spacing: 0) {
                ForEach(Array(guidelines.enumerated()), id: \.element.id) { index, item in
                    guidelineRow(index: index + 1, item: item)
                    if index < guidelines.count - 1 {
                        Divider().overlay(DukesTheme.hairline)
                    }
                }
            }
            .padding(.vertical, DukesTheme.Spacing.xs)

            Text("Membership is a privilege. Dukes reserves the right to remove any member who consistently violates the values of this community.")
                .font(.dukesCaption())
                .foregroundStyle(DukesTheme.textTertiary)
                .padding(.top, DukesTheme.Spacing.sm)

            // Zero-tolerance clause (required for user-generated-content apps).
            Text("Dukes has zero tolerance for objectionable content or abusive behavior. Content or members that violate these guidelines will be removed. You can report anything that concerns you and block any member from within the app, and we review every report.")
                .font(.dukesCaption())
                .foregroundStyle(DukesTheme.textTertiary)

            Divider().overlay(DukesTheme.hairline)
                .padding(.vertical, DukesTheme.Spacing.xs)

            Button {
                showPrivacy = true
            } label: {
                HStack(spacing: DukesTheme.Spacing.sm) {
                    Image(systemName: "lock.shield")
                    Text("View Privacy Policy")
                        .font(.dukesBody())
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DukesTheme.textTertiary)
                }
                .foregroundStyle(DukesTheme.accent)
            }
        }
        .sheet(isPresented: $showPrivacy) {
            PrivacyPolicyView()
        }
    }

    private func guidelineRow(index: Int, item: Guideline) -> some View {
        HStack(alignment: .top, spacing: DukesTheme.Spacing.md) {
            Text(String(format: "%02d", index))
                .font(.system(size: 14, weight: .regular, design: .serif))
                .foregroundStyle(DukesTheme.gold)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: DukesTheme.Spacing.xs) {
                Text(item.title)
                    .font(.dukesHeadline())
                    .foregroundStyle(DukesTheme.textPrimary)
                Text(item.detail)
                    .font(.dukesBody())
                    .foregroundStyle(DukesTheme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, DukesTheme.Spacing.md)
    }
}

// MARK: - Read-only sheet

/// The guidelines on their own, for members who have already accepted them.
struct CommunityGuidelinesSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                CommunityGuidelinesContent()
                    .padding(.horizontal, DukesTheme.Spacing.lg)
                    .padding(.vertical, DukesTheme.Spacing.lg)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .dukesBackground()
            .navigationTitle("Community Guidelines")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(DukesTheme.background, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(DukesTheme.accent)
                }
            }
        }
    }
}

#if DEBUG
#Preview {
    CommunityGuidelinesView()
        .environment(SessionViewModel(previewRoute: .guidelines, profile: .preview))
}
#endif
