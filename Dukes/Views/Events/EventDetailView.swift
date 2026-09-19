//
//  EventDetailView.swift
//  Dukes
//
//  Full event detail: info, RSVP control, and a gallery of past-event photos.
//

import SwiftUI

struct EventDetailView: View {
    @Environment(SessionViewModel.self) private var session
    @Environment(\.openURL) private var openURL
    @State private var vm: EventDetailViewModel

    init(event: Event) {
        _vm = State(initialValue: EventDetailViewModel(event: event))
    }

    private var event: Event { vm.event }
    private var viewerIsAdmin: Bool { session.profile?.isAdmin == true }
    /// Members only see the list when the admin made it public for this event;
    /// admins always see it (the RPC enforces the same rule).
    private var showsAttendees: Bool { event.rsvpListPublic || viewerIsAdmin }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DukesTheme.Spacing.lg) {
                RemoteImage(urlString: event.coverImageURL, height: 220)

                VStack(alignment: .leading, spacing: DukesTheme.Spacing.sm) {
                    Text(event.title)
                        .font(.dukesTitle())
                        .foregroundStyle(DukesTheme.textPrimary)

                    Label(event.startsAt.formatted(date: .complete, time: .shortened), systemImage: "clock")
                        .font(.dukesCaption())
                        .foregroundStyle(DukesTheme.textSecondary)
                    if let location = event.location, !location.isEmpty {
                        Label(location, systemImage: "mappin.and.ellipse")
                            .font(.dukesCaption())
                            .foregroundStyle(DukesTheme.textSecondary)
                    }
                    if let dress = event.dressCode, !dress.isEmpty {
                        Label("Dress: \(dress)", systemImage: "tshirt")
                            .font(.dukesCaption())
                            .foregroundStyle(DukesTheme.textSecondary)
                    }
                    if let link = event.link {
                        Button {
                            openURL(link)
                        } label: {
                            HStack(spacing: DukesTheme.Spacing.xs) {
                                Image(systemName: "link")
                                Text(link.host ?? "Open link")
                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            .font(.dukesCaption())
                            .foregroundStyle(DukesTheme.accent)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if vm.isUpcoming {
                    rsvpControl
                }

                if let description = event.description, !description.isEmpty {
                    VStack(alignment: .leading, spacing: DukesTheme.Spacing.sm) {
                        Text("About").sectionHeaderStyle()
                        Text(description)
                            .font(.dukesBody())
                            .foregroundStyle(DukesTheme.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                if showsAttendees {
                    attendeeList
                }

                if !vm.photos.isEmpty {
                    photoGallery
                }

                if let error = vm.errorMessage {
                    Text(error)
                        .font(.dukesCaption())
                        .foregroundStyle(DukesTheme.error)
                }
            }
            .padding(.horizontal, DukesTheme.Spacing.lg)
            .padding(.vertical, DukesTheme.Spacing.md)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dukesBackground()
        .navigationTitle(event.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(DukesTheme.background, for: .navigationBar)
        .task { await vm.load(profileId: session.profile?.id) }
    }

    private var rsvpControl: some View {
        VStack(alignment: .leading, spacing: DukesTheme.Spacing.sm) {
            HStack {
                Text("Will you attend?").sectionHeaderStyle()
                Spacer()
                if vm.isSavingRSVP {
                    ProgressView().tint(DukesTheme.accent).scaleEffect(0.8)
                }
            }
            HStack(spacing: DukesTheme.Spacing.sm) {
                ForEach(RSVPStatus.allCases) { status in
                    rsvpButton(status)
                }
            }
        }
    }

    private func rsvpButton(_ status: RSVPStatus) -> some View {
        let isSelected = vm.myStatus == status
        return Button {
            guard let profileId = session.profile?.id else { return }
            Task { await vm.setRSVP(status, profileId: profileId) }
        } label: {
            VStack(spacing: DukesTheme.Spacing.xs) {
                Image(systemName: status.systemImage)
                    .font(.system(size: 18, weight: .regular))
                Text(status.label)
                    .font(.system(size: 13, weight: .medium))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, DukesTheme.Spacing.md)
            .foregroundStyle(isSelected ? DukesTheme.background : DukesTheme.textPrimary)
            .background(isSelected ? DukesTheme.accent : DukesTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: DukesTheme.Radius.control, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: DukesTheme.Radius.control, style: .continuous)
                    .strokeBorder(DukesTheme.border, lineWidth: isSelected ? 0 : 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(vm.isSavingRSVP)
    }

    /// Who has answered. Visible to every approved member.
    @ViewBuilder
    private var attendeeList: some View {
        VStack(alignment: .leading, spacing: DukesTheme.Spacing.md) {
            HStack(spacing: DukesTheme.Spacing.sm) {
                Text("Who's Coming").sectionHeaderStyle()
                if !event.rsvpListPublic {
                    Label("Admins only", systemImage: "lock")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(DukesTheme.textTertiary)
                }
            }

            if vm.attendees.isEmpty {
                Text("No responses yet.")
                    .font(.dukesCaption())
                    .foregroundStyle(DukesTheme.textTertiary)
            } else {
                ForEach(RSVPStatus.allCases) { status in
                    let group = vm.attendees(for: status)
                    if !group.isEmpty {
                        VStack(alignment: .leading, spacing: DukesTheme.Spacing.sm) {
                            HStack(spacing: DukesTheme.Spacing.xs) {
                                Image(systemName: status.systemImage)
                                Text("\(status.label) · \(group.count)")
                            }
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(status == .going ? DukesTheme.accent : DukesTheme.textSecondary)

                            ForEach(group) { attendee in
                                HStack(spacing: DukesTheme.Spacing.sm) {
                                    AvatarView(
                                        urlString: attendee.photoURL,
                                        fallbackInitial: attendee.displayName,
                                        size: 30
                                    )
                                    Text(attendee.displayName)
                                        .font(.dukesBody())
                                        .foregroundStyle(DukesTheme.textPrimary)
                                    Spacer()
                                    if let number = attendee.memberNumber {
                                        Text(String(format: "No. %03d", number))
                                            .font(.system(size: 11))
                                            .tracking(1)
                                            .foregroundStyle(DukesTheme.textTertiary)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var photoGallery: some View {
        VStack(alignment: .leading, spacing: DukesTheme.Spacing.sm) {
            Text("Gallery").sectionHeaderStyle()
            LazyVGrid(columns: [GridItem(.flexible(), spacing: DukesTheme.Spacing.sm),
                                GridItem(.flexible(), spacing: DukesTheme.Spacing.sm)],
                      spacing: DukesTheme.Spacing.sm) {
                ForEach(vm.photos) { photo in
                    RemoteImage(urlString: photo.imageURL, height: 120, cornerRadius: DukesTheme.Radius.control)
                }
            }
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        EventDetailView(event: .preview)
    }
    .environment(SessionViewModel(previewRoute: .approved, profile: .preview))
}
#endif
