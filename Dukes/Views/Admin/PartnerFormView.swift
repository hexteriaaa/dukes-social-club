//
//  PartnerFormView.swift
//  Dukes
//
//  Admin form to create or edit a partner, including its image. In edit mode
//  it also offers deletion.
//

import SwiftUI
import PhotosUI
import UIKit

struct PartnerFormView: View {
    @Environment(\.dismiss) private var dismiss

    /// nil = create a new partner; non-nil = edit this partner.
    private let existing: Partner?
    private let onFinished: () -> Void

    @State private var name: String
    @State private var category: String
    @State private var description: String
    @State private var perk: String
    @State private var redemption: String
    @State private var address: String

    @State private var photoItem: PhotosPickerItem?
    @State private var pickedImageData: Data?
    @State private var currentImageURL: String?

    @State private var isSaving = false
    @State private var isDeleting = false
    @State private var showDeleteConfirm = false
    @State private var errorMessage: String?

    init(partner: Partner?, onFinished: @escaping () -> Void) {
        self.existing = partner
        self.onFinished = onFinished
        _name = State(initialValue: partner?.name ?? "")
        _category = State(initialValue: partner?.category ?? "")
        _description = State(initialValue: partner?.description ?? "")
        _perk = State(initialValue: partner?.perkDescription ?? "")
        _redemption = State(initialValue: partner?.redemptionInstructions ?? "")
        _address = State(initialValue: partner?.address ?? "")
        _currentImageURL = State(initialValue: partner?.imageURL)
    }

    private var isValid: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: DukesTheme.Spacing.lg) {
                    imagePicker

                    VStack(spacing: DukesTheme.Spacing.md) {
                        DukesTextField(title: "Name", text: $name, autocap: .words)
                        DukesTextField(title: "Category", text: $category, placeholder: "e.g. Wine Bar", autocap: .words)
                        DukesTextField(title: "Member Perk", text: $perk, placeholder: "What members get", axis: .vertical)
                        DukesTextField(title: "How to Redeem", text: $redemption, placeholder: "How members claim it", axis: .vertical)
                        DukesTextField(title: "Description", text: $description, placeholder: "About the partner", axis: .vertical)
                        DukesTextField(title: "Address", text: $address, placeholder: "Optional", axis: .vertical)
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.dukesCaption())
                            .foregroundStyle(DukesTheme.error)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    DukesPrimaryButton(title: existing == nil ? "Add Partner" : "Save Changes",
                                       isLoading: isSaving, isEnabled: isValid) {
                        Task { await save() }
                    }

                    if existing != nil {
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            Text(isDeleting ? "Deleting…" : "Delete Partner")
                                .font(.dukesBody())
                                .foregroundStyle(DukesTheme.error)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, DukesTheme.Spacing.sm)
                        }
                        .disabled(isDeleting)
                    }
                }
                .padding(.horizontal, DukesTheme.Spacing.lg)
                .padding(.vertical, DukesTheme.Spacing.lg)
            }
            .scrollDismissesKeyboard(.interactively)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .dukesBackground()
            .navigationTitle(existing == nil ? "New Partner" : "Edit Partner")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(DukesTheme.background, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(DukesTheme.textSecondary)
                }
            }
            .onChange(of: photoItem) { _, newItem in
                Task {
                    if let newItem { pickedImageData = await loadJPEG(from: newItem) }
                }
            }
            .confirmationDialog("Delete this partner?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { Task { await delete() } }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    private var imagePicker: some View {
        VStack(spacing: DukesTheme.Spacing.sm) {
            Group {
                if let data = pickedImageData, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else if let currentImageURL {
                    RemoteImage(urlString: currentImageURL, height: 160)
                } else {
                    RemoteImage(urlString: nil, height: 160)
                }
            }
            .frame(height: 160)
            .frame(maxWidth: .infinity)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: DukesTheme.Radius.card, style: .continuous))

            PhotosPicker(selection: $photoItem, matching: .images) {
                Text("Choose Image")
                    .font(.dukesCaption())
                    .foregroundStyle(DukesTheme.accent)
            }
        }
    }

    private func save() async {
        guard isValid else { return }
        errorMessage = nil
        isSaving = true
        defer { isSaving = false }
        do {
            var imageURL = currentImageURL
            if let data = pickedImageData {
                imageURL = try await StorageService.shared.uploadPartnerImage(data: data)
            }
            let input = PartnerInput(
                name: name.trimmingCharacters(in: .whitespaces),
                category: nilIfBlank(category),
                description: nilIfBlank(description),
                perkDescription: nilIfBlank(perk),
                redemptionInstructions: nilIfBlank(redemption),
                imageURL: imageURL,
                address: nilIfBlank(address)
            )
            if let existing {
                try await PartnerService.shared.updatePartner(id: existing.id, input)
            } else {
                try await PartnerService.shared.createPartner(input)
            }
            onFinished()
            dismiss()
        } catch {
            errorMessage = friendlyMessage(for: error)
        }
    }

    private func delete() async {
        guard let existing else { return }
        errorMessage = nil
        isDeleting = true
        defer { isDeleting = false }
        do {
            try await PartnerService.shared.deletePartner(id: existing.id)
            onFinished()
            dismiss()
        } catch {
            errorMessage = friendlyMessage(for: error)
        }
    }

    private func nilIfBlank(_ s: String) -> String? {
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

#if DEBUG
#Preview {
    PartnerFormView(partner: .preview) {}
}
#endif
