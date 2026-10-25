//
//  MemberEditSheets.swift
//  Dukes
//
//  Small admin sheets for changing a member: their number, their
//  member-since year, and their free-trial end date. The trial sheet works
//  for one member (Member detail → Edit Free Trial) or many at once (Admin
//  Panel → Members → Select). Server errors (e.g. "No. 012 already belongs
//  to Sam.") appear inline, and the sheet stays open to fix them.
//

import SwiftUI

// MARK: - Member number

struct MemberNumberSheet: View {
    @Environment(\.dismiss) private var dismiss

    let memberName: String
    let onSave: (Int) async throws -> Void

    @State private var numberText: String
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(memberName: String, currentNumber: Int?, onSave: @escaping (Int) async throws -> Void) {
        self.memberName = memberName
        self.onSave = onSave
        _numberText = State(initialValue: currentNumber.map(String.init) ?? "")
    }

    private var number: Int? { Int(numberText.trimmingCharacters(in: .whitespaces)) }
    private var isValid: Bool { number.map { (1...99_999).contains($0) } ?? false }

    var body: some View {
        EditSheetScaffold(
            title: "Member Number",
            isSaving: isSaving,
            isValid: isValid,
            errorMessage: errorMessage,
            save: { Task { await save() } }
        ) {
            DukesTextField(title: "Member Number", text: $numberText,
                           placeholder: "e.g. 12", keyboard: .numberPad)
            Text(isValid
                 ? "\(memberName) will show as \(String(format: "No. %03d", number ?? 0)) on their card and profile."
                 : "A number from 1 to 99999 that no other member has.")
                .font(.dukesCaption())
                .foregroundStyle(DukesTheme.textTertiary)
        }
        .interactiveDismissDisabled(isSaving)
    }

    private func save() async {
        guard let number, isValid else { return }
        errorMessage = nil
        isSaving = true
        defer { isSaving = false }
        do {
            try await onSave(number)
            dismiss()
        } catch {
            errorMessage = friendlyMessage(for: error)
        }
    }
}

// MARK: - Member since

struct MemberSinceSheet: View {
    @Environment(\.dismiss) private var dismiss

    let memberName: String
    let onSave: (Int?) async throws -> Void

    @State private var yearText: String
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(memberName: String, currentYear: Int?, onSave: @escaping (Int?) async throws -> Void) {
        self.memberName = memberName
        self.onSave = onSave
        _yearText = State(initialValue: currentYear.map(String.init) ?? "")
    }

    private var trimmed: String { yearText.trimmingCharacters(in: .whitespaces) }

    /// Blank is allowed: it clears the year (the account's year shows).
    private var isValid: Bool {
        if trimmed.isEmpty { return true }
        guard let year = Int(trimmed) else { return false }
        return (1900...2100).contains(year)
    }

    var body: some View {
        EditSheetScaffold(
            title: "Member Since",
            isSaving: isSaving,
            isValid: isValid,
            errorMessage: errorMessage,
            save: { Task { await save() } }
        ) {
            DukesTextField(title: "Member Since (Year)", text: $yearText,
                           placeholder: "e.g. 2019", keyboard: .numberPad)
            Text(isValid
                 ? "Shown on \(memberName)'s profile and card. Leave blank to use the year their account was created."
                 : "Enter a four-digit year between 1900 and 2100.")
                .font(.dukesCaption())
                .foregroundStyle(isValid ? DukesTheme.textTertiary : DukesTheme.error)
        }
        .interactiveDismissDisabled(isSaving)
    }

    private func save() async {
        guard isValid else { return }
        errorMessage = nil
        isSaving = true
        defer { isSaving = false }
        do {
            try await onSave(trimmed.isEmpty ? nil : Int(trimmed))
            dismiss()
        } catch {
            errorMessage = friendlyMessage(for: error)
        }
    }
}

// MARK: - Free trial end

/// Pick the day a free trial ends — a New York calendar day after today;
/// access lasts until the start of that day — or end it now. Both actions
/// confirm first.
struct TrialEndSheet: View {
    @Environment(\.dismiss) private var dismiss

    /// Who the change applies to, as the confirmations say it: "Sam" or
    /// "12 members".
    let subject: String
    /// Offer to end the trial(s) now.
    let canEndTrial: Bool
    /// Saves the new end day, or ends the trial(s) now when nil.
    let onSave: (Date?) async throws -> Void

