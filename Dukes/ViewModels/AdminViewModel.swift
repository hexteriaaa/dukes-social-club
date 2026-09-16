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

    /// IDs currently being approved/denied, so we can show per-row spinners
    /// and prevent double taps.
    private(set) var processing: Set<UUID> = []

    var errorMessage: String?

    func load() async {
        if pending.isEmpty { state = .loading }
        do {
            pending = try await AdminService.shared.fetchPendingApplicants()
            state = .loaded
        } catch {
            state = .failed(friendlyMessage(for: error))
        }
    }

    /// Approve with membership terms: standard (pays), comped (never pays), or
    /// a free trial of `trialDays` days before the payment screen appears.
    func approve(_ applicant: PendingApplicant, comped: Bool = false, trialDays: Int? = nil) async {
        await act(on: applicant.id) {
            try await AdminService.shared.approve(applicant.id, comped: comped, trialDays: trialDays)
        }
    }

    func deny(_ applicant: PendingApplicant) async {
        await act(on: applicant.id) { try await AdminService.shared.deny(applicant.id) }
    }

    private func act(on id: UUID, _ operation: () async throws -> Void) async {
        guard !processing.contains(id) else { return }
        errorMessage = nil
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
