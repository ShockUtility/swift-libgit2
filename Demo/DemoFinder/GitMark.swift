import SwiftUI
import SwiftLibGit2

enum GitFileMark: String, CaseIterable {
    case added = "A"
    case modified = "M"
    case untracked = "N"
    case deleted = "D"
    case renamed = "R"
    case conflicted = "!"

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

    static func tooltip(for change: GitFileChange) -> String {
        var parts: [String] = []
        let status = change.status
        if status.contains(.conflicted) { parts.append("Conflicted") }
        if status.contains(.indexNew) { parts.append("Added (Staged)") }
        if status.contains(.indexModified) { parts.append("Modified (Staged)") }
        if status.contains(.indexDeleted) { parts.append("Deleted (Staged)") }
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
        if status.contains(.workdirRenamed) {
            if let oldPath = change.oldPath {
                parts.append("Renamed from \(oldPath) (Working Tree)")
            } else {
                parts.append("Renamed (Working Tree)")
            }
        }
        if parts.isEmpty {
            return "Git status: \(status.rawValue)"
        }
        return parts.joined(separator: " • ")
    }
}
