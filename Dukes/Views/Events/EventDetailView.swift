//
//  EventDetailView.swift
//  Dukes
//
//  Full event detail: info, RSVP control, and a gallery of past-event photos.
//  Events with a limit show the spots left; once full, Going becomes Join
//  Waitlist and the server keeps the line (0018). Admins can move attendees
//  between Going and the waitlist from Who's Coming.
//

import SwiftUI

struct EventDetailView: View {
    @Environment(SessionViewModel.self) private var session
    @Environment(\.openURL) private var openURL
    @State private var vm: EventDetailViewModel
    /// The attendee whose RSVP an admin is about to remove (confirmation).
    @State private var attendeeToRemove: EventAttendee?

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

                    Label(event.scheduleText, systemImage: "clock")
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
        .confirmationDialog(
            "Remove \(attendeeToRemove?.displayName ?? "this member")'s RSVP?",
            isPresented: Binding(
                get: { attendeeToRemove != nil },
                set: { if !$0 { attendeeToRemove = nil } }
            ),
            titleVisibility: .visible,
            presenting: attendeeToRemove
        ) { attendee in
            Button("Remove RSVP", role: .destructive) {
                Task { await vm.adminSetRSVP(attendee, to: nil) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { attendee in
            if attendee.rsvpStatus == .going && vm.hasCapacity {
                Text("They can RSVP again. If anyone is on the waitlist, the first in line takes the spot.")
            } else {
                Text("They can RSVP again.")
            }
        }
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
                // Only the member's choices; the waitlist is never a button.
                ForEach(RSVPStatus.memberChoices) { status in
                    rsvpButton(status)
                }
            }

            if let capacityText = vm.summary?.capacityText {
                Label(capacityText, systemImage: "person.2")
                    .font(.dukesCaption())
                    .foregroundStyle(vm.isFull ? DukesTheme.gold : DukesTheme.textSecondary)
            }

            if vm.myStatus == .waitlist {
                VStack(alignment: .leading, spacing: 2) {
                    Label(
                        vm.myWaitlistPosition.map { "You're #\($0) on the waitlist" } ?? "You're on the waitlist",
                        systemImage: "hourglass"
                    )
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(DukesTheme.accent)
                    Text("If a spot opens, you'll move up to Going automatically. Choose Can't Go to leave the waitlist.")
                        .font(.dukesCaption())
                        .foregroundStyle(DukesTheme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, DukesTheme.Spacing.xs)
            }
        }
    }

    /// The Going button reads Join Waitlist on a full event (unless the
    /// member is already going), and On Waitlist once they're on it.
    private func buttonContent(for status: RSVPStatus) -> (title: String, systemImage: String) {
        guard status == .going else { return (status.label, status.systemImage) }
        if vm.myStatus == .waitlist { return ("On Waitlist", RSVPStatus.waitlist.systemImage) }
        if vm.myStatus != .going, vm.isFull { return ("Join Waitlist", RSVPStatus.waitlist.systemImage) }
        return (status.label, status.systemImage)
    }

    private func rsvpButton(_ status: RSVPStatus) -> some View {
        // The waitlist shows on the Going button.
        let isSelected = vm.myStatus == status || (status == .going && vm.myStatus == .waitlist)
        let content = buttonContent(for: status)
        return Button {
            guard let profileId = session.profile?.id else { return }
            Task { await vm.setRSVP(status, profileId: profileId) }
        } label: {
            VStack(spacing: DukesTheme.Spacing.xs) {
                Image(systemName: content.systemImage)
                    .font(.system(size: 18, weight: .regular))
                Text(content.title)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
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
                // Going, then the waitlist in line order, then the rest.
                ForEach(RSVPStatus.listOrder) { status in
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
                                attendeeRow(attendee)
                            }
                        }
                    }
                }
            }
        }
    }

    private func attendeeRow(_ attendee: EventAttendee) -> some View {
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
            if viewerIsAdmin && vm.isUpcoming {
                if vm.updatingAttendees.contains(attendee.id) {
                    ProgressView()
                        .tint(DukesTheme.accent)
                        .scaleEffect(0.7)
                        .frame(width: 32, height: 28)
                } else {
                    attendeeMenu(attendee)
                }
            }
        }
    }

    /// Admin-only: move an attendee between Going and the waitlist, or
    /// remove their RSVP. Going works even when the event is full (hosts).
    private func attendeeMenu(_ attendee: EventAttendee) -> some View {
        Menu {
            if attendee.rsvpStatus != .going {
                Button {
                    Task { await vm.adminSetRSVP(attendee, to: .going) }
                } label: {
                    Label("Move to Going", systemImage: RSVPStatus.going.systemImage)
                }
            }
            // Only when it would stick (a limited event that's full).
            if vm.canMoveToWaitlist(attendee) {
                Button {
                    Task { await vm.adminSetRSVP(attendee, to: .waitlist) }
                } label: {
                    Label("Move to Waitlist", systemImage: RSVPStatus.waitlist.systemImage)
                }
            }
            Button(role: .destructive) {
                attendeeToRemove = attendee
            } label: {
                Label("Remove RSVP", systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(DukesTheme.textTertiary)
                .frame(width: 32, height: 28)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Manage \(attendee.displayName)'s RSVP")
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
