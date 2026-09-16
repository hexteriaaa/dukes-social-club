//
//  ImageProcessing.swift
//  Dukes
//
//  Shared helpers for turning a picked photo into an upload-ready JPEG.
//

import SwiftUI
import PhotosUI
import UIKit

extension UIImage {
    /// Downscale so the longest side is at most `maxDimension`, preserving aspect ratio.
    func resized(maxDimension: CGFloat) -> UIImage {
        let longest = max(size.width, size.height)
        guard longest > maxDimension else { return self }
        let scale = maxDimension / longest
        let newSize = CGSize(width: size.width * scale, height: size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: newSize)
        return renderer.image { _ in
            draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}

/// Load a picked photo and return a normalized JPEG suitable for upload.
func loadJPEG(from item: PhotosPickerItem, maxDimension: CGFloat = 1024, quality: CGFloat = 0.8) async -> Data? {
    guard let data = try? await item.loadTransferable(type: Data.self),
          let image = UIImage(data: data) else { return nil }
    return image.resized(maxDimension: maxDimension).jpegData(compressionQuality: quality)
}
