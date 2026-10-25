//
//  HomeNotices.swift
//  Dukes
//
//  The dismissible cards at the top of Home: the free-trial reminder in the
//  trial's last 7 days, and the soft prompt to turn on notifications (shown
//  only while iOS hasn't asked yet; the system prompt appears only after the
//  member taps Turn On).
//

import SwiftUI

/// "Your free trial ends in 5 days". Dismissed for the rest of the day.
struct TrialEndingBanner: View {
    /// New York calendar days until the trial's end day (0 = today).
    let daysLeft: Int
    /// "$15 / month", once the price has loaded.
    let price: String?
    let onDismiss: () -> Void

    private var title: String {
        switch daysLeft {
        case 0: return "Your free trial ends today"
        case 1: return "Your free trial ends tomorrow"
        default: return "Your free trial ends in \(daysLeft) days"
        }
    }

    var body: some View {
        NoticeCard(systemImage: "clock", tint: DukesTheme.gold, onDismiss: onDismiss) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(DukesTheme.textPrimary)
            Text(price.map { "After that, membership is \($0). We'll ask for it then." }
                 ?? "After that, we'll ask you to add your membership.")
                .font(.dukesCaption())
                .foregroundStyle(DukesTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// "Turn on notifications for new events and replies".
struct PushPromptCard: View {
    let onEnable: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        NoticeCard(systemImage: "bell.badge", tint: DukesTheme.accent, onDismiss: onDismiss) {
            Text("Turn on notifications for new events and replies")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(DukesTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text("You choose what to get in My Profile → Notifications.")
                .font(.dukesCaption())
                .foregroundStyle(DukesTheme.textSecondary)
            Button(action: onEnable) {
                Text("Turn On")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(DukesTheme.background)
                    .padding(.horizontal, DukesTheme.Spacing.md)
                    .padding(.vertical, 7)
                    .background(DukesTheme.accent)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, DukesTheme.Spacing.xs)
        }
    }
}

/// A card with an icon, content, and a close button.
private struct NoticeCard<Content: View>: View {
    let systemImage: String
    let tint: Color
    let onDismiss: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        DukesCard {
            HStack(alignment: .top, spacing: DukesTheme.Spacing.md) {
                Image(systemName: systemImage)
                    .font(.system(size: 18, weight: .regular))
                    .foregroundStyle(tint)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: DukesTheme.Spacing.xs) {
                    content()
                }
                Spacer(minLength: 0)
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DukesTheme.textTertiary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss")
            }
        }
    }
}

#if DEBUG
#Preview {
    VStack(spacing: DukesTheme.Spacing.md) {
        TrialEndingBanner(daysLeft: 5, price: "$15 / month") {}
        PushPromptCard(onEnable: {}, onDismiss: {})
    }
    .padding()
    .frame(maxHeight: .infinity)
    .dukesBackground()
}
#endif
