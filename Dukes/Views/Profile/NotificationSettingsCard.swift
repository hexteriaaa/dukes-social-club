//
//  NotificationSettingsCard.swift
//  Dukes
//
//  My Profile → Notifications: the member's push switches (the notify_*
//  columns, 0018) — Club news, Replies to my posts, Reminders, and Admin
//  alerts for admins — plus the system permission: a way to turn
//  notifications on if Dukes has never asked, or to Settings if they're off.
//

import SwiftUI
import UIKit

struct NotificationSettingsCard: View {
    @Environment(SessionViewModel.self) private var session
    @Environment(\.openURL) private var openURL

    let profile: Profile

    private let push = PushService.shared

    /// Switch values saved but not yet confirmed by the server (optimistic).
    @State private var pendingValues: [NotificationPreference: Bool] = [:]
    @State private var errorMessage: String?
    @State private var isRequesting = false

    private var preferences: [NotificationPreference] {
        profile.isAdmin ? NotificationPreference.allCases : NotificationPreference.allCases.filter { $0 != .admin }
    }

    var body: some View {
        DukesCard {
            VStack(alignment: .leading, spacing: DukesTheme.Spacing.md) {
                Text("Notifications").sectionHeaderStyle()

                permissionRow

                ForEach(preferences) { preference in
                    Toggle(isOn: binding(for: preference)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(preference.title)
                                .font(.dukesBody())
                                .foregroundStyle(DukesTheme.textPrimary)
                            Text(preference.detail)
                                .font(.dukesCaption())
                                .foregroundStyle(DukesTheme.textTertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .tint(DukesTheme.accent)
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.dukesCaption())
                        .foregroundStyle(DukesTheme.error)
                }
            }
        }
    }

    /// The system permission, when it stands in the way.
    @ViewBuilder
    private var permissionRow: some View {
        if push.isDenied {
            HStack(alignment: .firstTextBaseline, spacing: DukesTheme.Spacing.sm) {
                Label("Notifications are off in Settings", systemImage: "bell.slash")
                    .font(.dukesCaption())
                    .foregroundStyle(DukesTheme.gold)
                Spacer(minLength: DukesTheme.Spacing.sm)
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                        openURL(url)
                    }
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(DukesTheme.accent)
            }
        } else if push.canAsk {
            // Dukes hasn't asked yet (the Home card may have been dismissed);
            // iOS only lists the app in Settings once it has.
            Button {
                Task {
                    isRequesting = true
                    await push.requestAuthorization()
                    isRequesting = false
                }
            } label: {
                HStack(spacing: DukesTheme.Spacing.sm) {
                    if isRequesting {
                        ProgressView().tint(DukesTheme.accent).scaleEffect(0.8)
                    } else {
                        Image(systemName: "bell.badge")
                    }
                    Text("Turn On Notifications")
                    Spacer()
                }
                .font(.dukesBody())
                .foregroundStyle(DukesTheme.accent)
            }
            .buttonStyle(.plain)
            .disabled(isRequesting)
        }
    }

    private func binding(for preference: NotificationPreference) -> Binding<Bool> {
        Binding(
            get: { pendingValues[preference] ?? preference.isOn(in: profile) },
            set: { isOn in
                Task { await save(preference, isOn: isOn) }
            }
        )
    }

    private func save(_ preference: NotificationPreference, isOn: Bool) async {
        pendingValues[preference] = isOn
        errorMessage = nil
        do {
            let updated = try await ProfileService.shared.updateNotificationPreference(
                preference, isOn: isOn, id: profile.id
            )
            session.setProfile(updated)
        } catch {
            errorMessage = friendlyMessage(for: error)
        }
        // Either way the saved profile is now the truth (the switch snaps
        // back on failure).
        if pendingValues[preference] == isOn {
            pendingValues[preference] = nil
        }
    }
}

#if DEBUG
#Preview {
    NotificationSettingsCard(profile: .preview)
        .padding()
        .dukesBackground()
        .environment(SessionViewModel(previewRoute: .approved, profile: .preview))
}
#endif
