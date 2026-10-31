import MarkdownUI
import SwiftUI

/// Automatic announcements keep their Next/Done acknowledgement behaviour.
struct AnnouncementSheetView: View {
    @Bindable var coordinator: AnnouncementCoordinator

    var body: some View {
        if let announcement = coordinator.currentAnnouncement {
            AnnouncementDetailSheetView(
                announcement: announcement,
                actionTitle: coordinator.hasNext ? "Next" : "Done",
                onAction: {
                    Task { await coordinator.acknowledgeCurrent() }
                },
                onDismiss: coordinator.dismiss,
                isSaving: coordinator.isAcknowledging,
                errorMessage: coordinator.acknowledgementError
            )
        }
    }
}

/// The same native Markdown sheet is used by Settings history, in read-only mode.
struct AnnouncementDetailSheetView: View {
    let announcement: Announcement
    let actionTitle: String
    let onAction: () -> Void
    let onDismiss: () -> Void
    var isSaving = false
    var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(announcement.title)
                        .font(.title2.weight(.semibold))
                    if let date = announcement.publicationDateLabel {
                        Text(date)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.headline)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss announcement")
                .disabled(isSaving)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)

            Divider()

            ScrollView {
                Markdown(announcement.bodyMarkdown ?? announcement.summary)
                    .markdownTheme(.gitHub)
                    // The GitHub theme hardcodes 16pt at its root.
                    // Override its base style to 18pt, retaining relative
                    // heading sizes and Dynamic Type scaling.
                    .markdownTextStyle(\.text) {
                        FontSize(18)
                        ForegroundColor(.primary)
                        BackgroundColor(.clear)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
            }
            .id(announcement.id)

            Divider()

            HStack(spacing: 12) {
                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Spacer()
                }

                Button(actionTitle, action: onAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(isSaving)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(isSaving)
    }
}
