//
//  ManageAnnouncementsView.swift
//  Dukes
//
//  Admin list of all announcements with add / edit / delete. The two most
//  recent are pinned at the top of Home for every member.
//

import SwiftUI

struct ManageAnnouncementsView: View {
    private enum Phase {
        case loading
        case loaded
        case failed(String)
    }

    @State private var announcements: [Announcement] = []
    @State private var phase: Phase = .loading
    @State private var showingCreate = false
    @State private var editing: Announcement?

    var body: some View {
        Group {
            switch phase {
            case .loading:
                DukesLoadingView()
            case .failed(let message):
                DukesErrorView(message: message) { Task { await load() } }
            case .loaded:
                content
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dukesBackground()
        .navigationTitle("Manage Announcements")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(DukesTheme.background, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingCreate = true
                } label: {
                    Image(systemName: "plus")
                        .foregroundStyle(DukesTheme.accent)
                }
                .accessibilityLabel("New announcement")
            }
        }
        .sheet(isPresented: $showingCreate) {
            AnnouncementFormView(announcement: nil) { Task { await load() } }
        }
        .sheet(item: $editing) { announcement in
            AnnouncementFormView(announcement: announcement) { Task { await load() } }
        }
        .task { await load() }
    }

    @ViewBuilder
    private var content: some View {
        if announcements.isEmpty {
            DukesEmptyView(
                systemImage: "megaphone",
                message: "No announcements yet.\nTap + to post one to every member."
            )
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: DukesTheme.Spacing.sm) {
                    Text("The two most recent are pinned at the top of Home.")
                        .font(.dukesCaption())
                        .foregroundStyle(DukesTheme.textTertiary)
                        .padding(.bottom, DukesTheme.Spacing.xs)

                    ForEach(Array(announcements.enumerated()), id: \.element.id) { index, announcement in
                        Button {
                            editing = announcement
                        } label: {
                            row(announcement, isPinned: index < 2)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, DukesTheme.Spacing.lg)
                .padding(.vertical, DukesTheme.Spacing.md)
            }
            .dukesRefreshable { await load() }
        }
    }

