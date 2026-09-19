//
//  ProfileViewModel.swift
//  Dukes
//
//  Editable state for "My Profile". Initialized from the current Profile,
//  handles photo selection/upload and saving edits back to Supabase.
//

import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class ProfileViewModel {

    // Editable fields (kept as plain non-optional values for predictable saving).
    var firstName: String
    var occupation: String
    var neighborhood: String
    var instagram: String
    var bio: String
    /// Interests are edited as a single comma-separated line for simplicity.
    var interestsText: String
    var showOccupation: Bool
    var showNeighborhood: Bool
    var showInstagram: Bool
    /// The joining year shown on the profile. Only admins may change it (0013),
    /// and it is saved through an admin RPC, not with the profile row.
    var memberSinceYearText: String
    let canEditMemberSince: Bool
    private let originalMemberSinceYear: Int?

    /// Newly picked JPEG data, not yet uploaded. Nil means "photo unchanged".
    var pickedImageData: Data?
    private(set) var currentPhotoURL: String?

    var isSaving = false
    var errorMessage: String?

    private let profileID: UUID

    init(profile: Profile) {
        self.profileID = profile.id
        self.firstName = profile.firstName
        self.occupation = profile.occupation ?? ""
        self.neighborhood = profile.neighborhood ?? ""
        self.instagram = profile.instagram ?? ""
        self.bio = profile.bio ?? ""
        self.interestsText = profile.interests.joined(separator: ", ")
        self.showOccupation = profile.showOccupation
        self.showNeighborhood = profile.showNeighborhood
        self.showInstagram = profile.showInstagram
        self.currentPhotoURL = profile.photoURL
        self.canEditMemberSince = profile.isAdmin
        self.originalMemberSinceYear = profile.memberSinceYear
        self.memberSinceYearText = profile.memberSinceYear.map(String.init) ?? ""
    }

    /// nil when the field is blank (meaning "use the account's year").
    private var memberSinceYear: Int? {
        let trimmed = memberSinceYearText.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? nil : Int(trimmed)
    }

    var memberSinceYearIsValid: Bool {
        let trimmed = memberSinceYearText.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return true }
        guard let year = Int(trimmed) else { return false }
        return (1900...2100).contains(year)
    }

    var isValid: Bool {
        !firstName.trimmingCharacters(in: .whitespaces).isEmpty && memberSinceYearIsValid
    }

    private var interests: [String] {
        interestsText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// Save the edits. Returns true on success so the view can dismiss.
    func save(using session: SessionViewModel) async -> Bool {
        guard isValid else { return false }
        errorMessage = nil
        isSaving = true
        defer { isSaving = false }

        do {
            var photoURL = currentPhotoURL
            if let data = pickedImageData {
                photoURL = try await StorageService.shared.uploadAvatar(data: data, userID: profileID)
            }

            let update = ProfileUpdate(
                firstName: firstName.trimmingCharacters(in: .whitespaces),
                occupation: occupation.trimmingCharacters(in: .whitespaces),
                neighborhood: neighborhood.trimmingCharacters(in: .whitespaces),
                instagram: instagram.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "@", with: ""),
                bio: bio.trimmingCharacters(in: .whitespacesAndNewlines),
                interests: interests,
                photoURL: photoURL,
                showOccupation: showOccupation,
                showNeighborhood: showNeighborhood,
                showInstagram: showInstagram
            )

            var updated = try await ProfileService.shared.updateProfile(update, id: profileID)

            // Saved separately: members can't write this column at all.
            if canEditMemberSince, memberSinceYear != originalMemberSinceYear {
                try await AdminService.shared.setMemberSinceYear(profileID, year: memberSinceYear)
                updated.memberSinceYear = memberSinceYear
            }

            session.setProfile(updated)
            return true
        } catch {
            errorMessage = friendlyMessage(for: error)
            return false
        }
    }
}
