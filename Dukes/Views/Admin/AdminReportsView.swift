//
//  AdminReportsView.swift
//  Dukes
//
//  Admin: review member-submitted content reports and mark them resolved.
//

import SwiftUI

struct AdminReportsView: View {
    enum Phase {
        case loading
        case loaded
        case failed(String)
    }

    @State private var reports: [Report] = []
    @State private var phase: Phase = .loading
    @State private var processing: Set<UUID> = []

    var body: some View {
        Group {
            switch phase {
            case .loading:
                DukesLoadingView()
            case .failed(let message):
                DukesErrorView(message: message) { Task { await load() } }
            case .loaded:
                if reports.isEmpty {
                    DukesEmptyView(systemImage: "checkmark.shield", message: "No reports.\nNothing needs review.")
                } else {
                    list
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dukesBackground()
        .navigationTitle("Reports")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(DukesTheme.background, for: .navigationBar)
        .task { await load() }
    }

    private var list: some View {
        ScrollView {
            VStack(spacing: DukesTheme.Spacing.sm) {
                ForEach(reports) { report in
                    reportCard(report)
                }
            }
            .padding(.horizontal, DukesTheme.Spacing.lg)
            .padding(.vertical, DukesTheme.Spacing.md)
        }
        .dukesRefreshable { await load() }
    }

    private func reportCard(_ report: Report) -> some View {
        DukesCard {
            VStack(alignment: .leading, spacing: DukesTheme.Spacing.sm) {
                HStack(spacing: DukesTheme.Spacing.md) {
                    if let ref = report.contentReference, isImageURL(ref) {
                        RemoteImage(urlString: ref, height: 60, cornerRadius: DukesTheme.Radius.control)
                            .frame(width: 60)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(report.reason)
                            .font(.dukesHeadline())
                            .foregroundStyle(DukesTheme.textPrimary)
                        Text("\(contentTypeLabel(report.contentType)) · \(report.createdAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.dukesCaption())
                            .foregroundStyle(DukesTheme.textTertiary)
                    }
                    Spacer()
                }

                if report.contentType == "post" || report.contentType == "comment",
                   let reference = report.contentReference,
                   let contentID = UUID(uuidString: reference) {
                    ReportedFeedItem(kind: report.contentType, id: contentID) {
                        await resolve(report)
                    }
                }

                if let details = report.details, !details.isEmpty {
                    Text(details)
                        .font(.dukesBody())
                        .foregroundStyle(DukesTheme.textSecondary)
                }

                if report.resolved {
                    Label("Resolved", systemImage: "checkmark.circle.fill")
                        .font(.dukesCaption())
                        .foregroundStyle(DukesTheme.textTertiary)
                } else if processing.contains(report.id) {
                    ProgressView().tint(DukesTheme.accent)
                } else {
                    Button {
                        Task { await resolve(report) }
                    } label: {
                        Text("Mark Resolved")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(DukesTheme.accent)
                    }
                }
            }
        }
    }

    private func contentTypeLabel(_ type: String) -> String {
        switch type {
        case "post": return "Feed post"
        case "comment": return "Feed reply"
        case "gallery_photo": return "Gallery photo"
        case "profile": return "Member profile"
        default: return type
        }
    }

    private func isImageURL(_ s: String) -> Bool {
        s.hasPrefix("http")
    }

    private func load() async {
        do {
            reports = try await ReportService.shared.fetchReports()
            phase = .loaded
        } catch {
            phase = .failed(friendlyMessage(for: error))
        }
    }

    private func resolve(_ report: Report) async {
        guard !processing.contains(report.id) else { return }
        processing.insert(report.id)
        defer { processing.remove(report.id) }
        do {
            try await ReportService.shared.setResolved(id: report.id, resolved: true)
            if let index = reports.firstIndex(where: { $0.id == report.id }) {
                reports[index].resolved = true
            }
        } catch {
            phase = .failed(friendlyMessage(for: error))
        }
    }
}

// MARK: - Reported feed content

/// Shows an admin what a reported post or reply actually says, with a one-tap
/// removal that also resolves the report.
private struct ReportedFeedItem: View {
    let kind: String
    let id: UUID
    let onRemoved: () async -> Void

    private enum Phase {
        case loading
        case found(ReportedFeedContent)
        case alreadyRemoved
        case failed(String)
    }

    @State private var phase: Phase = .loading
    @State private var isRemoving = false
    @State private var confirmRemove = false

    private var noun: String { kind == "post" ? "Post" : "Reply" }

    var body: some View {
        VStack(alignment: .leading, spacing: DukesTheme.Spacing.sm) {
            switch phase {
            case .loading:
                ProgressView().tint(DukesTheme.accent)
            case .alreadyRemoved:
                Label("This \(noun.lowercased()) has already been removed.", systemImage: "checkmark.circle")
                    .font(.dukesCaption())
                    .foregroundStyle(DukesTheme.textTertiary)
            case .failed(let message):
                Text(message)
                    .font(.dukesCaption())
                    .foregroundStyle(DukesTheme.error)
            case .found(let content):
                if let imageURL = content.imageURL {
                    RemoteImage(urlString: imageURL, height: 160, cornerRadius: DukesTheme.Radius.control)
                }
                if let body = content.body, !body.isEmpty {
                    Text(body)
                        .font(.dukesBody())
                        .foregroundStyle(DukesTheme.textSecondary)
                        .lineLimit(8)
                }
                Button(role: .destructive) {
                    confirmRemove = true
                } label: {
                    if isRemoving {
                        ProgressView().tint(DukesTheme.error)
                    } else {
                        Label("Remove \(noun)", systemImage: "trash")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(DukesTheme.error)
                    }
                }
                .disabled(isRemoving)
            }
        }
        .padding(DukesTheme.Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DukesTheme.surfaceElevated)
        .clipShape(RoundedRectangle(cornerRadius: DukesTheme.Radius.control, style: .continuous))
        .task { await load() }
        .confirmationDialog("Remove this \(noun.lowercased())?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove \(noun)", role: .destructive) {
                Task { await remove() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It will be deleted for every member and the report marked resolved.")
        }
    }

    private func load() async {
        do {
            if let content = try await FeedService.shared.fetchReportedContent(kind: kind, id: id) {
                phase = .found(content)
            } else {
                phase = .alreadyRemoved
            }
        } catch {
            phase = .failed(friendlyMessage(for: error))
        }
    }

    private func remove() async {
        isRemoving = true
        defer { isRemoving = false }
        do {
            var imageURL: String?
            if case .found(let content) = phase { imageURL = content.imageURL }
            try await FeedService.shared.removeReportedContent(kind: kind, id: id, imageURL: imageURL)
            phase = .alreadyRemoved
            await onRemoved()
        } catch {
            phase = .failed(friendlyMessage(for: error))
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        AdminReportsView()
    }
}
#endif
