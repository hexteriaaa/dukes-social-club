//
//  ManageEventPhotosView.swift
//  Dukes
//
//  Admin: upload and remove past-event photos for an event. These photos feed
//  the event detail gallery and the Gallery tab.
//

import SwiftUI
import PhotosUI

struct ManageEventPhotosView: View {
    let event: Event

    @State private var photos: [EventPhoto] = []
    @State private var isLoading = true
    @State private var deletingIDs: Set<UUID> = []
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var uploadProgress: (done: Int, total: Int)?
    @State private var errorMessage: String?

    private let columns = [
        GridItem(.flexible(), spacing: DukesTheme.Spacing.sm),
        GridItem(.flexible(), spacing: DukesTheme.Spacing.sm),
    ]

    private var isUploading: Bool { uploadProgress != nil }

    var body: some View {
        ScrollView {
            VStack(spacing: DukesTheme.Spacing.md) {
                PhotosPicker(
                    selection: $photoItems,
                    maxSelectionCount: 30,
                    matching: .images,
                    photoLibrary: .shared()
                ) {
                    HStack(spacing: DukesTheme.Spacing.sm) {
                        if let progress = uploadProgress {
                            ProgressView().tint(DukesTheme.background)
                            Text("Uploading \(progress.done + 1) of \(progress.total)…")
                        } else {
                            Image(systemName: "plus")
                            Text("Add Photos")
                        }
                    }
                    .font(.system(size: 16, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(DukesTheme.accent)
                    .foregroundStyle(DukesTheme.background)
                    .clipShape(RoundedRectangle(cornerRadius: DukesTheme.Radius.control, style: .continuous))
                }
                .disabled(isUploading)

                if let errorMessage {
                    Text(errorMessage)
                        .font(.dukesCaption())
                        .foregroundStyle(DukesTheme.error)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if isLoading {
                    DukesLoadingView().frame(minHeight: 160)
                } else if photos.isEmpty {
                    DukesEmptyView(systemImage: "photo", message: "No photos yet.\nAdd photos from this event.")
                } else {
                    LazyVGrid(columns: columns, spacing: DukesTheme.Spacing.sm) {
                        ForEach(photos) { photo in
                            photoCell(photo)
                        }
                    }
                }
            }
            .padding(.horizontal, DukesTheme.Spacing.lg)
            .padding(.vertical, DukesTheme.Spacing.md)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dukesBackground()
        .navigationTitle("Event Photos")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(DukesTheme.background, for: .navigationBar)
        .onChange(of: photoItems) { _, newItems in
            guard !newItems.isEmpty else { return }
            Task { await upload(newItems) }
        }
        .task { await load() }
    }

    private func photoCell(_ photo: EventPhoto) -> some View {
        ZStack(alignment: .topTrailing) {
            RemoteImage(urlString: photo.imageURL, height: 120, cornerRadius: DukesTheme.Radius.control)

            if deletingIDs.contains(photo.id) {
                RoundedRectangle(cornerRadius: DukesTheme.Radius.control, style: .continuous)
                    .fill(.black.opacity(0.4))
                    .frame(height: 120)
                    .overlay(ProgressView().tint(.white))
            } else {
                Button {
                    Task { await delete(photo) }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(.white, .black.opacity(0.5))
                        .padding(DukesTheme.Spacing.xs)
                }
            }
        }
    }

    // MARK: Actions

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            photos = try await EventService.shared.fetchPhotos(eventId: event.id)
        } catch {
            errorMessage = friendlyMessage(for: error)
        }
        isLoading = false
    }

    private func upload(_ items: [PhotosPickerItem]) async {
        errorMessage = nil
        var failures = 0

        for (index, item) in items.enumerated() {
            uploadProgress = (done: index, total: items.count)
            guard let data = await loadJPEG(from: item, maxDimension: 1600) else {
                failures += 1
                continue
            }
            do {
                let url = try await StorageService.shared.uploadEventPhoto(data: data, eventID: event.id)
                _ = try await EventService.shared.addPhoto(eventId: event.id, imageURL: url)
            } catch {
                failures += 1
                errorMessage = friendlyMessage(for: error)
            }
        }

        uploadProgress = nil
        photoItems = []
        if failures > 0 && errorMessage == nil {
            errorMessage = "\(failures) photo\(failures == 1 ? "" : "s") couldn't be read and \(failures == 1 ? "was" : "were") skipped."
        }
        await load()
    }

    private func delete(_ photo: EventPhoto) async {
        deletingIDs.insert(photo.id)
        defer { deletingIDs.remove(photo.id) }
        do {
            try await EventService.shared.deletePhoto(id: photo.id)
            photos.removeAll { $0.id == photo.id }
        } catch {
            errorMessage = friendlyMessage(for: error)
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        ManageEventPhotosView(event: .preview)
    }
}
#endif
