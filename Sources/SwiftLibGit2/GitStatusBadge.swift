import Foundation

/// 폴더 URL 하나로 배지 정보를 얻는 편의 API.
///
/// ```swift
/// if let summary = GitStatusBadge.summary(forFolder: folderURL) {
///     row.gitBadge = summary.badgeText   // nil 이면 배지 숨김
/// }
/// ```
public enum GitStatusBadge {
    /// 그 폴더가 git 저장소일 때만 요약을 돌려준다. 하위 폴더 탐색 없이 그 폴더만 본다.
    ///
    /// 저장소가 아니거나 상태를 읽지 못하면 `nil`.
    public static func summary(forFolder url: URL) -> GitStatusSummary? {
        guard let repository = try? GitRepository(url: url) else { return nil }
        defer { repository.close() }
        return try? repository.snapshot()
    }

    /// 그 폴더 자체가 git 저장소인지.
    public static func isRepository(at url: URL) -> Bool {
        guard let repository = try? GitRepository(url: url) else { return false }
        repository.close()
        return true
    }
}
