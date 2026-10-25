//
//  AdminMembersViewModel.swift
//  Dukes
//
//  Drives Admin Panel → Members: the roster from `admin_member_roster()`
//  (0018), search, the filter chips, and Select mode for changing many
//  members' free-trial end dates at once (`set_trial_end`).
//

import Foundation
import Observation

@MainActor
@Observable
final class AdminMembersViewModel {

    enum LoadState {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    private(set) var state: LoadState = .idle
    private(set) var members: [RosterMember] = []
    /// Public profiles by id, so a tapped row opens the full member page
    /// (photo, bio). Missing members fall back to the roster's fields.
    private(set) var directory: [UUID: DirectoryMember] = [:]

    var searchText = ""
    var filter: RosterFilter = .all
    var isSelecting = false
    var selection: Set<UUID> = []
    /// Confirmation after a bulk change, e.g. "Free trial now ends Jan 1 for 12 members."
    var infoMessage: String?

    private var query: String { searchText.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The rows the list shows: the filter, then the search.
    var shown: [RosterMember] {
        members.filter { filter.includes($0) && (query.isEmpty || $0.matches(query)) }
    }

    /// How many members a filter chip covers (ignoring the search).
    func count(for filter: RosterFilter) -> Int {
        members.filter { filter.includes($0) }.count
    }

    var countLabel: String {
        let count = shown.count
        return "\(count) \(count == 1 ? "member" : "members")"
    }

    /// "12 members" / "Sam", for the trial sheet's confirmations.
    var selectionSubject: String {
        if selection.count == 1, let only = members.first(where: { selection.contains($0.id) }) {
            return only.displayName
        }
        return "\(selection.count) \(selection.count == 1 ? "member" : "members")"
    }

    /// Whether any selected member is on a trial (to offer "End trials now").
    var selectionHasTrial: Bool {
        members.contains { selection.contains($0.id) && $0.isOnTrial }
    }

    func load() async {
        if members.isEmpty { state = .loading }
        // The directory is only for richer member pages; never block on it.
        async let directory = try? ProfileService.shared.fetchDirectory()
        do {
            members = try await AdminService.shared.fetchMemberRoster()
            state = .loaded
            // Forget selected members who are no longer in the roster.
            selection.formIntersection(members.map(\.id))
        } catch {
            if isCancellation(error) {
                if members.isEmpty { state = .idle }
            } else if members.isEmpty {
                state = .failed(friendlyMessage(for: error))
            } else {
                infoMessage = friendlyMessage(for: error)
            }
        }
        if let fresh = await directory {
            self.directory = Dictionary(fresh.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        }
    }

    /// The member page for a row: the directory's version when there is one.
    func detailMember(for row: RosterMember) -> DirectoryMember {
        directory[row.id] ?? row.directoryFallback
    }

    // MARK: Select mode

    func toggleSelecting() {
        isSelecting.toggle()
        if !isSelecting { selection = [] }
    }

    func toggle(_ member: RosterMember) {
        if selection.contains(member.id) {
            selection.remove(member.id)
        } else {
            selection.insert(member.id)
        }
    }

    /// Everyone on a free trial, whatever the filter or search shows.
    func selectAllOnTrial() {
        selection.formUnion(members.filter { $0.isOnTrial }.map(\.id))
    }

    func selectAllShown() {
        selection.formUnion(shown.map(\.id))
    }

    func clearSelection() {
        selection = []
    }

    /// Set (or, with nil, end now) the free trial for every selected
    /// member, then reload and leave Select mode.
    func setTrialEnd(_ end: Date?) async throws {
        let ids = Array(selection)
        guard !ids.isEmpty else { return }
        let updated = try await AdminService.shared.setTrialEnd(ids, trialEnd: end)
        let who = "\(updated) \(updated == 1 ? "member" : "members")"
        infoMessage = end.map { "Free trial now ends \(ClubTime.longDate($0)) for \(who)." }
            ?? "Ended the free trial for \(who)."
        selection = []
        isSelecting = false
        await load()
    }
}
