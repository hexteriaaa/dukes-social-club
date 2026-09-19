//
//  DirectoryMember.swift
//  Dukes
//
//  One row of the member directory, as returned by the `directory_members()`
//  RPC (migration 0007). This is deliberately NOT the full `Profile`: the
//  function omits private columns entirely and returns nil for any field the
//  member has switched off, so a hidden field never reaches the device.
//

import Foundation

struct DirectoryMember: Identifiable, Codable, Hashable {
    let id: UUID
    var firstName: String
    var photoURL: String?
    var memberNumber: Int?
    var bio: String?
    var interests: [String]
    /// nil when the member hides this field (redacted server-side).
    var occupation: String?
    /// nil when the member hides this field (redacted server-side).
    var neighborhood: String?
    /// nil when the member hides this field (redacted server-side).
    var instagram: String?
    var createdAt: Date
    /// The club-set joining year, falling back to the account's year (0013).
    var memberSinceYear: Int?

    enum CodingKeys: String, CodingKey {
        case id
        case firstName = "first_name"
        case photoURL = "photo_url"
        case memberNumber = "member_number"
        case bio
        case interests
        case occupation
        case neighborhood
        case instagram
        case createdAt = "created_at"
        case memberSinceYear = "member_since_year"
    }

    // MARK: Display helpers

    /// First name, falling back to something presentable for a blank profile.
    var displayName: String {
        let trimmed = firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Dukes Member" : trimmed
    }

    /// Member number formatted for display, e.g. "No. 042".
    var formattedMemberNumber: String? {
        guard let memberNumber else { return nil }
        return String(format: "No. %03d", memberNumber)
    }

    /// "Architect · West Village" — whichever of the two the member shares.
    var subtitle: String? {
        let parts = [occupation, neighborhood].compactMap(Self.cleaned)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Instagram handle without a leading "@".
    var instagramHandle: String? {
        guard let handle = Self.cleaned(instagram) else { return nil }
        return handle.hasPrefix("@") ? String(handle.dropFirst()) : handle
    }

    var instagramURL: URL? {
        guard let handle = instagramHandle else { return nil }
        return URL(string: "https://instagram.com/\(handle)")
    }

    /// Year the member joined, e.g. "2019" — the club's value when set,
    /// otherwise the year the account was created.
    var memberSinceText: String {
        if let memberSinceYear { return String(memberSinceYear) }
        return createdAt.formatted(.dateTime.year())
    }

    /// A–Z index key; anything that doesn't start with a letter lands under "#".
    var sectionKey: String {
        guard let first = displayName.first, first.isLetter else { return "#" }
        return String(first).uppercased()
    }

    /// Free-text match across everything the directory actually shows.
    /// (Hidden fields are nil here, so search can't leak them.)
    func matches(_ query: String) -> Bool {
        let haystack = [displayName, occupation, neighborhood, bio].compactMap(Self.cleaned)
            + interests
            + [formattedMemberNumber].compactMap { $0 }
        return haystack.contains { $0.localizedCaseInsensitiveContains(query) }
    }

    private nonisolated static func cleaned(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

#if DEBUG
extension DirectoryMember {
    static let preview = DirectoryMember(
        id: UUID(),
        firstName: "Alexander",
        photoURL: nil,
        memberNumber: 42,
        bio: "Building quiet, considered spaces around the city.",
        interests: ["Design", "Natural wine", "Jazz"],
        occupation: "Architect",
        neighborhood: "West Village",
        instagram: "alex.o",
        createdAt: Date(),
        memberSinceYear: nil
    )

    static let previewList: [DirectoryMember] = [
        .preview,
        DirectoryMember(id: UUID(), firstName: "Bianca", photoURL: nil, memberNumber: 7,
                        bio: nil, interests: ["Film", "Running"], occupation: "Gallerist",
                        neighborhood: "Tribeca", instagram: nil, createdAt: Date(), memberSinceYear: nil),
        DirectoryMember(id: UUID(), firstName: "Marcus", photoURL: nil, memberNumber: 15,
                        bio: "Chef. Always chasing the perfect stock.", interests: ["Food"],
                        occupation: nil, neighborhood: "Harlem", instagram: "marcus.cooks",
                        createdAt: Date(), memberSinceYear: nil),
    ]
}
#endif
