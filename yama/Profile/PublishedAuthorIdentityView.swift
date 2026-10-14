import Foundation
import SwiftUI

private struct PublicProfileRepositoryEnvironmentKey: EnvironmentKey {
    static let defaultValue: (any ProfileDataRepository)? = nil
}

extension EnvironmentValues {
    var publicProfileRepository: (any ProfileDataRepository)? {
        get { self[PublicProfileRepositoryEnvironmentKey.self] }
        set { self[PublicProfileRepositoryEnvironmentKey.self] = newValue }
    }
}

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

    @Environment(\.publicProfileRepository) private var publicProfileRepository
    @State private var avatarData: Data?
    @State private var isProfilePresented = false

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if canPresentProfile {
                    ProfileAvatarView(
                        data: avatarData,
                        fallbackText: publishedAuthorFallbackText(author),
                        size: avatarSize
                    )
                    .contentShape(Circle())
                    .highPriorityGesture(
                        TapGesture().onEnded {
                            isProfilePresented = true
                        }
                    )
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint("Shows this user's profile")
                } else {
                    ProfileAvatarView(
                        data: avatarData,
                        fallbackText: publishedAuthorFallbackText(author),
                        size: avatarSize
                    )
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
        .sheet(isPresented: $isProfilePresented) {
            if let author, let publicProfileRepository {
                PublicProfileSheetView(
                    userID: author.userID,
                    repository: publicProfileRepository
                )
            }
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

    private var canPresentProfile: Bool {
        guard publicProfileRepository != nil, let author else {
            return false
        }
        let displayName = author.displayName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let username = author.username?.trimmingCharacters(in: .whitespacesAndNewlines)
        return displayName?.isEmpty == false || username?.isEmpty == false
    }
}
