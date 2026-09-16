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
        .refreshable { await load() }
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
                        Text("\(report.contentType) · \(report.createdAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.dukesCaption())
                            .foregroundStyle(DukesTheme.textTertiary)
                    }
                    Spacer()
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

#if DEBUG
#Preview {
    NavigationStack {
        AdminReportsView()
    }
}
#endif
