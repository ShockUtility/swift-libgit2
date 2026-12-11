import AppKit
import Foundation
import SwiftLibGit2

struct FinderItem: Identifiable, Hashable {
    let id: String
    let url: URL
    let name: String
    let isDirectory: Bool
    let isHidden: Bool
    let size: Int64?
    let modificationDate: Date?
    let kindDescription: String
    let isDeletedPlaceholder: Bool
    let gitMark: GitFileMark?
    let gitChange: GitFileChange?
    let gitTooltip: String?
    /// 현재 열려 있는 저장소 내부 하위 폴더에 변경된 파일이 있을 때의 집계.
    let folderAggregate: FolderGitAggregate?
    /// 이 폴더 자체가 독립적인 git 저장소일 때의 요약 (비동기 로드).
    var repoSummary: GitStatusSummary?

    var repoBadge: String? {
        repoSummary?.badgeText
    }

    var hasGitActivity: Bool {
        gitMark != nil || folderAggregate != nil || (repoSummary?.isDirty == true)
    }

    var icon: NSImage {
        if isDeletedPlaceholder {
            return NSImage(systemSymbolName: "doc.badge.minus", accessibilityDescription: "Deleted file")
                ?? NSWorkspace.shared.icon(for: .data)
        }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    var formattedDate: String {
        guard let modificationDate else { return isDeletedPlaceholder ? "Deleted" : "—" }
        return Self.dateFormatter.string(from: modificationDate)
    }

    var formattedSize: String {
        if isDeletedPlaceholder || isDirectory { return "—" }
        guard let size else { return "—" }
        return Self.byteFormatter.string(fromByteCount: size)
    }

    var statusSortRank: Int {
        if let mark = gitMark { return mark.priority }
        if let agg = folderAggregate { return 10 + agg.dominantMark.priority }
        if repoSummary != nil { return 20 }
        return 100
    }

    var sizeSortValue: Int64 {
        isDirectory ? -1 : (size ?? -1)
    }

    var dateSortValue: TimeInterval {
        modificationDate?.timeIntervalSince1970 ?? 0
    }

    static func == (lhs: FinderItem, rhs: FinderItem) -> Bool {
        lhs.id == rhs.id
            && lhs.repoSummary == rhs.repoSummary
            && lhs.gitMark == rhs.gitMark
            && lhs.folderAggregate == rhs.folderAggregate
            && lhs.modificationDate == rhs.modificationDate
            && lhs.size == rhs.size
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    private static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()
}

struct SidebarLocation: Identifiable, Hashable {
    let id: String
    let title: String
    let systemImage: String
    let url: URL
}

enum RepoStatusBanner: Equatable {
    case notARepository
    case repository(
        rootURL: URL?,
        label: String,
        summary: GitStatusSummary?,
        isDetached: Bool,
        isEmptyRepo: Bool,
        changeCount: Int,
        errorNote: String?
    )
}
