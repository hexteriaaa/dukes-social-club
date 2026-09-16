//
//  ReportSheet.swift
//  Dukes
//
//  Reusable sheet for reporting objectionable content. Attach to any content
//  surface (gallery photos now; profiles/messages later).
//

import SwiftUI

struct ReportSheet: View {
    @Environment(\.dismiss) private var dismiss

    let contentType: String
    let contentReference: String?
    var contentLabel: String = "this content"
    let reporterID: UUID?

    enum Reason: String, CaseIterable, Identifiable {
        case inappropriate = "Inappropriate content"
        case harassment = "Harassment or bullying"
        case spam = "Spam or misleading"
        case impersonation = "Impersonation"
        case other = "Other"
        var id: String { rawValue }
    }

    @State private var reason: Reason = .inappropriate
    @State private var details = ""
    @State private var isSubmitting = false
    @State private var submitted = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Group {
                if submitted {
                    confirmation
                } else {
                    form
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .dukesBackground()
            .navigationTitle("Report")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(DukesTheme.background, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(DukesTheme.textSecondary)
                }
            }
        }
    }

    private var form: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DukesTheme.Spacing.lg) {
                Text("Tell us why you're reporting \(contentLabel). Our team reviews every report and removes content that violates our guidelines.")
                    .font(.dukesBody())
                    .foregroundStyle(DukesTheme.textSecondary)

                VStack(alignment: .leading, spacing: DukesTheme.Spacing.sm) {
                    Text("Reason").sectionHeaderStyle()
                    VStack(spacing: 0) {
                        ForEach(Array(Reason.allCases.enumerated()), id: \.element.id) { index, option in
                            Button {
                                reason = option
                            } label: {
                                HStack {
                                    Text(option.rawValue)
                                        .font(.dukesBody())
                                        .foregroundStyle(DukesTheme.textPrimary)
                                    Spacer()
                                    if reason == option {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(DukesTheme.accent)
                                    }
                                }
                                .padding(.vertical, DukesTheme.Spacing.md)
                            }
                            .buttonStyle(.plain)
                            if index < Reason.allCases.count - 1 {
                                Divider().overlay(DukesTheme.hairline)
                            }
                        }
                    }
                    .padding(.horizontal, DukesTheme.Spacing.md)
                    .background(DukesTheme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: DukesTheme.Radius.card, style: .continuous))
                }

                DukesTextField(title: "Details (optional)", text: $details,
                               placeholder: "Anything else we should know", axis: .vertical)

                if let errorMessage {
                    Text(errorMessage)
                        .font(.dukesCaption())
                        .foregroundStyle(DukesTheme.error)
                }

                DukesPrimaryButton(title: "Submit Report", isLoading: isSubmitting,
                                   isEnabled: reporterID != nil) {
                    Task { await submit() }
                }
            }
            .padding(.horizontal, DukesTheme.Spacing.lg)
            .padding(.vertical, DukesTheme.Spacing.lg)
        }
    }

    private var confirmation: some View {
        VStack(spacing: DukesTheme.Spacing.md) {
            Spacer()
            Image(systemName: "checkmark.shield")
                .font(.system(size: 44, weight: .ultraLight))
                .foregroundStyle(DukesTheme.accent)
            Text("Thank you")
                .font(.dukesTitle())
                .foregroundStyle(DukesTheme.textPrimary)
            Text("We've received your report and our team will review it shortly.")
                .font(.dukesBody())
                .multilineTextAlignment(.center)
                .foregroundStyle(DukesTheme.textSecondary)
                .padding(.horizontal, DukesTheme.Spacing.lg)
            Spacer()
            DukesPrimaryButton(title: "Done") { dismiss() }
                .padding(.horizontal, DukesTheme.Spacing.lg)
                .padding(.bottom, DukesTheme.Spacing.lg)
        }
    }

    private func submit() async {
        guard let reporterID else { return }
        errorMessage = nil
        isSubmitting = true
        defer { isSubmitting = false }
        let input = ReportInput(
            reporterId: reporterID,
            contentType: contentType,
            contentReference: contentReference,
            reason: reason.rawValue,
            details: details.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : details
        )
        do {
            try await ReportService.shared.submit(input)
            submitted = true
        } catch {
            errorMessage = friendlyMessage(for: error)
        }
    }
}

#if DEBUG
#Preview {
    ReportSheet(contentType: "gallery_photo", contentReference: "https://example.com/x.jpg",
                contentLabel: "this photo", reporterID: UUID())
}
#endif
