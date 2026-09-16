//
//  NewPostView.swift
//  Dukes
//
//  Compose a feed post: text, a photo, or both.
//

import SwiftUI
import PhotosUI

struct NewPostView: View {
    @Environment(SessionViewModel.self) private var session
    @Environment(\.dismiss) private var dismiss

    /// Called after the post is saved, before the sheet closes.
    let onPosted: () -> Void

    @State private var text = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var imageData: Data?
    @State private var previewImage: UIImage?
    @State private var isLoadingPhoto = false
    @State private var isPosting = false
    @State private var errorMessage: String?
    @State private var showGuidelines = false
    @FocusState private var isEditorFocused: Bool

    private static let characterLimit = 2000

    private var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canPost: Bool {
        (!trimmedText.isEmpty || imageData != nil)
            && text.count <= Self.characterLimit
            && !isPosting
            && !isLoadingPhoto
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DukesTheme.Spacing.md) {
                    HStack(alignment: .top, spacing: DukesTheme.Spacing.md) {
                        AvatarView(
                            urlString: session.profile?.photoURL,
                            fallbackInitial: session.profile?.firstName ?? "M",
                            size: 40
                        )
                        TextField("Share something with the club…", text: $text, axis: .vertical)
                            .font(.dukesBody())
                            .foregroundStyle(DukesTheme.textPrimary)
                            .tint(DukesTheme.accent)
                            .lineLimit(4...14)
                            .focused($isEditorFocused)
                            .padding(.top, DukesTheme.Spacing.sm)
                    }

                    if let previewImage {
                        ZStack(alignment: .topTrailing) {
                            Image(uiImage: previewImage)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity)
                                .clipShape(RoundedRectangle(cornerRadius: DukesTheme.Radius.control, style: .continuous))
                            Button {
                                photoItem = nil
                                imageData = nil
                                self.previewImage = nil
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 26))
                                    .foregroundStyle(.white, .black.opacity(0.55))
                                    .padding(DukesTheme.Spacing.sm)
                            }
                            .accessibilityLabel("Remove photo")
                            .disabled(isPosting)
                        }
                    }

                    HStack(spacing: DukesTheme.Spacing.md) {
                        PhotosPicker(selection: $photoItem, matching: .images, photoLibrary: .shared()) {
                            Label(imageData == nil ? "Add Photo" : "Change Photo", systemImage: "photo")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(DukesTheme.accent)
                        }
                        .disabled(isPosting)

                        if isLoadingPhoto {
                            ProgressView().tint(DukesTheme.accent)
                        }

                        Spacer()

                        if text.count > Self.characterLimit - 200 {
                            Text("\(text.count)/\(Self.characterLimit)")
                                .font(.dukesCaption())
                                .monospacedDigit()
                                .foregroundStyle(text.count > Self.characterLimit ? DukesTheme.error : DukesTheme.textTertiary)
                        }
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.dukesCaption())
                            .foregroundStyle(DukesTheme.error)
                    }

                    VStack(alignment: .leading, spacing: DukesTheme.Spacing.xs) {
                        Text("Posts are visible to every approved member. Please keep them in line with the Community Guidelines.")
                            .font(.dukesCaption())
                            .foregroundStyle(DukesTheme.textTertiary)
                        Button("Read the Community Guidelines") {
                            showGuidelines = true
                        }
                        .font(.dukesCaption())
                        .foregroundStyle(DukesTheme.accent)
                    }
                    .padding(.top, DukesTheme.Spacing.sm)
                }
                .padding(DukesTheme.Spacing.lg)
            }
            .scrollDismissesKeyboard(.interactively)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .dukesBackground()
            .navigationTitle("New Post")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(DukesTheme.background, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(DukesTheme.textSecondary)
                        .disabled(isPosting)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if isPosting {
                        ProgressView().tint(DukesTheme.accent)
                    } else {
                        Button("Post") {
                            Task { await post() }
                        }
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(canPost ? DukesTheme.accent : DukesTheme.textTertiary)
                        .disabled(!canPost)
                    }
                }
            }
            .onChange(of: photoItem) { _, item in
                Task { await loadPhoto(item) }
            }
            .onAppear { isEditorFocused = true }
            .sheet(isPresented: $showGuidelines) {
                CommunityGuidelinesSheet()
            }
        }
        .interactiveDismissDisabled(isPosting || !trimmedText.isEmpty || imageData != nil)
    }

    // MARK: Actions

    private func loadPhoto(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        errorMessage = nil
        isLoadingPhoto = true
        defer { isLoadingPhoto = false }
        guard let data = await loadJPEG(from: item, maxDimension: 1440, quality: 0.8),
              let image = UIImage(data: data) else {
            errorMessage = "That photo couldn't be read. Try a different one."
            return
        }
        imageData = data
        previewImage = image
    }

    private func post() async {
        guard canPost, let authorId = session.profile?.id else { return }
        errorMessage = nil
        isPosting = true
        defer { isPosting = false }
        do {
            var imageURL: String?
            if let imageData {
                imageURL = try await StorageService.shared.uploadPostImage(data: imageData, userID: authorId)
            }
            try await FeedService.shared.createPost(
                authorId: authorId,
                body: trimmedText.isEmpty ? nil : trimmedText,
                imageURL: imageURL
            )
            onPosted()
            dismiss()
        } catch {
            errorMessage = friendlyMessage(for: error)
        }
    }
}

#if DEBUG
#Preview {
    NewPostView(onPosted: {})
        .environment(SessionViewModel(previewRoute: .approved, profile: .preview))
}
#endif
