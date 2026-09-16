//
//  PartnersViewModel.swift
//  Dukes
//
//  Loads partners and groups them by category for the Perks screen.
//

import Foundation
import Observation

@MainActor
@Observable
final class PartnersViewModel {

    enum LoadState {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    private(set) var state: LoadState = .idle
    private(set) var partners: [Partner] = []

    /// Partners grouped by category, categories sorted alphabetically.
    var grouped: [(category: String, partners: [Partner])] {
        let dict = Dictionary(grouping: partners) { partner in
            (partner.category?.isEmpty == false) ? partner.category! : "Other"
        }
        return dict.keys.sorted().map { key in
            (category: key, partners: dict[key] ?? [])
        }
    }

    func load() async {
        if partners.isEmpty { state = .loading }
        do {
            partners = try await PartnerService.shared.fetchPartners()
            state = .loaded
        } catch {
            state = .failed(friendlyMessage(for: error))
        }
    }
}
