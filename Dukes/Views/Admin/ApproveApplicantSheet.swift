//
//  ApproveApplicantSheet.swift
//  Dukes
//
//  Admin: approve a membership request with its terms in one step —
//  membership (pays / free trial until a day / complimentary), the member
//  number (pre-filled with the next free one), and the member-since year —
//  through `approve_applicant` (0018). Server errors, such as a number that's
//  taken, appear inline and the sheet stays open.
//

import SwiftUI

struct ApproveApplicantSheet: View {
    @Environment(\.dismiss) private var dismiss

    let applicant: PendingApplicant
    /// The Stripe price, once loaded, for the "pays" wording.
    let price: MembershipPrice?
    /// Runs the approval; the sheet closes when it returns.
    let onApprove: (_ membership: ApprovalMembership, _ trialEnd: Date?, _ memberNumber: Int?, _ sinceYear: Int?) async throws -> Void

    @State private var membership: ApprovalMembership = .paid
    @State private var trialEnd = TrialEndDefault.suggested
    @State private var numberText = ""
    @State private var sinceText = String(ClubTime.currentYear)
    @State private var isLoadingSuggestion = true
    @State private var isSaving = false
    @State private var errorMessage: String?

    private var name: String {
        applicant.firstName.isEmpty ? "this applicant" : applicant.firstName
    }

    // MARK: Validation

    private var trimmedNumber: String { numberText.trimmingCharacters(in: .whitespaces) }
    private var trimmedSince: String { sinceText.trimmingCharacters(in: .whitespaces) }

    /// Blank = the next free number.
    private var memberNumber: Int? { Int(trimmedNumber) }
    private var numberIsValid: Bool {
        trimmedNumber.isEmpty || memberNumber.map { (1...99_999).contains($0) } == true
    }

    /// Blank = no year set (the account's year shows).
    private var sinceYear: Int? { Int(trimmedSince) }
    private var sinceIsValid: Bool {
        trimmedSince.isEmpty || sinceYear.map { (1900...2100).contains($0) } == true
    }

    private var isValid: Bool {
        numberIsValid && sinceIsValid && (membership != .trial || trialEnd >= ClubTime.tomorrow)
    }

    /// What the chosen membership means, under the segmented control.
    private var membershipDetail: String {
        let priceText = price?.longText
        switch membership {
        case .paid:
            return priceText.map { "\(name.capitalizedFirst) pays \($0) after accepting the guidelines." }
                ?? "\(name.capitalizedFirst) pays for membership after accepting the guidelines."
        case .trial:
            let until = "Free until \(ClubTime.longDate(trialEnd))"
            return priceText.map { "\(until), then \($0)." } ?? "\(until), then paid membership."
        case .comp:
            return "Free membership. \(name.capitalizedFirst) is never charged."
        }
    }

