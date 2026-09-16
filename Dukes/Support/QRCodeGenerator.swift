//
//  QRCodeGenerator.swift
//  Dukes
//
//  Generates QR codes from a string using CoreImage — no external dependency.
//

import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

enum QRCodeGenerator {

    private static let context = CIContext()

    /// A crisp QR `UIImage` encoding `string`, or nil if generation fails.
    /// Display it with `.interpolation(.none)` so the modules stay sharp.
    static func image(from string: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"

        guard let output = filter.outputImage else { return nil }
        // Scale up so the exported bitmap is high-resolution.
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
