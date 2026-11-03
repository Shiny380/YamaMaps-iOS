import SwiftUI

/// Settings -> Previous Announcements. Rows are newest first and load more
/// as the last visible row appears; cached rows remain readable offline.
@MainActor
struct AnnouncementHistoryView: View {
    @State private var history: AnnouncementHistoryController
    @State private var selectedAnnouncement: Announcement?

    init(userID: String) {
        _history = State(initialValue: AnnouncementHistoryController(userID: userID))
    }

    var body: some View {
        List {
            ForEach(history.announcements) { announcement in
                Button {
                    selectedAnnouncement = announcement
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(announcement.title)
                                .font(.headline)
                                .foregroundStyle(.primary)
                            if let date = announcement.publicationDateLabel {
                                Text(date)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            Text(announcement.summary)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            if history.hasMore && history.errorMessage == nil {
                // Keep the footer mounted while loading: removing it would
                // cancel the pagination task before the request completes.
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
                .listRowSeparator(.hidden)
                .task(id: history.nextPageID) {
                    await history.loadMore()
                }
            } else if history.isLoading {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
                .listRowSeparator(.hidden)
            } else if let errorMessage = history.errorMessage {
                VStack(alignment: .center, spacing: 8) {
                    Text(errorMessage)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button("Retry") {
                        Task { await history.retry() }
                    }
                }
                .frame(maxWidth: .infinity)
                .listRowSeparator(.hidden)
            } else if history.announcements.isEmpty {
                Text("No previous announcements")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .listRowSeparator(.hidden)
            }
        }
        .navigationTitle("Previous Announcements")
        .navigationBarTitleDisplayMode(.inline)
        .task { await history.start() }
        .sheet(item: $selectedAnnouncement) { announcement in
            AnnouncementDetailSheetView(
                announcement: announcement,
                actionTitle: "Close",
                onAction: { selectedAnnouncement = nil },
                onDismiss: { selectedAnnouncement = nil }
            )
        }
    }
}