    // MARK: Body

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DukesTheme.Spacing.lg) {
                    header

                    VStack(alignment: .leading, spacing: DukesTheme.Spacing.sm) {
                        Text("Membership").sectionHeaderStyle()
                        DukesSegmentedControl(
                            options: ApprovalMembership.allCases,
                            selection: $membership,
                            label: { $0.label }
                        )
                        Text(membershipDetail)
                            .font(.dukesCaption())
                            .foregroundStyle(DukesTheme.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if membership == .trial {
                        VStack(alignment: .leading, spacing: DukesTheme.Spacing.xs) {
                            Text("Free trial ends").sectionHeaderStyle()
                            DatePicker(
                                "Free trial ends",
                                selection: $trialEnd,
                                in: ClubTime.tomorrow...,
                                displayedComponents: .date
                            )
                            .labelsHidden()
                            .datePickerStyle(.compact)
                            .tint(DukesTheme.accent)
                            .environment(\.timeZone, ClubTime.timeZone)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Text("Access lasts until the start of this day, New York time.")
                                .font(.dukesCaption())
                                .foregroundStyle(DukesTheme.textTertiary)
                        }
                    }

                    VStack(alignment: .leading, spacing: DukesTheme.Spacing.xs) {
                        DukesTextField(title: "Member Number", text: $numberText,
                                       placeholder: isLoadingSuggestion ? "Finding the next number…" : "Next free number",
                                       keyboard: .numberPad)
                        Text(numberIsValid
                             ? numberCaption
                             : "Enter a number from 1 to 99999, or leave it blank for the next free one.")
                            .font(.dukesCaption())
                            .foregroundStyle(numberIsValid ? DukesTheme.textTertiary : DukesTheme.error)
                    }

                    VStack(alignment: .leading, spacing: DukesTheme.Spacing.xs) {
                        DukesTextField(title: "Member Since (Year)", text: $sinceText,
                                       placeholder: "e.g. 2019", keyboard: .numberPad)
                        Text(sinceIsValid
                             ? "Shown on their profile and card."
                             : "Enter a four-digit year between 1900 and 2100.")
                            .font(.dukesCaption())
                            .foregroundStyle(sinceIsValid ? DukesTheme.textTertiary : DukesTheme.error)
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.dukesCaption())
                            .foregroundStyle(DukesTheme.error)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    DukesPrimaryButton(title: "Approve", isLoading: isSaving, isEnabled: isValid) {
                        Task { await approve() }
                    }
                }
                .padding(.horizontal, DukesTheme.Spacing.lg)
                .padding(.vertical, DukesTheme.Spacing.lg)
            }
            .scrollDismissesKeyboard(.interactively)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .dukesBackground()
            .navigationTitle("Approve")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(DukesTheme.background, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(DukesTheme.textSecondary)
                        .disabled(isSaving)
                }
            }
            .task { await loadSuggestedNumber() }
        }
        .interactiveDismissDisabled(isSaving)
    }

    private var header: some View {
        HStack(spacing: DukesTheme.Spacing.md) {
            AvatarView(urlString: applicant.photoURL, fallbackInitial: applicant.firstName, size: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(applicant.firstName.isEmpty ? "New applicant" : applicant.firstName)
                    .font(.dukesHeadline())
                    .foregroundStyle(DukesTheme.textPrimary)
                if let email = applicant.email, !email.isEmpty {
                    Text(email)
                        .font(.dukesCaption())
                        .foregroundStyle(DukesTheme.textTertiary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var numberCaption: String {
        guard let memberNumber else {
            return "Leave blank to give them the next free number."
        }
        return "Shown as \(String(format: "No. %03d", memberNumber)) on their card."
    }

    // MARK: Actions

    /// Pre-fill the next free number (without using it up). If it can't be
    /// read, the field stays blank and the server picks the number.
    private func loadSuggestedNumber() async {
        defer { isLoadingSuggestion = false }
        guard trimmedNumber.isEmpty else { return }
        if let suggested = try? await AdminService.shared.suggestMemberNumber(), trimmedNumber.isEmpty {
            numberText = String(suggested)
        }
    }

    private func approve() async {
        guard isValid else { return }
        errorMessage = nil
        isSaving = true
        defer { isSaving = false }
        let end = membership == .trial ? trialEnd : nil
        do {
            try await onApprove(membership, end, trimmedNumber.isEmpty ? nil : memberNumber,
                                trimmedSince.isEmpty ? nil : sinceYear)
            if let end { TrialEndDefault.remember(end) }
            dismiss()
        } catch {
            errorMessage = friendlyMessage(for: error)
        }
    }
}

private extension String {
    /// "this applicant" → "This applicant"; names are left as typed.
    var capitalizedFirst: String {
        prefix(1).uppercased() + dropFirst()
    }
}

#if DEBUG
#Preview {
    ApproveApplicantSheet(
        applicant: PendingApplicant.preview,
        price: .preview
    ) { _, _, _, _ in }
}
#endif
