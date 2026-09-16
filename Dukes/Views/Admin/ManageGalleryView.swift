//
//  ManageGalleryView.swift
//  Dukes
//
//  Admin: curate the club's standalone Gallery photos — the venue, the crowd,
//  the brand shots that don't belong to any single event. Supports picking a
//  batch in one go; photos upload one after another so a failure part-way
//  through still keeps everything already uploaded.
//

import SwiftUI
import PhotosUI

struct ManageGalleryView: View {
    @State private var photos: [GalleryPhoto] = []
    @State private var isLoading = true
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var uploadProgress: (done: Int, total: Int)?
    @State private var deletingIDs: Set<UUID> = []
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

                Text("Photos here appear in the Gallery tab, ahead of event photos. Pick as many as you like at once.")
                    .font(.dukesCaption())
                    .foregroundStyle(DukesTheme.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if let errorMessage {
                    Text(errorMessage)
                        .font(.dukesCaption())
                        .foregroundStyle(DukesTheme.error)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if isLoading {
                    DukesLoadingView().frame(minHeight: 160)
                } else if photos.isEmpty {
                    DukesEmptyView(
                        systemImage: "photo.on.rectangle.angled",
                        message: "No club photos yet.\nAdd a few to bring the Gallery to life."
                    )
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
        .navigationTitle("Manage Gallery")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(DukesTheme.background, for: .navigationBar)
        .onChange(of: photoItems) { _, newItems in
            guard !newItems.isEmpty else { return }
            Task { await upload(newItems) }
        }
        .task { await load() }
    }

    private func photoCell(_ photo: GalleryPhoto) -> some View {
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
            photos = try await GalleryService.shared.fetchGalleryPhotos()
        } catch {
            errorMessage = friendlyMessage(for: error)
        }
        isLoading = false
    }

    private func upload(_ items: [PhotosPickerItem]) async {
        errorMessage = nil
        // Keep the admin's arrangement stable: new photos land after existing ones.
        var nextOrder = (photos.map(\.sortOrder).max() ?? -1) + 1
        var failures = 0

        for (index, item) in items.enumerated() {
            uploadProgress = (done: index, total: items.count)
            guard let data = await loadJPEG(from: item, maxDimension: 1600) else {
                failures += 1
                continue
            }
            do {
                let url = try await StorageService.shared.uploadGalleryPhoto(data: data)
                try await GalleryService.shared.addGalleryPhoto(imageURL: url, sortOrder: nextOrder)
                nextOrder += 1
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

    private func delete(_ photo: GalleryPhoto) async {
        deletingIDs.insert(photo.id)
        defer { deletingIDs.remove(photo.id) }
        do {
            try await GalleryService.shared.deleteGalleryPhoto(id: photo.id)
            photos.removeAll { $0.id == photo.id }
        } catch {
            errorMessage = friendlyMessage(for: error)
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        ManageGalleryView()
    }
}
#endif
