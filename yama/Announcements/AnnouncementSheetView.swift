import MarkdownUI
import SwiftUI

/// Reused by the automatic popup now and announcement history in slice 2.
struct AnnouncementSheetView: View {
    @Bindable var coordinator: AnnouncementCoordinator

    var body: some View {
        VStack(spacing: 0) {
            if let announcement = coordinator.currentAnnouncement {
                HStack(alignment: .top, spacing: 12) {
                    Text(announcement.title)
                        .font(.title2.weight(.semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Button {
                        coordinator.dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.headline)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Dismiss announcement")
                    .disabled(coordinator.isAcknowledging)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)

                Divider()

                ScrollView {
                    Markdown(announcement.bodyMarkdown ?? announcement.summary)
                        .markdownTheme(.gitHub)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(20)
                }
                .id(announcement.id)

                Divider()

                HStack(spacing: 12) {
                    if let message = coordinator.acknowledgementError {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Spacer()
                    }

                    Button(coordinator.hasNext ? "Next" : "Done") {
                        Task { await coordinator.acknowledgeCurrent() }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(coordinator.isAcknowledging)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(coordinator.isAcknowledging)
    }
}
