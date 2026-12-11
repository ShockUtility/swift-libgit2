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
    let isDeletedPlaceholder: Bool
    let gitMark: GitFileMark?
    let gitTooltip: String?
    var repoBadge: String?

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
        if isDeletedPlaceholder { return "—" }
        if isDirectory { return "—" }
        guard let size else { return "—" }
        return Self.byteFormatter.string(fromByteCount: size)
    }

    static func == (lhs: FinderItem, rhs: FinderItem) -> Bool {
        lhs.id == rhs.id
            && lhs.repoBadge == rhs.repoBadge
            && lhs.gitMark == rhs.gitMark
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
    case repository(label: String, isDetached: Bool, isEmptyRepo: Bool, changeCount: Int, errorNote: String?)
}
