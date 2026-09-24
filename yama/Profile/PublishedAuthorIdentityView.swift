import Foundation
import SwiftUI

func publishedAuthorDisplayName(_ author: GeoJSONPublishedAuthor?) -> String {
    if let displayName = author?.displayName?.trimmingCharacters(in: .whitespacesAndNewlines),
       !displayName.isEmpty {
        return displayName
    }
    if let username = author?.username?.trimmingCharacters(in: .whitespacesAndNewlines),
       !username.isEmpty {
        return "@\(username)"
    }
    return "Yama user"
}

func publishedAuthorUsername(_ author: GeoJSONPublishedAuthor?) -> String? {
    guard let username = author?.username?.trimmingCharacters(in: .whitespacesAndNewlines),
          !username.isEmpty else {
        return nil
    }
    return "@\(username)"
}

func publishedAuthorFallbackText(_ author: GeoJSONPublishedAuthor?) -> String {
    if let displayName = author?.displayName?.trimmingCharacters(in: .whitespacesAndNewlines),
       !displayName.isEmpty {
        return displayName
    }
    if let username = author?.username?.trimmingCharacters(in: .whitespacesAndNewlines),
       !username.isEmpty {
        return username
    }
    return "Yama user"
}

@MainActor
struct PublishedAuthorIdentityView: View {
    let author: GeoJSONPublishedAuthor?
    let secondaryText: String?
    let avatarSize: CGFloat
    let cachedAvatarData: @MainActor @Sendable (String?) -> Data?
    let refreshAvatarData: @MainActor @Sendable (String) async -> Data?
    var onAvatarTap: ((Data) -> Void)? = nil

    @State private var avatarData: Data?

    var body: some View {
        HStack(spacing: 10) {
            ProfileAvatarView(
                data: avatarData,
                fallbackText: publishedAuthorFallbackText(author),
                size: avatarSize
            )
            .overlay {
                if let avatarData, let onAvatarTap {
                    Circle()
                        .fill(.clear)
                        .contentShape(Circle())
                        .onTapGesture {
                            onAvatarTap(avatarData)
                        }
                }
            }

            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: 0)
                Text(publishedAuthorDisplayName(author))
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 2)
                if let secondaryText,
                   !secondaryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(secondaryText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength: 0)
            }
            .frame(height: avatarSize)
        }
        .task(id: author?.avatarPath) {
            guard let path = author?.avatarPath?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !path.isEmpty else {
                avatarData = nil
                return
            }

            if let cached = cachedAvatarData(path) {
                avatarData = cached
                return
            }

            avatarData = nil
            avatarData = await refreshAvatarData(path)
        }
    }
}