    private func row(_ announcement: Announcement, isPinned: Bool) -> some View {
        DukesCard {
            HStack(alignment: .top, spacing: DukesTheme.Spacing.md) {
                VStack(alignment: .leading, spacing: DukesTheme.Spacing.xs) {
                    HStack(spacing: DukesTheme.Spacing.sm) {
                        Text(announcement.title)
                            .font(.dukesHeadline())
                            .foregroundStyle(DukesTheme.textPrimary)
                            .multilineTextAlignment(.leading)
                        if isPinned {
                            Label("On Home", systemImage: "pin.fill")
                                .labelStyle(.titleAndIcon)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(DukesTheme.background)
                                .padding(.horizontal, DukesTheme.Spacing.sm)
                                .padding(.vertical, 2)
                                .background(DukesTheme.accent)
                                .clipShape(Capsule())
                        }
                    }
                    if let body = announcement.body, !body.isEmpty {
                        Text(body)
                            .font(.dukesCaption())
                            .foregroundStyle(DukesTheme.textSecondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    Text(announcement.createdAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.dukesCaption())
                        .foregroundStyle(DukesTheme.textTertiary)
                }
                Spacer()
                Image(systemName: "pencil")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(DukesTheme.textTertiary)
            }
        }
    }

    private func load() async {
        do {
            announcements = try await AnnouncementService.shared.fetchAll()
            phase = .loaded
        } catch {
            if isCancellation(error) { return }
            if announcements.isEmpty {
                phase = .failed(friendlyMessage(for: error))
            }
        }
    }
}

// MARK: - Form

/// Create or edit an announcement; edit mode also offers deletion.
struct AnnouncementFormView: View {
    @Environment(\.dismiss) private var dismiss

    /// nil = create; non-nil = edit this announcement.
    private let existing: Announcement?
    private let onFinished: () -> Void

    @State private var title: String
    @State private var bodyText: String
    @State private var linkURL: String
    @State private var isSaving = false
    @State private var isDeleting = false
    @State private var showDeleteConfirm = false
    @State private var errorMessage: String?

    private static let titleLimit = 120
    private static let bodyLimit = 2000

    init(announcement: Announcement?, onFinished: @escaping () -> Void) {
        self.existing = announcement
        self.onFinished = onFinished
        _title = State(initialValue: announcement?.title ?? "")
        _bodyText = State(initialValue: announcement?.body ?? "")
        _linkURL = State(initialValue: announcement?.linkURL ?? "")
    }

    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedBody: String { bodyText.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var isValid: Bool {
        !trimmedTitle.isEmpty
            && title.count <= Self.titleLimit
            && bodyText.count <= Self.bodyLimit
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: DukesTheme.Spacing.lg) {
                    VStack(spacing: DukesTheme.Spacing.md) {
                        DukesTextField(title: "Title", text: $title,
                                       placeholder: "e.g. Rooftop season opens Friday", autocap: .sentences)
                        DukesTextField(title: "Details", text: $bodyText,
                                       placeholder: "Optional — what members should know", axis: .vertical)
                        DukesTextField(title: "Link", text: $linkURL,
                                       placeholder: "Optional — tickets, article, form",
                                       keyboard: .URL, autocap: .never)
                    }

                    if existing == nil {
                        Text("Posts immediately and is pinned at the top of Home for every member.")
                            .font(.dukesCaption())
                            .foregroundStyle(DukesTheme.textTertiary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if title.count > Self.titleLimit || bodyText.count > Self.bodyLimit {
                        Text("Keep the title under \(Self.titleLimit) characters and details under \(Self.bodyLimit).")
                            .font(.dukesCaption())
                            .foregroundStyle(DukesTheme.error)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.dukesCaption())
                            .foregroundStyle(DukesTheme.error)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    DukesPrimaryButton(title: existing == nil ? "Post Announcement" : "Save Changes",
                                       isLoading: isSaving, isEnabled: isValid && !isDeleting) {
                        Task { await save() }
                    }

                    if existing != nil {
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            Text(isDeleting ? "Deleting…" : "Delete Announcement")
                                .font(.dukesBody())
                                .foregroundStyle(DukesTheme.error)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, DukesTheme.Spacing.sm)
                        }
                        .disabled(isDeleting || isSaving)
                    }
                }
                .padding(.horizontal, DukesTheme.Spacing.lg)
                .padding(.vertical, DukesTheme.Spacing.lg)
            }
            .scrollDismissesKeyboard(.interactively)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .dukesBackground()
            .navigationTitle(existing == nil ? "New Announcement" : "Edit Announcement")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(DukesTheme.background, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(DukesTheme.textSecondary)
                        .disabled(isSaving || isDeleting)
                }
            }
            .confirmationDialog("Delete this announcement?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { Task { await delete() } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("It will be removed from Home for every member.")
            }
        }
        .interactiveDismissDisabled(isSaving || isDeleting)
    }

    /// "dukessocialclub.com" -> "https://dukessocialclub.com"; blank -> nil.
    private func normalizedLink(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            return trimmed
        }
        return "https://" + trimmed
    }

    private func save() async {
        guard isValid else { return }
        errorMessage = nil
        isSaving = true
        defer { isSaving = false }
        let input = AnnouncementInput(
            title: trimmedTitle,
            body: trimmedBody.isEmpty ? nil : trimmedBody,
            linkURL: normalizedLink(linkURL)
        )
        do {
            if let existing {
                try await AnnouncementService.shared.update(id: existing.id, input)
            } else {
                try await AnnouncementService.shared.create(input)
            }
            onFinished()
            dismiss()
        } catch {
            errorMessage = friendlyMessage(for: error)
        }
    }

    private func delete() async {
        guard let existing else { return }
        errorMessage = nil
        isDeleting = true
        defer { isDeleting = false }
        do {
            try await AnnouncementService.shared.delete(id: existing.id)
            onFinished()
            dismiss()
        } catch {
            errorMessage = friendlyMessage(for: error)
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        ManageAnnouncementsView()
    }
}
#endif
