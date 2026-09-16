//
//  MembersViewModel.swift
//  Dukes
//
//  Loads the member directory and handles search + A–Z grouping.
//  The club is small enough to fetch once and filter on device, which keeps
//  search instant and offline-friendly after the first load.
//

import Foundation
import Observation

@MainActor
@Observable
final class MembersViewModel {

    enum LoadState {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    private(set) var state: LoadState = .idle
    private(set) var members: [DirectoryMember] = []
    var searchText: String = ""

    /// Members matching the current search, or all of them when it's empty.
    var filtered: [DirectoryMember] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return members }
        return members.filter { $0.matches(query) }
    }

    /// Search results grouped into A–Z sections, with "#" last.
    var sections: [(key: String, members: [DirectoryMember])] {
        let sorted = filtered.sorted { lhs, rhs in
            let order = lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
            if order != .orderedSame { return order == .orderedAscending }
            return (lhs.memberNumber ?? .max) < (rhs.memberNumber ?? .max)
        }
        let grouped = Dictionary(grouping: sorted, by: \.sectionKey)
        return grouped.keys
            .sorted { lhs, rhs in
                if lhs == "#" { return false }   // "#" always last
                if rhs == "#" { return true }
                return lhs < rhs
            }
            .map { (key: $0, members: grouped[$0] ?? []) }
    }

    /// "42 members" / "1 member" — reflects the current search.
    var countLabel: String {
        let count = filtered.count
        return "\(count) \(count == 1 ? "member" : "members")"
    }

    var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func load() async {
        if members.isEmpty { state = .loading }
        do {
            members = try await ProfileService.shared.fetchDirectory()
            state = .loaded
        } catch {
            state = .failed(friendlyMessage(for: error))
        }
    }
}
