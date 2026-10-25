//
//  EventFormView.swift
//  Dukes
//
//  Admin form to create or edit an event (with cover image and an optional
//  limit on spots), and — in edit mode — manage its past-event photos and
//  delete it.
//

import SwiftUI
import PhotosUI
import UIKit

struct EventFormView: View {
    @Environment(\.dismiss) private var dismiss

    private let existing: Event?
    private let onFinished: () -> Void

    @State private var title: String
    @State private var description: String
    @State private var startsAt: Date
    @State private var hasEndTime: Bool
    @State private var endsAt: Date
    @State private var location: String
    @State private var dressCode: String
    @State private var linkURL: String
    @State private var rsvpListPublic: Bool
    @State private var limitsSpots: Bool
    @State private var capacityText: String

    @State private var photoItem: PhotosPickerItem?
    @State private var pickedImageData: Data?
    @State private var currentCoverURL: String?

    /// If a create partially succeeds (row inserted, but cover upload/update
    /// fails), we keep the created row here so a retry updates it instead of
    /// inserting a duplicate.
    @State private var createdEvent: Event?

    @State private var isSaving = false
    @State private var isDeleting = false
    @State private var showDeleteConfirm = false
    @State private var errorMessage: String?

    init(event: Event?, onFinished: @escaping () -> Void) {
        self.existing = event
        self.onFinished = onFinished
        _title = State(initialValue: event?.title ?? "")
        _description = State(initialValue: event?.description ?? "")
        let start = event?.startsAt ?? Date().addingTimeInterval(60 * 60 * 24 * 7)
        _startsAt = State(initialValue: start)
        _hasEndTime = State(initialValue: event?.endsAt != nil)
        _endsAt = State(initialValue: event?.endsAt ?? start.addingTimeInterval(60 * 60 * 3))
        _location = State(initialValue: event?.location ?? "")
        _dressCode = State(initialValue: event?.dressCode ?? "")
        _linkURL = State(initialValue: event?.linkURL ?? "")
        _rsvpListPublic = State(initialValue: event?.rsvpListPublic ?? true)
        _limitsSpots = State(initialValue: event?.capacity != nil)
        _capacityText = State(initialValue: event?.capacity.map(String.init) ?? "")
        _currentCoverURL = State(initialValue: event?.coverImageURL)
    }

    /// The limit to save: nil when spots aren't limited (or the field is
    /// not a number yet).
    private var capacity: Int? {
        guard limitsSpots else { return nil }
        return Int(capacityText.trimmingCharacters(in: .whitespaces))
    }

    private var capacityIsValid: Bool {
        guard limitsSpots else { return true }
        guard let capacity else { return false }
        return (1...100_000).contains(capacity)
    }

