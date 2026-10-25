//
//  Theme.swift
//  Dukes
//
//  Central design tokens: colors, spacing, typography.
//  Brand: deep navy + warm white/cream with classic serif type,
//  matching dukessocialclub.com (navy #070F43, Playfair-style serif).
//

import SwiftUI

enum DukesTheme {

    // MARK: Colors

    /// The signature Dukes navy — the app's base background.
    static let background = Color(hex: 0x070F43)
    /// Slightly raised navy for cards / sheets.
    static let surface = Color(hex: 0x111A55)
    /// A second, marginally lighter navy for nested elements.
    static let surfaceElevated = Color(hex: 0x1B2668)

    /// Primary warm off-white text.
    static let textPrimary = Color(hex: 0xF5F3EC)
    /// Muted secondary text (soft periwinkle-grey that sits on navy).
    static let textSecondary = Color(hex: 0xAEB2CE)
    /// Very quiet tertiary text / captions.
    static let textTertiary = Color(hex: 0x767BA0)

    /// Primary accent — warm ivory, used for filled buttons and highlights.
    /// (The brand is navy + white; ivory reads a touch warmer than pure white.)
    static let accent = Color(hex: 0xEDE7D6)

    /// Reserved metallic accent for the membership card (Phase 2). Used sparingly.
    static let gold = Color(hex: 0xC2A878)

    /// Hairline dividers and borders.
    static let hairline = Color.white.opacity(0.10)
    static let border = Color.white.opacity(0.14)

    /// Error tint (kept muted to fit the palette).
    static let error = Color(hex: 0xE0897B)

    /// Muted green for good standing ("Active", "Paying" status pills).
    static let success = Color(hex: 0x6FBF8B)

    // MARK: Spacing

    enum Spacing {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 16
        static let lg: CGFloat = 24
        static let xl: CGFloat = 32
        static let xxl: CGFloat = 48
    }

    // MARK: Radius

    enum Radius {
        static let card: CGFloat = 16
        static let control: CGFloat = 12
        static let pill: CGFloat = 999
    }
}

// MARK: - Color hex convenience

extension Color {
    /// Create a Color from a 0xRRGGBB integer.
    init(hex: UInt, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

// MARK: - Typography helpers
//
// Display / titles / headlines / taglines use the system serif ("New York"),
// which evokes the Playfair-style brand wordmark. Small functional labels,
// captions, and buttons stay in the system sans for legibility.

extension Font {
    /// Large serif wordmark (e.g. the "DUKES" lockup).
    static func dukesWordmark(_ size: CGFloat) -> Font {
        .system(size: size, weight: .regular, design: .serif)
    }
    static func dukesTitle() -> Font { .system(size: 30, weight: .regular, design: .serif) }
    static func dukesHeadline() -> Font { .system(size: 21, weight: .medium, design: .serif) }
    /// Elegant serif italic for taglines / editorial accents.
    static func dukesSerifItalic(_ size: CGFloat = 18) -> Font {
        .system(size: size, weight: .regular, design: .serif).italic()
    }
    static func dukesBody() -> Font { .system(size: 16, weight: .regular) }
    static func dukesCaption() -> Font { .system(size: 13, weight: .regular) }
    static func dukesOverline() -> Font { .system(size: 12, weight: .semibold) }
}

// MARK: - Reusable view modifiers

extension View {
    /// Fills the screen with the app background.
    func dukesBackground() -> some View {
        self.background(DukesTheme.background.ignoresSafeArea())
    }

    /// A small, uppercase, tracked section label.
    func sectionHeaderStyle() -> some View {
        self.font(.dukesOverline())
            .tracking(1.8)
            .textCase(.uppercase)
            .foregroundStyle(DukesTheme.textSecondary)
    }
}
