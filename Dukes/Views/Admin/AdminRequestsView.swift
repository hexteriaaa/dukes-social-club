//
//  AdminRequestsView.swift
//  Dukes
//
//  Admin-only screen listing pending membership requests with approve / deny.
//

import SwiftUI

struct AdminRequestsView: View {
    @State private var vm = AdminViewModel()
    private let priceService = MembershipPriceService.shared

    var body: some View {
        ScrollView {
            VStack(spacing: DukesTheme.Spacing.md) {
                switch vm.state {
                case .idle, .loading:
                    DukesLoadingView()
                        .frame(minHeight: 300)
                case .failed(let message):
                    DukesErrorView(message: message) {
                        Task { await vm.load() }
                    }
                    .frame(minHeight: 300)
                case .loaded:
                    if vm.pending.isEmpty {
                        DukesEmptyView(
                            systemImage: "checkmark.seal",
                            message: "No pending requests.\nYou're all caught up."
                        )
                        .padding(.top, DukesTheme.Spacing.xxl)
                    } else {
                        if let error = vm.errorMessage {
                            Text(error)
                                .font(.dukesCaption())
                                .foregroundStyle(DukesTheme.error)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        ForEach(vm.pending) { applicant in
                            PendingRequestCard(
                                applicant: applicant,
                                price: priceService.price,
                                isProcessing: vm.processing.contains(applicant.id),
                                onApprove: { comped, trialDays in
                                    Task { await vm.approve(applicant, comped: comped, trialDays: trialDays) }
                                },
                                onDeny: { Task { await vm.deny(applicant) } }
                            )
                        }
                    }
                }
            }
            .padding(.horizontal, DukesTheme.Spacing.lg)
            .padding(.vertical, DukesTheme.Spacing.md)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dukesBackground()
        .navigationTitle("Pending Requests")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(DukesTheme.background, for: .navigationBar)
        .refreshable { await vm.load() }
        .task { await vm.load() }
        // For the "pays …" label (cached for the session).
        .task { await priceService.load() }
    }
}

private struct PendingRequestCard: View {
    let applicant: PendingApplicant
    /// The Stripe price, once loaded; the menu falls back to plain wording.
    let price: MembershipPrice?
    let isProcessing: Bool
    let onApprove: (_ comped: Bool, _ trialDays: Int?) -> Void
    let onDeny: () -> Void

    var body: some View {
        DukesCard {
            VStack(alignment: .leading, spacing: DukesTheme.Spacing.md) {
                HStack(spacing: DukesTheme.Spacing.md) {
                    AvatarView(urlString: applicant.photoURL, fallbackInitial: applicant.firstName, size: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(applicant.firstName.isEmpty ? "New applicant" : applicant.firstName)
                            .font(.dukesHeadline())
                            .foregroundStyle(DukesTheme.textPrimary)
                        Text("Requested \(applicant.createdAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.dukesCaption())
                            .foregroundStyle(DukesTheme.textTertiary)
                    }
                    Spacer()
                }

                Divider().overlay(DukesTheme.hairline)

                VStack(alignment: .leading, spacing: DukesTheme.Spacing.sm) {
                    infoRow("envelope", "Email", applicant.email)
                    infoRow("briefcase", "Occupation", applicant.occupation)
                    infoRow("mappin.and.ellipse", "Neighborhood", applicant.neighborhood)
                    infoRow("camera", "Instagram", applicant.instagram.map { "@\($0)" })
                    infoRow("heart", "Interests",
                            applicant.interests.isEmpty ? nil : applicant.interests.joined(separator: ", "))
                    infoRow("text.quote", "Bio", applicant.bio, multiline: true)
                }

                if isProcessing {
                    HStack {
                        Spacer()
                        ProgressView().tint(DukesTheme.accent)
                        Spacer()
                    }
                    .frame(height: 44)
                } else {
                    HStack(spacing: DukesTheme.Spacing.md) {
                        Button(action: onDeny) {
                            Text("Deny")
                                .font(.system(size: 15, weight: .medium))
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .foregroundStyle(DukesTheme.error)
                                .overlay(
                                    RoundedRectangle(cornerRadius: DukesTheme.Radius.control, style: .continuous)
                                        .strokeBorder(DukesTheme.error.opacity(0.5), lineWidth: 1)
                                )
                        }
                        Menu {
                            Button {
                                onApprove(false, nil)
                            } label: {
                                Label(
                                    price.map { "Approve — pays \($0.shortText)" } ?? "Approve — paid membership",
                                    systemImage: "creditcard"
                                )
                            }
                            Button {
                                onApprove(true, nil)
                            } label: {
                                Label("Approve — complimentary, never charged", systemImage: "gift")
                            }
                            Menu {
                                ForEach([7, 14, 30, 60, 90], id: \.self) { days in
                                    Button("\(days) days free") { onApprove(false, days) }
                                }
                            } label: {
                                Label("Approve — with a free trial", systemImage: "clock")
                            }
                        } label: {
                            HStack(spacing: DukesTheme.Spacing.xs) {
                                Text("Approve")
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            .font(.system(size: 15, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(DukesTheme.accent)
                            .foregroundStyle(DukesTheme.background)
                            .clipShape(RoundedRectangle(cornerRadius: DukesTheme.Radius.control, style: .continuous))
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func infoRow(_ icon: String, _ label: String, _ value: String?, multiline: Bool = false) -> some View {
        if let value, !value.isEmpty {
            HStack(alignment: .top, spacing: DukesTheme.Spacing.sm) {
                Image(systemName: icon)
                    .font(.system(size: 12))
                    .foregroundStyle(DukesTheme.textTertiary)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(label.uppercased())
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(DukesTheme.textTertiary)
                    Text(value)
                        .font(.dukesCaption())
                        .foregroundStyle(DukesTheme.textSecondary)
                        .lineLimit(multiline ? 5 : 2)
                        .textSelection(.enabled)
                }
                Spacer(minLength: 0)
            }
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        AdminRequestsView()
    }
    .environment(SessionViewModel(previewRoute: .approved, profile: .preview))
}
#endif