    private var isValid: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty && capacityIsValid
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: DukesTheme.Spacing.lg) {
                    coverPicker

                    VStack(spacing: DukesTheme.Spacing.md) {
                        DukesTextField(title: "Title", text: $title, autocap: .words)

                        VStack(alignment: .leading, spacing: DukesTheme.Spacing.xs) {
                            Text("Starts").sectionHeaderStyle()
                            DatePicker("", selection: $startsAt, displayedComponents: [.date, .hourAndMinute])
                                .labelsHidden()
                                .datePickerStyle(.compact)
                                .tint(DukesTheme.accent)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        VStack(alignment: .leading, spacing: DukesTheme.Spacing.xs) {
                            Toggle("Set an end time", isOn: $hasEndTime)
                                .font(.dukesBody())
                                .foregroundStyle(DukesTheme.textPrimary)
                                .tint(DukesTheme.accent)
                            if hasEndTime {
                                DatePicker("", selection: $endsAt, in: startsAt.addingTimeInterval(60)...,
                                           displayedComponents: [.date, .hourAndMinute])
                                    .labelsHidden()
                                    .datePickerStyle(.compact)
                                    .tint(DukesTheme.accent)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .onChange(of: startsAt) { _, newStart in
                            // Keep the end after the start; the DB rejects anything else.
                            if endsAt <= newStart { endsAt = newStart.addingTimeInterval(60 * 60 * 3) }
                        }

                        DukesTextField(title: "Location", text: $location, placeholder: "Optional", axis: .vertical)
                        DukesTextField(title: "Dress Code", text: $dressCode, placeholder: "e.g. Cocktail", autocap: .words)
                        DukesTextField(title: "Description", text: $description, placeholder: "About the event", axis: .vertical)
                        DukesTextField(title: "Link", text: $linkURL,
                                       placeholder: "Optional — tickets, venue, RSVP form",
                                       keyboard: .URL, autocap: .never)

                        DukesCard {
                            VStack(alignment: .leading, spacing: DukesTheme.Spacing.sm) {
                                Toggle("Members can see who's coming", isOn: $rsvpListPublic)
                                    .font(.dukesBody())
                                    .foregroundStyle(DukesTheme.textPrimary)
                                    .tint(DukesTheme.accent)
                                Text(rsvpListPublic
                                     ? "Every member sees the Going / Maybe / Can't Go lists on this event."
                                     : "Only admins see who answered. Members still RSVP as normal.")
                                    .font(.dukesCaption())
                                    .foregroundStyle(DukesTheme.textTertiary)
                            }
                        }

                        spotsCard
                    }

                    if let existing {
                        NavigationLink {
                            ManageEventPhotosView(event: existing)
                        } label: {
                            DukesCard {
                                HStack(spacing: DukesTheme.Spacing.md) {
                                    Image(systemName: "photo.stack")
                                        .foregroundStyle(DukesTheme.accent)
                                    Text("Manage Photos")
                                        .font(.dukesBody())
                                        .foregroundStyle(DukesTheme.textPrimary)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(DukesTheme.textTertiary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.dukesCaption())
                            .foregroundStyle(DukesTheme.error)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    DukesPrimaryButton(title: existing == nil ? "Create Event" : "Save Changes",
                                       isLoading: isSaving, isEnabled: isValid) {
                        Task { await save() }
                    }

                    if existing != nil {
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            Text(isDeleting ? "Deleting…" : "Delete Event")
                                .font(.dukesBody())
                                .foregroundStyle(DukesTheme.error)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, DukesTheme.Spacing.sm)
                        }
                        .disabled(isDeleting)
                    }
                }
                .padding(.horizontal, DukesTheme.Spacing.lg)
                .padding(.vertical, DukesTheme.Spacing.lg)
            }
            .scrollDismissesKeyboard(.interactively)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .dukesBackground()
            .navigationTitle(existing == nil ? "New Event" : "Edit Event")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(DukesTheme.background, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(DukesTheme.textSecondary)
                }
            }
            .onChange(of: photoItem) { _, newItem in
                Task {
                    if let newItem { pickedImageData = await loadJPEG(from: newItem) }
                }
            }
            .confirmationDialog("Delete this event?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { Task { await delete() } }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    /// "Limit spots": past the limit, members join a waitlist that the server
    /// moves up automatically when a spot opens (0018).
    private var spotsCard: some View {
        DukesCard {
            VStack(alignment: .leading, spacing: DukesTheme.Spacing.sm) {
                Toggle("Limit spots", isOn: $limitsSpots.animation())
                    .font(.dukesBody())
                    .foregroundStyle(DukesTheme.textPrimary)
                    .tint(DukesTheme.accent)
                if limitsSpots {
                    DukesTextField(title: "Spots", text: $capacityText,
                                   placeholder: "e.g. 40", keyboard: .numberPad)
                    if !capacityText.trimmingCharacters(in: .whitespaces).isEmpty, !capacityIsValid {
                        Text("Enter a number of spots, 1 or more.")
                            .font(.dukesCaption())
                            .foregroundStyle(DukesTheme.error)
                    }
                }
                Text(limitsSpots
                     ? "Once it's full, members can join the waitlist and move up in order when a spot opens. Lowering the limit never removes anyone already going."
                     : "Any number of members can RSVP Going.")
                    .font(.dukesCaption())
                    .foregroundStyle(DukesTheme.textTertiary)
            }
        }
    }

    private var coverPicker: some View {
        VStack(spacing: DukesTheme.Spacing.sm) {
            Group {
                if let data = pickedImageData, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else if let currentCoverURL {
                    RemoteImage(urlString: currentCoverURL, height: 170)
                } else {
                    RemoteImage(urlString: nil, height: 170)
                }
            }
            .frame(height: 170)
            .frame(maxWidth: .infinity)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: DukesTheme.Radius.card, style: .continuous))

            PhotosPicker(selection: $photoItem, matching: .images) {
                Text("Choose Cover Image")
                    .font(.dukesCaption())
                    .foregroundStyle(DukesTheme.accent)
            }
        }
    }

    /// "dukessocialclub.com" -> "https://dukessocialclub.com" (the column only
    /// accepts http/https), and blank -> nil.
    private func normalizedLink(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            return trimmed
        }
        return "https://" + trimmed
    }

    private func makeInput(coverURL: String?) -> EventInput {
        EventInput(
            title: title.trimmingCharacters(in: .whitespaces),
            description: nilIfBlank(description),
            startsAt: startsAt,
            endsAt: hasEndTime ? endsAt : nil,
            location: nilIfBlank(location),
            dressCode: nilIfBlank(dressCode),
            coverImageURL: coverURL,
            linkURL: normalizedLink(linkURL),
            rsvpListPublic: rsvpListPublic,
            // Sent as an explicit null when off, which removes a limit.
            capacity: capacity
        )
    }

    private func save() async {
        guard isValid else { return }
        errorMessage = nil
        isSaving = true
        defer { isSaving = false }
        do {
            if let existing {
                var coverURL = currentCoverURL
                if let data = pickedImageData {
                    coverURL = try await StorageService.shared.uploadEventCover(data: data, eventID: existing.id)
                }
                try await EventService.shared.updateEvent(id: existing.id, makeInput(coverURL: coverURL))
            } else if let created = createdEvent {
                // A prior create succeeded but a later step failed — update that
                // row rather than inserting a duplicate.
                var coverURL = created.coverImageURL
                if let data = pickedImageData {
                    coverURL = try await StorageService.shared.uploadEventCover(data: data, eventID: created.id)
                }
                try await EventService.shared.updateEvent(id: created.id, makeInput(coverURL: coverURL))
            } else {
                // Create first to obtain an id, then attach the cover if one was picked.
                let created = try await EventService.shared.createEvent(makeInput(coverURL: nil))
                createdEvent = created
                if let data = pickedImageData {
                    let coverURL = try await StorageService.shared.uploadEventCover(data: data, eventID: created.id)
                    try await EventService.shared.updateEvent(id: created.id, makeInput(coverURL: coverURL))
                }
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
            try await EventService.shared.deleteEvent(id: existing.id)
            onFinished()
            dismiss()
        } catch {
            errorMessage = friendlyMessage(for: error)
        }
    }

    private func nilIfBlank(_ s: String) -> String? {
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

#if DEBUG
#Preview {
    EventFormView(event: .preview) {}
}
#endif
