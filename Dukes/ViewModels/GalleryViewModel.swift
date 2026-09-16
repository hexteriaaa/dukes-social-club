//
//  GalleryViewModel.swift
//  Dukes
//
//  Loads the club gallery images.
//

import Foundation
import Observation

@MainActor
@Observable
final class GalleryViewModel {

    enum LoadState {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    private(set) var state: LoadState = .idle
    private(set) var imageURLs: [String] = []

    func load() async {
        if imageURLs.isEmpty { state = .loading }
        do {
            imageURLs = try await GalleryService.shared.fetchImages()
            state = .loaded
        } catch {
            state = .failed(friendlyMessage(for: error))
        }
    }
}
