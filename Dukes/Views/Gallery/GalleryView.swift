//
//  GalleryView.swift
//  Dukes
//
//  A grid of the club's imagery. Tapping a photo opens it full-screen.
//

import SwiftUI

/// Wraps an image URL so it can drive `.fullScreenCover(item:)`.
private struct GalleryImage: Identifiable {
    let url: String
    var id: String { url }
}

struct GalleryView: View {
    @Environment(SessionViewModel.self) private var session
    @State private var vm = GalleryViewModel()
    @State private var selectedImage: GalleryImage?

    private let columns = [
        GridItem(.flexible(), spacing: 3),
        GridItem(.flexible(), spacing: 3),
        GridItem(.flexible(), spacing: 3),
    ]

    var body: some View {
        NavigationStack {
            Group {
                switch vm.state {
                case .idle, .loading:
                    DukesLoadingView()
                case .failed(let message):
                    DukesErrorView(message: message) { Task { await vm.load() } }
                case .loaded:
                    if vm.imageURLs.isEmpty {
                        DukesEmptyView(
                            systemImage: "photo.on.rectangle.angled",
                            message: "No photos yet.\nEvent galleries will appear here."
                        )
                    } else {
                        grid
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .dukesBackground()
            .navigationTitle("Gallery")
            .toolbarBackground(DukesTheme.background, for: .navigationBar)
        }
        .task { await vm.load() }
        .fullScreenCover(item: $selectedImage) { image in
            FullScreenImageView(urlString: image.url, reporterID: session.profile?.id) {
                selectedImage = nil
            }
        }
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 3) {
                ForEach(vm.imageURLs, id: \.self) { url in
                    Button {
                        selectedImage = GalleryImage(url: url)
                    } label: {
                        RemoteImage(urlString: url, height: 120, cornerRadius: 0)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 3)
            .padding(.top, 3)
        }
        .dukesRefreshable { await vm.load() }
    }
}

/// A tappable full-screen image viewer with a report action.
private struct FullScreenImageView: View {
    let urlString: String
    let reporterID: UUID?
    let onDismiss: () -> Void

    @State private var showReport = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let url = URL(string: urlString) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFit()
                    case .empty:
                        ProgressView().tint(DukesTheme.accent)
                    case .failure:
                        Image(systemName: "photo")
                            .font(.system(size: 44, weight: .ultraLight))
                            .foregroundStyle(DukesTheme.textTertiary)
                    @unknown default:
                        EmptyView()
                    }
                }
                .onTapGesture(perform: onDismiss)
            }

            VStack {
                HStack {
                    Button {
                        showReport = true
                    } label: {
                        Image(systemName: "flag")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(DukesTheme.Spacing.md)
                            .background(.black.opacity(0.4), in: Circle())
                    }
                    Spacer()
                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(DukesTheme.Spacing.md)
                            .background(.black.opacity(0.4), in: Circle())
                    }
                }
                .padding(DukesTheme.Spacing.md)
                Spacer()
            }
        }
        .sheet(isPresented: $showReport) {
            ReportSheet(contentType: "gallery_photo", contentReference: urlString,
                        contentLabel: "this photo", reporterID: reporterID)
        }
    }
}

#if DEBUG
#Preview {
    GalleryView()
}
#endif