    @State private var date: Date
    @State private var confirmingSave = false
    @State private var confirmingEnd = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(
        subject: String,
        currentEnd: Date? = nil,
        canEndTrial: Bool,
        onSave: @escaping (Date?) async throws -> Void
    ) {
        self.subject = subject
        self.canEndTrial = canEndTrial
        self.onSave = onSave
        // An existing future end date, else the last date used on this
        // phone, else Jan 1 of next year.
        let tomorrow = ClubTime.tomorrow
        let start = currentEnd.flatMap { $0 >= tomorrow ? $0 : nil } ?? TrialEndDefault.suggested
        _date = State(initialValue: start)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DukesTheme.Spacing.lg) {
                    Text("Free access lasts until the start of the day you pick (New York time). After that, anyone who isn't paying or complimentary is asked to pay.")
                        .font(.dukesCaption())
                        .foregroundStyle(DukesTheme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)

                    DukesCard {
                        VStack(alignment: .leading, spacing: DukesTheme.Spacing.sm) {
                            Text("Free trial ends").sectionHeaderStyle()
                            DatePicker(
                                "Free trial ends",
                                selection: $date,
                                in: ClubTime.tomorrow...,
                                displayedComponents: .date
                            )
                            .datePickerStyle(.graphical)
                            .tint(DukesTheme.accent)
                            .environment(\.timeZone, ClubTime.timeZone)
                        }
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.dukesCaption())
                            .foregroundStyle(DukesTheme.error)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    DukesPrimaryButton(title: "Set Trial End · \(ClubTime.shortDate(date))", isLoading: isSaving) {
                        confirmingSave = true
                    }

                    if canEndTrial {
                        Button(role: .destructive) {
                            confirmingEnd = true
                        } label: {
                            Text("End Trial Now")
                                .font(.dukesBody())
                                .foregroundStyle(DukesTheme.error)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, DukesTheme.Spacing.sm)
                        }
                        .disabled(isSaving)
                    }
                }
                .padding(.horizontal, DukesTheme.Spacing.lg)
                .padding(.vertical, DukesTheme.Spacing.lg)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .dukesBackground()
            .navigationTitle("Free Trial")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(DukesTheme.background, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(DukesTheme.textSecondary)
                        .disabled(isSaving)
                }
            }
            .confirmationDialog(
                "Set the free trial end date to \(ClubTime.longDate(date)) for \(subject)?",
                isPresented: $confirmingSave,
                titleVisibility: .visible
            ) {
                Button("Set Trial End") { Task { await apply(date) } }
                Button("Cancel", role: .cancel) {}
            }
            .confirmationDialog(
                "End the free trial now for \(subject)?",
                isPresented: $confirmingEnd,
                titleVisibility: .visible
            ) {
                Button("End Trial Now", role: .destructive) { Task { await apply(nil) } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Unless they're paying or complimentary, they'll be asked to pay the next time they open Dukes.")
            }
        }
        .interactiveDismissDisabled(isSaving)
    }

    private func apply(_ end: Date?) async {
        errorMessage = nil
        isSaving = true
        defer { isSaving = false }
        do {
            try await onSave(end)
            if let end { TrialEndDefault.remember(end) }
            dismiss()
        } catch {
            errorMessage = friendlyMessage(for: error)
        }
    }
}

// MARK: - Scaffold

/// The shared frame of the small edit sheets: fields, inline error, Save.
private struct EditSheetScaffold<Fields: View>: View {
    @Environment(\.dismiss) private var dismiss

    let title: String
    let isSaving: Bool
    let isValid: Bool
    let errorMessage: String?
    let save: () -> Void
    @ViewBuilder let fields: () -> Fields

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DukesTheme.Spacing.md) {
                    fields()

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.dukesCaption())
                            .foregroundStyle(DukesTheme.error)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    DukesPrimaryButton(title: "Save", isLoading: isSaving, isEnabled: isValid, action: save)
                        .padding(.top, DukesTheme.Spacing.sm)
                }
                .padding(.horizontal, DukesTheme.Spacing.lg)
                .padding(.vertical, DukesTheme.Spacing.lg)
            }
            .scrollDismissesKeyboard(.interactively)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .dukesBackground()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(DukesTheme.background, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(DukesTheme.textSecondary)
                        .disabled(isSaving)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

#if DEBUG
#Preview("Number") {
    MemberNumberSheet(memberName: "Sam", currentNumber: 12) { _ in }
}

#Preview("Trial") {
    TrialEndSheet(subject: "12 members", canEndTrial: true) { _ in }
}
#endif
