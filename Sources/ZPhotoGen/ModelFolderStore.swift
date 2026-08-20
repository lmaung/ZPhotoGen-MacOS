import Foundation
import ZPhotoGenKit

/// Remembers the user's chosen model folder across launches.
///
/// A plain path would not survive sandboxing and would break the moment the
/// folder moved, so the bookmark is security-scoped. The app is not sandboxed
/// today, but bookmarks cost nothing now and are painful to retrofit later.
@MainActor
final class ModelFolderStore {
    private static let defaultsKey = "modelFolderBookmark"

    private(set) var accessedURL: URL?

    /// Resolves the remembered folder, if there is one and it still exists.
    func restore() -> URL? {
        guard let data = UserDefaults.standard.data(forKey: Self.defaultsKey) else { return nil }

        var isStale = false
        guard let url = try? URL(
            resolvingBookmarkData: data,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) else {
            UserDefaults.standard.removeObject(forKey: Self.defaultsKey)
            return nil
        }

        // A stale bookmark still resolves; re-save so it does not decay further.
        if isStale { remember(url) }

        guard url.startAccessingSecurityScopedResource() else { return nil }
        accessedURL = url
        return url
    }

    func remember(_ url: URL) {
        guard let data = try? url.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        ) else { return }
        UserDefaults.standard.set(data, forKey: Self.defaultsKey)
    }

    /// Takes access to a newly chosen folder, releasing any previous one.
    func adopt(_ url: URL) {
        releaseAccess()
        if url.startAccessingSecurityScopedResource() {
            accessedURL = url
        }
        remember(url)
    }

    func releaseAccess() {
        accessedURL?.stopAccessingSecurityScopedResource()
        accessedURL = nil
    }
}
