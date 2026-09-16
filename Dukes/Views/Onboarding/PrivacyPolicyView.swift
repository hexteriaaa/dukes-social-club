//
//  PrivacyPolicyView.swift
//  Dukes
//
//  The privacy policy, shown as a sheet (linked from the guidelines screen and
//  reusable elsewhere).
//

import SwiftUI

struct PrivacyPolicyView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DukesTheme.Spacing.lg) {
                    Text("Your privacy matters. This explains what Dukes collects and how it's used.")
                        .font(.dukesBody())
                        .foregroundStyle(DukesTheme.textSecondary)

                    paragraph(
                        "What we collect",
                        "Your email address, the profile details you choose to provide (name, occupation, neighborhood, interests, Instagram, bio, and photo), and your event RSVPs."
                    )
                    paragraph(
                        "How we use it",
                        "To operate the club — to show you in the member directory according to your visibility settings, to manage events and partner perks, and to communicate about your membership."
                    )
                    paragraph(
                        "Storage & sharing",
                        "Your data is stored securely and protected so only you and, where appropriate, club administrators can access it. We do not sell your personal information. Your profile is visible only to approved members, and only the fields you choose to show."
                    )
                    paragraph(
                        "Your choices",
                        "You can edit or hide profile fields at any time, and permanently delete your account and data from your profile. Questions? Contact dukessocialclub@gmail.com."
                    )
                }
                .padding(.horizontal, DukesTheme.Spacing.lg)
                .padding(.vertical, DukesTheme.Spacing.lg)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .dukesBackground()
            .navigationTitle("Privacy Policy")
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

    private func paragraph(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: DukesTheme.Spacing.xs) {
            Text(title)
                .font(.dukesHeadline())
                .foregroundStyle(DukesTheme.textPrimary)
            Text(body)
                .font(.dukesBody())
                .foregroundStyle(DukesTheme.textSecondary)
        }
    }
}

#if DEBUG
#Preview {
    PrivacyPolicyView()
}
#endif
