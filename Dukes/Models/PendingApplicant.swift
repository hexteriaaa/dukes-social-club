//
//  PendingApplicant.swift
//  Dukes
//
//  A pending membership request as seen by admins — profile fields plus the
//  applicant's email (returned by the admin-only `pending_applicants` RPC).
//

import Foundation

struct PendingApplicant: Identifiable, Decodable, Hashable {
    let id: UUID
    let firstName: String
    let email: String?
    let occupation: String?
    let neighborhood: String?
    let instagram: String?
    let interests: [String]
    let bio: String?
    let photoURL: String?
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case firstName = "first_name"
        case email
        case occupation
        case neighborhood
        case instagram
        case interests
        case bio
        case photoURL = "photo_url"
        case createdAt = "created_at"
    }
}

#if DEBUG
extension PendingApplicant {
    static let preview = PendingApplicant(
        id: UUID(),
        firstName: "Sam",
        email: "sam@example.com",
        occupation: "Photographer",
        neighborhood: "Brooklyn Heights",
        instagram: "sam.shoots",
        interests: ["Film", "Jazz"],
        bio: "New to the city and looking to meet people.",
        photoURL: nil,
        createdAt: Date()
    )
}
#endif
