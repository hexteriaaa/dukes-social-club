//
//  EditProfileView.swift
//  Dukes
//
//  Edit the member's own profile: photo, bio, interests, optional fields,
//  and directory visibility toggles.
//

import SwiftUI
import PhotosUI
import UIKit

struct EditProfileView: View {
    @Environment(SessionViewModel.self) private var session
    @Environment(\.dismiss) private var dismiss

    @State private var vm: ProfileViewModel
    @State private var photoItem: PhotosPickerItem?

    init(profile: Profile) {
        _vm = State(initialValue: ProfileViewModel(profile: profile))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: DukesTheme.Spacing.lg) {
                    photoPicker

                    VStack(spacing: DukesTheme.Spacing.md) {
                        DukesTextField(title: "First Name", text: $vm.firstName, autocap: .words)
                        DukesTextField(title: "Occupation", text: $vm.occupation, placeholder: "Optional", autocap: .words)
                        DukesTextField(title: "Neighborhood", text: $vm.neighborhood, placeholder: "Optional", autocap: .words)
                        DukesTextField(title: "Instagram", text: $vm.instagram, placeholder: "handle (without @)", autocap: .never)
                        DukesTextField(title: "Interests", text: $vm.interestsText, placeholder: "Comma separated, e.g. Jazz, Wine")
                        DukesTextField(title: "Bio", text: $vm.bio, placeholder: "A short introduction", axis: .vertical)

                        if vm.canEditMemberSince {
                            VStack(alignment: .leading, spacing: DukesTheme.Spacing.xs) {
                                DukesTextField(title: "Member Since (Year)", text: $vm.memberSinceYearText,
                                               placeholder: "e.g. 2019", keyboard: .numberPad)
                                Text(vm.memberSinceYearIsValid
                                     ? "Shown on your profile. Leave blank to use the year your account was created."
                                     : "Enter a four-digit year between 1900 and 2100.")
                                    .font(.dukesCaption())
                                    .foregroundStyle(vm.memberSinceYearIsValid ? DukesTheme.textTertiary : DukesTheme.error)
                            }
                        }
                    }

                    visibilityCard

                    if let error = vm.errorMessage {
                        Text(error)
                            .font(.dukesCaption())
                            .foregroundStyle(DukesTheme.error)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    DukesPrimaryButton(title: "Save", isLoading: vm.isSaving, isEnabled: vm.isValid) {
                        Task {
                            if await vm.save(using: session) { dismiss() }
                        }
                    }
                }
                .padding(.horizontal, DukesTheme.Spacing.lg)
                .padding(.vertical, DukesTheme.Spacing.lg)
            }
            .scrollDismissesKeyboard(.interactively)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .dukesBackground()
            .navigationTitle("Edit Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(DukesTheme.background, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(DukesTheme.textSecondary)
                }
            }
            .onChange(of: photoItem) { _, newItem in
                Task { await loadPickedPhoto(newItem) }
            }
        }
    }

    // MARK: Photo

    private var photoPicker: some View {
        VStack(spacing: DukesTheme.Spacing.sm) {
            ZStack {
                if let data = vm.pickedImageData, let uiImage = UIImage(data: data) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 104, height: 104)
                        .clipShape(Circle())
                        .overlay(Circle().strokeBorder(DukesTheme.border, lineWidth: 1))
                } else {
                    AvatarView(urlString: vm.currentPhotoURL, fallbackInitial: vm.firstName, size: 104)
                }
            }
            PhotosPicker(selection: $photoItem, matching: .images) {
                Text("Change Photo")
                    .font(.dukesCaption())
                    .foregroundStyle(DukesTheme.accent)
            }
        }
        .padding(.top, DukesTheme.Spacing.sm)
    }

    private func loadPickedPhoto(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        vm.pickedImageData = await loadJPEG(from: item)
    }

    // MARK: Visibility

    private var visibilityCard: some View {
        DukesCard {
            VStack(alignment: .leading, spacing: DukesTheme.Spacing.md) {
                Text("Directory Visibility").sectionHeaderStyle()
                Text("Choose which optional details other members can see.")
                    .font(.dukesCaption())
                    .foregroundStyle(DukesTheme.textTertiary)
                Toggle("Show occupation", isOn: $vm.showOccupation)
                Toggle("Show neighborhood", isOn: $vm.showNeighborhood)
                Toggle("Show Instagram", isOn: $vm.showInstagram)
            }
            .font(.dukesBody())
            .foregroundStyle(DukesTheme.textPrimary)
            .tint(DukesTheme.accent)
        }
    }
}

#if DEBUG
#Preview {
    EditProfileView(profile: .preview)
        .environment(SessionViewModel(previewRoute: .approved, profile: .preview))
}
#endif
