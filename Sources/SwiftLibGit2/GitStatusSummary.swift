import Foundation

/// 폴더 하나의 git 상태 요약. 파인더 배지에 쓸 최소 정보만 담는다.
public struct GitStatusSummary: Equatable, Sendable {
    /// 현재 HEAD 브랜치 이름. detached HEAD 이거나 커밋이 없으면 `nil`.
    public var branch: String?
    /// upstream 대비 앞선 커밋 수 (upstream 이 없으면 0).
    public var ahead: Int
    /// upstream 대비 뒤진 커밋 수 (upstream 이 없으면 0).
    public var behind: Int
    /// index(=staged)에 올라간 변경 파일 수.
    public var staged: Int
    /// 워킹트리 변경 파일 수 (untracked 포함).
    public var changed: Int
    /// 충돌 상태 파일 수.
    public var conflicted: Int

    public init(
        branch: String? = nil,
        ahead: Int = 0,
        behind: Int = 0,
        staged: Int = 0,
        changed: Int = 0,
        conflicted: Int = 0
    ) {
        self.branch = branch
        self.ahead = ahead
        self.behind = behind
        self.staged = staged
        self.changed = changed
        self.conflicted = conflicted
    }

    /// 커밋되지 않은 변경이 있는지.
    public var isDirty: Bool {
        staged > 0 || changed > 0 || conflicted > 0
    }

    /// 배지 문구. 예: `"main ↑1 ↓2 *3"`, `"main"`, `"*3"`.
    /// 저장소가 아니거나 보여줄 것이 없으면 `nil` (배지를 숨긴다).
    public var badgeText: String? {
        guard branch != nil || isDirty else { return nil }
        var parts: [String] = []
        if let branch { parts.append(branch) }
        if ahead > 0 { parts.append("↑\(ahead)") }
        if behind > 0 { parts.append("↓\(behind)") }
        if conflicted > 0 {
            parts.append("!\(conflicted)")
        } else if isDirty {
            parts.append("*\(staged + changed)")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }
}

/// upstream 대비 앞선/뒤진 커밋 수.
public struct GitAheadBehind: Equatable, Sendable {
    public var ahead: Int
    public var behind: Int

    public init(ahead: Int = 0, behind: Int = 0) {
        self.ahead = ahead
        self.behind = behind
    }
}
