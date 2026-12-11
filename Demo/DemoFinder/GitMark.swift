import SwiftUI
import SwiftLibGit2

/// 파일 행에 표시하는 단일 Git 상태 마크.
enum GitFileMark: String, CaseIterable, Identifiable {
    case conflicted = "!"
    case deleted = "D"
    case added = "A"
    case renamed = "R"
    case modified = "M"
    case untracked = "N"

    var id: String { rawValue }

    /// 폴더 집계 및 정렬 시 우선순위 (낮을수록 높은 우선순위).
    var priority: Int {
        switch self {
        case .conflicted: return 0
        case .deleted: return 1
        case .added: return 2
        case .renamed: return 3
        case .modified: return 4
        case .untracked: return 5
        }
    }

    var color: Color {
        switch self {
        case .added:
            return Color(red: 0.16, green: 0.65, blue: 0.27)
        case .untracked:
            return Color(red: 0.13, green: 0.58, blue: 0.38)
        case .modified:
            return Color(red: 0.88, green: 0.49, blue: 0.08)
        case .deleted:
            return Color(red: 0.84, green: 0.22, blue: 0.22)
        case .renamed:
            return Color(red: 0.17, green: 0.48, blue: 0.88)
        case .conflicted:
            return Color(red: 0.58, green: 0.26, blue: 0.84)
        }
    }

    var title: String {
        switch self {
        case .added: return "Added (Staged)"
        case .modified: return "Modified"
        case .untracked: return "Untracked (New File)"
        case .deleted: return "Deleted"
        case .renamed: return "Renamed"
        case .conflicted: return "Conflicted"
        }
    }

    var shortLabel: String {
        switch self {
        case .added: return "Added"
        case .modified: return "Modified"
        case .untracked: return "Untracked"
        case .deleted: return "Deleted"
        case .renamed: return "Renamed"
        case .conflicted: return "Conflicted"
        }
    }

    static func from(status: GitFileStatus) -> GitFileMark? {
        if status.contains(.conflicted) { return .conflicted }
        if status.contains(.indexNew) { return .added }
        if status.contains(.indexRenamed) || status.contains(.workdirRenamed) { return .renamed }
        if status.contains(.indexDeleted) || status.contains(.workdirDeleted) { return .deleted }
        if status.contains(.indexModified)
            || status.contains(.workdirModified)
            || status.contains(.indexTypeChange)
            || status.contains(.workdirTypeChange)
        {
            return .modified
        }
        if status.contains(.workdirNew) { return .untracked }
        return nil
    }

    static func detailFlags(for change: GitFileChange) -> [String] {
        var parts: [String] = []
        let status = change.status
        if status.contains(.conflicted) { parts.append("Conflicted") }
        if status.contains(.indexNew) { parts.append("Added (Staged)") }
        if status.contains(.indexModified) { parts.append("Modified (Staged)") }
        if status.contains(.indexDeleted) { parts.append("Deleted (Staged)") }
        if status.contains(.indexTypeChange) { parts.append("Type Changed (Staged)") }
        if status.contains(.indexRenamed) {
            if let oldPath = change.oldPath {
                parts.append("Renamed from \(oldPath) (Staged)")
            } else {
                parts.append("Renamed (Staged)")
            }
        }
        if status.contains(.workdirNew) { parts.append("Untracked (New File)") }
        if status.contains(.workdirModified) { parts.append("Modified (Working Tree)") }
        if status.contains(.workdirDeleted) { parts.append("Deleted (Working Tree)") }
        if status.contains(.workdirTypeChange) { parts.append("Type Changed (Working Tree)") }
        if status.contains(.workdirRenamed) {
            if let oldPath = change.oldPath {
                parts.append("Renamed from \(oldPath) (Working Tree)")
            } else {
                parts.append("Renamed (Working Tree)")
            }
        }
        return parts
    }

    static func tooltip(for change: GitFileChange) -> String {
        let parts = detailFlags(for: change)
        if parts.isEmpty {
            return "Git status: \(change.status.rawValue)"
        }
        return parts.joined(separator: " • ")
    }
}

/// 현재 저장소 내부 하위 폴더에 포함된 변경 파일 집계.
struct FolderGitAggregate: Equatable, Hashable, Sendable {
    let dominantMark: GitFileMark
    let changedCount: Int
    let countsByMark: [GitFileMark: Int]

    var tooltip: String {
        let breakdown = GitFileMark.allCases
            .compactMap { mark -> String? in
                guard let count = countsByMark[mark], count > 0 else { return nil }
                return "\(mark.shortLabel): \(count)"
            }
            .joined(separator: ", ")
        return "\(changedCount) changed item\(changedCount == 1 ? "" : "s") inside (\(breakdown))"
    }
}
