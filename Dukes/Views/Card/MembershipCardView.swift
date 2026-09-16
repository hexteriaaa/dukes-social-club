//
//  MembershipCardView.swift
//  Dukes
//
//  The member's digital Dukes card: club branding, first name, member number,
//  and a QR code generated from the member number.
//

import SwiftUI

struct MembershipCardView: View {
    @Environment(SessionViewModel.self) private var session

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: DukesTheme.Spacing.lg) {
                    if let profile = session.profile {
                        MembershipCard(profile: profile)
                            .padding(.top, DukesTheme.Spacing.md)
                        Text("Present this card and QR at partner locations.")
                            .font(.dukesCaption())
                            .foregroundStyle(DukesTheme.textTertiary)
                            .multilineTextAlignment(.center)
                    } else {
                        DukesLoadingView()
                            .frame(minHeight: 400)
                    }
                }
                .padding(.horizontal, DukesTheme.Spacing.lg)
                .padding(.bottom, DukesTheme.Spacing.xl)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .dukesBackground()
            .navigationTitle("Membership")
            .toolbarBackground(DukesTheme.background, for: .navigationBar)
        }
    }
}

/// The card artwork itself — reusable and preview-friendly.
struct MembershipCard: View {
    let profile: Profile

    private var qrString: String {
        if let number = profile.memberNumber {
            return String(format: "DUKES:%03d", number)
        }
        return "DUKES:PENDING"
    }

    private var memberSince: String {
        profile.createdAt.formatted(.dateTime.year())
    }

    var body: some View {
        VStack(spacing: DukesTheme.Spacing.lg) {
            // Brand header
            VStack(spacing: DukesTheme.Spacing.xs) {
                Text("DUKES")
                    .font(.dukesWordmark(30))
                    .tracking(3)
                    .foregroundStyle(DukesTheme.gold)
                Text("SOCIAL CLUB")
                    .font(.system(size: 10, weight: .regular, design: .serif))
                    .tracking(5)
                    .foregroundStyle(DukesTheme.textSecondary)
            }

            Rectangle()
                .fill(DukesTheme.gold.opacity(0.4))
                .frame(height: 1)
                .padding(.horizontal, DukesTheme.Spacing.xl)

            // Member identity
            VStack(spacing: DukesTheme.Spacing.xs) {
                Text("MEMBER")
                    .font(.dukesOverline())
                    .tracking(2)
                    .foregroundStyle(DukesTheme.textTertiary)
                Text(profile.firstName.isEmpty ? "Member" : profile.firstName)
                    .font(.system(size: 30, weight: .regular, design: .serif))
                    .foregroundStyle(DukesTheme.textPrimary)
                Text(profile.formattedMemberNumber ?? "Pending")
                    .font(.system(size: 15, weight: .medium, design: .serif))
                    .tracking(2)
                    .foregroundStyle(DukesTheme.gold)
            }

            // QR
            qrPanel

            Text("MEMBER SINCE \(memberSince)")
                .font(.system(size: 10, weight: .semibold))
                .tracking(2)
                .foregroundStyle(DukesTheme.textTertiary)
        }
        .padding(DukesTheme.Spacing.xl)
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(
                colors: [DukesTheme.surfaceElevated, DukesTheme.surface],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(DukesTheme.gold.opacity(0.55), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.35), radius: 20, x: 0, y: 10)
    }

    @ViewBuilder
    private var qrPanel: some View {
        VStack(spacing: DukesTheme.Spacing.sm) {
            if let qr = QRCodeGenerator.image(from: qrString) {
                Image(uiImage: qr)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 168, height: 168)
                    .padding(DukesTheme.Spacing.md)
                    .background(Color(hex: 0xFBFAF5))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(DukesTheme.surface)
                    .frame(width: 200, height: 200)
                    .overlay(
                        Image(systemName: "qrcode")
                            .font(.system(size: 44, weight: .ultraLight))
                            .foregroundStyle(DukesTheme.textTertiary)
                    )
            }
            Text(qrString)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .tracking(1)
                .foregroundStyle(DukesTheme.textTertiary)
        }
        .padding(.vertical, DukesTheme.Spacing.sm)
    }
}

#if DEBUG
#Preview {
    MembershipCardView()
        .environment(SessionViewModel(previewRoute: .approved, profile: .preview))
}
#endif
