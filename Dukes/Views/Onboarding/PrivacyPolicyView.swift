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
                    Text("Your privacy matters. This explains what Dukes collects, who can see it, and how to remove it.")
                        .font(.dukesBody())
                        .foregroundStyle(DukesTheme.textSecondary)

                    paragraph(
                        "What we collect",
                        "Your email address and password (stored encrypted by our authentication provider). The profile details you choose to add: name, occupation, neighborhood, interests, Instagram, bio, and photo. What you share in the club: feed posts, photos, replies, and likes, and your event RSVPs. Reports you file and members you block. Your membership status. Card details go directly to Stripe and are never stored by Dukes."
                    )
                    paragraph(
                        "Who can see it",
                        "Everything is visible only to approved members inside the app — nothing is public. Your profile shows only the fields you choose. Your posts, photos, replies, and likes are visible to all approved members, except anyone you've blocked or who has blocked you. Club administrators can see member profiles and reports so they can review applications and remove content that breaks the guidelines."
                    )
                    paragraph(
                        "How we use it",
                        "To run the club: confirm your membership, show the member directory and feed, manage events and partner perks, handle billing, and contact you about your membership. We don't use your information for advertising, we don't track you across other apps or websites, and we never sell it."
                    )
                    paragraph(
                        "Who we share it with",
                        "Only the services that make the app work: Supabase (hosting, database, file storage, and sign-in) and Stripe (payments). We may disclose information where the law requires it or to protect members' safety."
                    )
                    paragraph(
                        "Your choices",
                        "Edit or hide profile fields at any time. Delete your own posts and replies. Block any member. Cancel your membership from Manage Membership. Delete your account from My Profile, which permanently removes your profile, photos, posts, replies, likes, and RSVPs; billing records Stripe must keep for tax purposes are retained by Stripe."
                    )
                    paragraph(
                        "Contact",
                        "Questions about your data, or a request for a copy of it: dukessocialclub@gmail.com."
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
