import Foundation
import Clibgit2

/// 개별 파일의 git 상태 비트 플래그 (`git_status_t` 대응).
public struct GitFileStatus: OptionSet, Equatable, Hashable, Sendable {
    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let indexNew        = GitFileStatus(rawValue: GIT_STATUS_INDEX_NEW.rawValue)
    public static let indexModified   = GitFileStatus(rawValue: GIT_STATUS_INDEX_MODIFIED.rawValue)
    public static let indexDeleted    = GitFileStatus(rawValue: GIT_STATUS_INDEX_DELETED.rawValue)
    public static let indexRenamed    = GitFileStatus(rawValue: GIT_STATUS_INDEX_RENAMED.rawValue)
    public static let indexTypeChange = GitFileStatus(rawValue: GIT_STATUS_INDEX_TYPECHANGE.rawValue)

    public static let workdirNew        = GitFileStatus(rawValue: GIT_STATUS_WT_NEW.rawValue)
    public static let workdirModified   = GitFileStatus(rawValue: GIT_STATUS_WT_MODIFIED.rawValue)
    public static let workdirDeleted    = GitFileStatus(rawValue: GIT_STATUS_WT_DELETED.rawValue)
    public static let workdirTypeChange = GitFileStatus(rawValue: GIT_STATUS_WT_TYPECHANGE.rawValue)
    public static let workdirRenamed    = GitFileStatus(rawValue: GIT_STATUS_WT_RENAMED.rawValue)
    public static let workdirUnreadable = GitFileStatus(rawValue: GIT_STATUS_WT_UNREADABLE.rawValue)

    public static let ignored    = GitFileStatus(rawValue: GIT_STATUS_IGNORED.rawValue)
    public static let conflicted = GitFileStatus(rawValue: GIT_STATUS_CONFLICTED.rawValue)

    public static let stagedMask: GitFileStatus = [
        .indexNew, .indexModified, .indexDeleted, .indexRenamed, .indexTypeChange,
    ]

    public static let workdirMask: GitFileStatus = [
        .workdirNew, .workdirModified, .workdirDeleted, .workdirRenamed, .workdirTypeChange,
    ]

    public var isStaged: Bool {
        !intersection(.stagedMask).isEmpty
    }

    public var isUnstaged: Bool {
        !intersection([.workdirModified, .workdirDeleted, .workdirRenamed, .workdirTypeChange]).isEmpty
    }

    public var isUntracked: Bool {
        contains(.workdirNew)
    }

    public var isDeleted: Bool {
        contains(.indexDeleted) || contains(.workdirDeleted)
    }

    public var isConflicted: Bool {
        contains(.conflicted)
    }
}

/// 파일 하나의 경로와 git 상태.
public struct GitFileChange: Equatable, Sendable {
    /// 저장소 루트(`workdirURL`) 기준 상대 경로.
    public let path: String
    /// 이름 변경(rename) 시 변경 전 상대 경로. 해당 없으면 `nil`.
    public let oldPath: String?
    /// 이 파일에 해당하는 git 상태 플래그 조합.
    public let status: GitFileStatus

    public init(path: String, oldPath: String? = nil, status: GitFileStatus) {
        self.path = path
        self.oldPath = oldPath
        self.status = status
    }
}
