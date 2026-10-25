//
//  Components.swift
//  Dukes
//
//  Small, reusable UI building blocks used across screens.
//

import SwiftUI
import UIKit

// MARK: - Brand wordmark

/// The "DUKES / SOCIAL CLUB" serif lockup used on the splash and auth screens.
struct DukesWordmark: View {
    var size: CGFloat = 44
    var color: Color = DukesTheme.textPrimary
    var subtitleColor: Color = DukesTheme.textSecondary

    var body: some View {
        VStack(spacing: DukesTheme.Spacing.xs) {
            Text("DUKES")
                .font(.dukesWordmark(size))
                .tracking(size * 0.03)
                .foregroundStyle(color)
            Text("SOCIAL CLUB")
                .font(.system(size: max(10, size * 0.24), weight: .regular, design: .serif))
                .tracking(6)
                .foregroundStyle(subtitleColor)
        }
    }
}

// MARK: - Primary button

struct DukesPrimaryButton: View {
    let title: String
    var isLoading: Bool = false
    var isEnabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                if isLoading {
                    ProgressView()
                        .tint(DukesTheme.background)
                } else {
                    Text(title)
                        .font(.system(size: 16, weight: .semibold))
                        .tracking(0.5)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(DukesTheme.accent.opacity(isEnabled ? 1 : 0.4))
            .foregroundStyle(DukesTheme.background)
            .clipShape(RoundedRectangle(cornerRadius: DukesTheme.Radius.control, style: .continuous))
        }
        .disabled(!isEnabled || isLoading)
    }
}

// MARK: - Secondary (quiet) button

struct DukesSecondaryButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 16, weight: .medium))
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .foregroundStyle(DukesTheme.textPrimary)
                .overlay(
                    RoundedRectangle(cornerRadius: DukesTheme.Radius.control, style: .continuous)
                        .strokeBorder(DukesTheme.border, lineWidth: 1)
                )
        }
    }
}

// MARK: - Card container

struct DukesCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(DukesTheme.Spacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DukesTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: DukesTheme.Radius.card, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: DukesTheme.Radius.card, style: .continuous)
                    .strokeBorder(DukesTheme.hairline, lineWidth: 1)
            )
    }
}

// MARK: - Avatar

/// Circular avatar that loads from a URL string, falling back to an
/// initial-based monogram.
struct AvatarView: View {
    let urlString: String?
    var fallbackInitial: String = "•"
    var size: CGFloat = 56

    var body: some View {
        Group {
            if let urlString, let url = URL(string: urlString), !urlString.isEmpty {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    case .failure:
                        monogram
                    case .empty:
                        ZStack {
                            DukesTheme.surfaceElevated
                            ProgressView().tint(DukesTheme.textTertiary)
                        }
                    @unknown default:
                        monogram
                    }
                }
            } else {
                monogram
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(DukesTheme.border, lineWidth: 1))
    }

    private var monogram: some View {
        ZStack {
            DukesTheme.surfaceElevated
            Text(fallbackInitial.prefix(1).uppercased())
                .font(.system(size: size * 0.4, weight: .medium))
                .foregroundStyle(DukesTheme.accent)
        }
    }
}

// MARK: - Remote banner image

/// A rectangular remote image with graceful loading / failure placeholders.
/// Reused for partner and event imagery.
struct RemoteImage: View {
    let urlString: String?
    var height: CGFloat = 180
    var cornerRadius: CGFloat = DukesTheme.Radius.card

    var body: some View {
        Group {
            if let urlString, let url = URL(string: urlString), !urlString.isEmpty {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    case .empty:
                        ZStack {
                            DukesTheme.surfaceElevated
                            ProgressView().tint(DukesTheme.textTertiary)
                        }
                    case .failure:
                        placeholder
                    @unknown default:
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    private var placeholder: some View {
        ZStack {
            DukesTheme.surfaceElevated
            Image(systemName: "photo")
                .font(.system(size: 28, weight: .ultraLight))
                .foregroundStyle(DukesTheme.textTertiary)
        }
    }
}

// MARK: - Loading / error / empty states

struct DukesLoadingView: View {
    var message: String? = nil
    var body: some View {
        VStack(spacing: DukesTheme.Spacing.md) {
            ProgressView().tint(DukesTheme.accent)
            if let message {
                Text(message)
                    .font(.dukesCaption())
                    .foregroundStyle(DukesTheme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct DukesErrorView: View {
    let message: String
    var retry: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: DukesTheme.Spacing.md) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(DukesTheme.error)
            Text(message)
                .font(.dukesBody())
                .multilineTextAlignment(.center)
                .foregroundStyle(DukesTheme.textSecondary)
                .padding(.horizontal, DukesTheme.Spacing.lg)
            if let retry {
                Button("Try Again", action: retry)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DukesTheme.accent)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct DukesEmptyView: View {
    let systemImage: String
    let message: String

    var body: some View {
        VStack(spacing: DukesTheme.Spacing.sm) {
            Image(systemName: systemImage)
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(DukesTheme.textTertiary)
            Text(message)
                .font(.dukesCaption())
                .foregroundStyle(DukesTheme.textTertiary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, DukesTheme.Spacing.lg)
    }
}

// MARK: - Segmented control

/// A segmented choice in the brand's colors: the selected option is ivory
/// with navy text, like the primary button. (Drawn in SwiftUI rather than
/// restyling UISegmentedControl globally, which would reach into Stripe's
/// screens too.)
struct DukesSegmentedControl<Option: Hashable>: View {
    let options: [Option]
    @Binding var selection: Option
    let label: (Option) -> String

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { option in
                let isSelected = option == selection
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) { selection = option }
                } label: {
                    Text(label(option))
                        .font(.system(size: 14, weight: isSelected ? .semibold : .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .foregroundStyle(isSelected ? DukesTheme.background : DukesTheme.textSecondary)
                        .background(isSelected ? DukesTheme.accent : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: DukesTheme.Radius.control - 3, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(DukesTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: DukesTheme.Radius.control, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DukesTheme.Radius.control, style: .continuous)
                .strokeBorder(DukesTheme.border, lineWidth: 1)
        )
    }
}

// MARK: - Themed text field

struct DukesTextField: View {
    let title: String
    @Binding var text: String
    var placeholder: String = ""
    var isSecure: Bool = false
    var keyboard: UIKeyboardType = .default
    var autocap: TextInputAutocapitalization = .sentences
    var axis: Axis = .horizontal

    var body: some View {
        VStack(alignment: .leading, spacing: DukesTheme.Spacing.xs) {
            Text(title).sectionHeaderStyle()
            Group {
                if isSecure {
                    SecureField(placeholder, text: $text)
                } else {
                    TextField(placeholder, text: $text, axis: axis)
                }
            }
            .font(.dukesBody())
            .foregroundStyle(DukesTheme.textPrimary)
            .tint(DukesTheme.accent)
            .keyboardType(keyboard)
            .textInputAutocapitalization(autocap)
            .autocorrectionDisabled(isSecure || keyboard == .emailAddress)
            .padding(.vertical, 12)
            .padding(.horizontal, DukesTheme.Spacing.md)
            .background(DukesTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: DukesTheme.Radius.control, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: DukesTheme.Radius.control, style: .continuous)
                    .strokeBorder(DukesTheme.border, lineWidth: 1)
            )
        }
    }
}
