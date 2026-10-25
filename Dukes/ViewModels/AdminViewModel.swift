//
//  AdminViewModel.swift
//  Dukes
//
//  Drives the admin "Pending Requests" screen.
//

import Foundation
import Observation

@MainActor
@Observable
final class AdminViewModel {

    enum LoadState {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    private(set) var state: LoadState = .idle
    private(set) var pending: [PendingApplicant] = []

    /// IDs currently being denied, so we can show per-row spinners and
    /// prevent double taps. (Approvals run in their own sheet.)
    private(set) var processing: Set<UUID> = []

    var errorMessage: String?
    /// Confirmation after an approval, e.g. "Sam is approved as No. 012."
    var infoMessage: String?

    func load() async {
        if pending.isEmpty { state = .loading }
        do {
            pending = try await AdminService.shared.fetchPendingApplicants()
            state = .loaded
        } catch {
            state = .failed(friendlyMessage(for: error))
        }
    }

    /// Approve with the terms chosen in the approval sheet. Throws so the
    /// sheet can show the server's message (e.g. a number that's taken).
    func approve(
        _ applicant: PendingApplicant,
        membership: ApprovalMembership,
        trialEnd: Date?,
        memberNumber: Int?,
        sinceYear: Int?
    ) async throws {
        let number = try await AdminService.shared.approveApplicant(
            applicant.id,
            membership: membership,
            trialEnd: trialEnd,
            memberNumber: memberNumber,
            sinceYear: sinceYear
        )
        pending.removeAll { $0.id == applicant.id }
        errorMessage = nil
        let name = applicant.firstName.isEmpty ? "The applicant" : applicant.firstName
        infoMessage = number.map { "\(name) is approved as \(String(format: "No. %03d", $0))." }
            ?? "\(name) is approved."
    }

    func deny(_ applicant: PendingApplicant) async {
        await act(on: applicant.id) { try await AdminService.shared.deny(applicant.id) }
    }

    private func act(on id: UUID, _ operation: () async throws -> Void) async {
        guard !processing.contains(id) else { return }
        errorMessage = nil
        infoMessage = nil
        processing.insert(id)
        defer { processing.remove(id) }
        do {
            try await operation()
            // Remove from the pending list on success.
            pending.removeAll { $0.id == id }
        } catch {
            errorMessage = friendlyMessage(for: error)
        }
    }
}
