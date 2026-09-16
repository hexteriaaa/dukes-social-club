//
//  FeedActionTargets.swift
//  Dukes
//
//  Small identifiable wrappers that drive the report sheet and the block /
//  delete confirmations from the feed and post screens.
//

import Foundation

struct ReportTarget: Identifiable {
    /// Matches `reports.content_type`: "post" or "comment".
    let contentType: String
    let reference: UUID
    let label: String

    var id: String { "\(contentType)-\(reference.uuidString)" }

    static func post(_ post: FeedPost) -> ReportTarget {
        ReportTarget(contentType: "post", reference: post.id, label: "this post")
    }

    static func comment(_ comment: FeedComment) -> ReportTarget {
        ReportTarget(contentType: "comment", reference: comment.id, label: "this reply")
    }
}

struct BlockTarget: Identifiable, Equatable {
    let id: UUID
    let name: String
}
