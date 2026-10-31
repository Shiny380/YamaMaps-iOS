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

    @State private var hasContentBelow = false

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
                    // Use an 18pt base while preserving GitHub block styles,
                    // relative heading sizes and Dynamic Type scaling.
                    .markdownTheme(.gitHub.text {
                        FontSize(18)
                        ForegroundColor(.primary)
                        BackgroundColor(.clear)
                    })
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
            }
            .scrollIndicators(.visible, axes: .vertical)
            .scrollIndicatorsFlash(onAppear: true)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                // Only show the hint when there is content below the viewport.
                // The small tolerance prevents a fade from lingering at the end.
                geometry.visibleRect.maxY < geometry.contentSize.height - 2
            } action: { _, canScrollDown in
                hasContentBelow = canScrollDown
            }
            .overlay(alignment: .bottom) {
                if hasContentBelow {
                    LinearGradient(
                        colors: [
                            Color(uiColor: .systemBackground).opacity(0),
                            Color(uiColor: .systemBackground)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 28)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .id(announcement.id)
            .onChange(of: announcement.id) { _, _ in
                hasContentBelow = false
            }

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
