import Foundation
import Clibgit2

/// 로컬 git 저장소 하나를 감싼 얇은 핸들.
///
/// 네트워크 동작(clone/fetch/push)은 지원하지 않는다. 이 패키지는 폴더의 상태 배지를
/// 읽는 용도로만 쓰이므로 HTTPS/SSH 전송을 켜지 않고 빌드된다.
///
/// ```swift
/// let repo = try GitRepository(url: folderURL)
/// defer { repo.close() }
/// let summary = try repo.snapshot()
/// print(summary.badgeText ?? "-")
/// ```
public final class GitRepository {
    private let handle: OpaquePointer
    private var isClosed = false

    /// 폴더 하나를 저장소로 연다.
    ///
    /// - Parameters:
    ///   - url: 저장소 작업 폴더(또는 bare 저장소 경로)의 파일 URL.
    ///   - searchParentDirectories: `true` 면 상위 폴더로 거슬러 올라가며 저장소를 찾는다.
    ///     파인더 행 배지처럼 "그 폴더 자체가 저장소인가"만 볼 때는 `false`.
    /// - Throws: 저장소가 아니거나 열 수 없으면 `GitError`.
    public init(url: URL, searchParentDirectories: Bool = false) throws {
        guard url.isFileURL else {
            throw GitError(
                code: GIT_EINVALIDSPEC.rawValue,
                message: "파일 URL 이 아니다: \(url.absoluteString)",
                operation: "GitRepository.init"
            )
        }

        LibGit2.initialize()

        var repo: OpaquePointer?
        let flags: UInt32 = searchParentDirectories ? 0 : GIT_REPOSITORY_OPEN_NO_SEARCH.rawValue
        let code = git_repository_open_ext(&repo, url.path, flags, nil)
        guard code == 0, let repo else {
            throw GitError.last(operation: "git_repository_open_ext", code: code)
        }

        self.handle = repo
    }

    deinit {
        if !isClosed {
            git_repository_free(handle)
            isClosed = true
        }
    }

    /// 저장소 핸들을 해제한다. 여러 번 불러도 안전하다. `deinit` 에서도 호출된다.
    public func close() {
        guard !isClosed else { return }
        git_repository_free(handle)
        isClosed = true
    }

    /// 작업 폴더 경로. bare 저장소면 `nil`.
    public var workdirURL: URL? {
        guard let path = git_repository_workdir(handle) else { return nil }
        return URL(fileURLWithPath: String(cString: path), isDirectory: true)
    }

    /// 실제 git 디렉터리 경로 (libgit2 가 주는 대로 끝에 `/` 가 붙는다).
    ///
    /// 일반 저장소면 `<workdir>/.git/` 이고, worktree 면 `.git` 파일이 가리키는
    /// `<main>/.git/worktrees/<name>/` 이다. worktree 에서 `.git/index`·`HEAD`
    /// 변경을 감시하려면 이 경로를 봐야 한다.
    public var gitDirectoryURL: URL? {
        guard let path = git_repository_path(handle) else { return nil }
        return URL(fileURLWithPath: String(cString: path), isDirectory: true)
    }

    /// 공통 디렉터리 경로 (끝에 `/` 가 붙는다). worktree 면 메인 저장소의 `.git/`,
    /// 일반 저장소면 `gitDirectoryURL` 과 같다. `refs/`·`packed-refs` 는 여기에 있다.
    public var commonDirectoryURL: URL? {
        guard let path = git_repository_commondir(handle) else { return nil }
        return URL(fileURLWithPath: String(cString: path), isDirectory: true)
    }

    /// 커밋이 하나도 없는(unborn) HEAD 상태인지. `git init` 직후가 여기에 해당한다.
    public var isHeadUnborn: Bool {
        git_repository_head_unborn(handle) == 1
    }

    /// HEAD 가 붙어 있는 브랜치 이름. detached HEAD 이거나 커밋이 하나도 없으면 `nil`.
    public var headBranchName: String? {
        guard let head = headReference() else { return nil }
        defer { git_reference_free(head) }
        guard git_reference_is_branch(head) == 1,
              let name = git_reference_shorthand(head) else { return nil }
        return String(cString: name)
    }

    /// HEAD 가 detached 상태인지.
    public var isHeadDetached: Bool {
        git_repository_head_detached(handle) == 1
    }

    /// index·워킹트리 상태를 센다. `branch` 는 HEAD 브랜치 이름으로 채워진다.
    ///
    /// - Parameters:
    ///   - includeUntracked: untracked 파일을 `changed` 에 포함할지.
    ///   - recurseUntrackedDirectories: untracked 폴더 안의 파일까지 셀지.
    ///     큰 폴더가 있으면 끄는 편이 빠르다(폴더 하나를 1개로 센다).
    public func status(
        includeUntracked: Bool = true,
        recurseUntrackedDirectories: Bool = true
    ) throws -> GitStatusSummary {
        var options = git_status_options()
        let initCode = git_status_options_init(&options, UInt32(GIT_STATUS_OPTIONS_VERSION))
        guard initCode == 0 else {
            throw GitError.last(operation: "git_status_options_init", code: initCode)
        }

        options.show = GIT_STATUS_SHOW_INDEX_AND_WORKDIR
        var flags: UInt32 = GIT_STATUS_OPT_EXCLUDE_SUBMODULES.rawValue
        if includeUntracked {
            flags |= GIT_STATUS_OPT_INCLUDE_UNTRACKED.rawValue
            if recurseUntrackedDirectories {
                flags |= GIT_STATUS_OPT_RECURSE_UNTRACKED_DIRS.rawValue
            }
        }
        options.flags = flags

        var list: OpaquePointer?
        let code = git_status_list_new(&list, handle, &options)
        guard code == 0, let list else {
            throw GitError.last(operation: "git_status_list_new", code: code)
        }
        defer { git_status_list_free(list) }

        var summary = GitStatusSummary(branch: headBranchName)
        let count = git_status_list_entrycount(list)
        guard count > 0 else { return summary }

        for index in 0..<count {
            guard let entry = git_status_byindex(list, index) else { continue }
            let status = entry.pointee.status.rawValue
            if status & GIT_STATUS_CONFLICTED.rawValue != 0 {
                summary.conflicted += 1
            }
            if status & Self.indexMask != 0 {
                summary.staged += 1
            }
            if status & Self.workdirMask != 0 {
                summary.changed += 1
            }
        }
        return summary
    }

    /// upstream 이 설정된 브랜치에서만 앞선/뒤진 커밋 수를 센다. upstream 이 없으면 `nil`.
    public func aheadBehind() throws -> GitAheadBehind? {
        guard let head = headReference() else { return nil }
        defer { git_reference_free(head) }
        guard git_reference_is_branch(head) == 1 else { return nil }

        var upstream: OpaquePointer?
        let upstreamCode = git_branch_upstream(&upstream, head)
        if upstreamCode != 0 {
            // GIT_ENOTFOUND: upstream 미설정. 오류 상태만 비우고 조용히 넘어간다.
            git_error_clear()
            return nil
        }
        guard let upstream else { return nil }
        defer { git_reference_free(upstream) }

        guard let localOid = git_reference_target(head),
              let upstreamOid = git_reference_target(upstream) else { return nil }

        var ahead: Int = 0
        var behind: Int = 0
        let code = git_graph_ahead_behind(&ahead, &behind, handle, localOid, upstreamOid)
        guard code == 0 else {
            throw GitError.last(operation: "git_graph_ahead_behind", code: code)
        }
        return GitAheadBehind(ahead: ahead, behind: behind)
    }

    /// 배지에 필요한 것을 한 번에 모은다: 브랜치 이름, 변경 개수, ahead/behind.
    ///
    /// ahead/behind 계산이 실패해도 상태 개수는 그대로 돌려준다(0 으로 둔다).
    public func snapshot(
        includeUntracked: Bool = true,
        recurseUntrackedDirectories: Bool = true
    ) throws -> GitStatusSummary {
        var summary = try status(
            includeUntracked: includeUntracked,
            recurseUntrackedDirectories: recurseUntrackedDirectories
        )
        if let aheadBehind = try? aheadBehind() {
            summary.ahead = aheadBehind.ahead
            summary.behind = aheadBehind.behind
        }
        return summary
    }

    /// 저장소 내 변경된 파일 목록을 한 번의 `git_status_list_new` 호출로 읽어온다.
    ///
    /// - Parameters:
    ///   - includeUntracked: untracked(`workdirNew`) 파일을 포함할지.
    ///   - recurseUntrackedDirectories: untracked 폴더 내부 파일까지 풀어서 돌려줄지.
    ///   - includeIgnored: `.gitignore` 대상 파일까지 포함할지.
    ///   - detectRenames: HEAD↔index, index↔workdir 이름 변경(`R`) 감지 여부.
    /// - Returns: 저장소 루트 기준 상대 경로와 상태 플래그를 담은 `GitFileChange` 배열.
    public func changes(
        includeUntracked: Bool = true,
        recurseUntrackedDirectories: Bool = true,
        includeIgnored: Bool = false,
        detectRenames: Bool = true
    ) throws -> [GitFileChange] {
        var options = git_status_options()
        let initCode = git_status_options_init(&options, UInt32(GIT_STATUS_OPTIONS_VERSION))
        guard initCode == 0 else {
            throw GitError.last(operation: "git_status_options_init", code: initCode)
        }

        options.show = GIT_STATUS_SHOW_INDEX_AND_WORKDIR
        var flags: UInt32 = GIT_STATUS_OPT_EXCLUDE_SUBMODULES.rawValue
        if includeUntracked {
            flags |= GIT_STATUS_OPT_INCLUDE_UNTRACKED.rawValue
            if recurseUntrackedDirectories {
                flags |= GIT_STATUS_OPT_RECURSE_UNTRACKED_DIRS.rawValue
            }
        }
        if includeIgnored {
            flags |= GIT_STATUS_OPT_INCLUDE_IGNORED.rawValue
        }
        if detectRenames {
            flags |= GIT_STATUS_OPT_RENAMES_HEAD_TO_INDEX.rawValue
            flags |= GIT_STATUS_OPT_RENAMES_INDEX_TO_WORKDIR.rawValue
        }
        options.flags = flags

        var list: OpaquePointer?
        let code = git_status_list_new(&list, handle, &options)
        guard code == 0, let list else {
            throw GitError.last(operation: "git_status_list_new", code: code)
        }
        defer { git_status_list_free(list) }

        let count = git_status_list_entrycount(list)
        guard count > 0 else { return [] }

        var result: [GitFileChange] = []
        result.reserveCapacity(count)

        for index in 0..<count {
            guard let entry = git_status_byindex(list, index) else { continue }
            let status = GitFileStatus(rawValue: entry.pointee.status.rawValue)

            let wtDelta = entry.pointee.index_to_workdir
            let idxDelta = entry.pointee.head_to_index

            let cPath = wtDelta?.pointee.new_file.path
                ?? idxDelta?.pointee.new_file.path
                ?? wtDelta?.pointee.old_file.path
                ?? idxDelta?.pointee.old_file.path

            guard let cPath else { continue }
            let path = String(cString: cPath)

            var oldPath: String?
            if status.contains(.indexRenamed), let cOld = idxDelta?.pointee.old_file.path {
                let candidate = String(cString: cOld)
                if candidate != path { oldPath = candidate }
            } else if status.contains(.workdirRenamed), let cOld = wtDelta?.pointee.old_file.path {
                let candidate = String(cString: cOld)
                if candidate != path { oldPath = candidate }
            }

            result.append(GitFileChange(path: path, oldPath: oldPath, status: status))
        }
        return result
    }

    /// 상대 경로 하나의 상태만 조회한다.
    ///
    /// 저장소 전체를 훑는 `changes(...)` 와 달리 `git_status_file` 한 번만 부르므로,
    /// 파일 몇 개가 바뀐 상황의 증분 갱신에 쓴다.
    ///
    /// - Parameter path: 저장소 루트 기준 상대 경로 (`/` 구분자).
    /// - Returns: 그 경로의 상태 문자. 변경이 없으면 빈 집합(`isEmpty == true`),
    ///   저장소도 모르고 작업 폴더에도 없는 경로면 `nil`.
    /// - Note: 이름 변경(`R`) 감지는 하지 않는다. rename 이 섮인 배치는 전체 스캔으로 처리할 것.
    public func fileStatus(atRelativePath path: String) throws -> GitFileStatus? {
        var flags: UInt32 = 0
        let code = git_status_file(&flags, handle, path)
        if code == GIT_ENOTFOUND.rawValue {
            git_error_clear()
            return nil
        }
        guard code == 0 else {
            throw GitError.last(operation: "git_status_file", code: code)
        }
        return GitFileStatus(rawValue: flags)
    }

    // MARK: - 내부

    private func headReference() -> OpaquePointer? {
        var head: OpaquePointer?
        guard git_repository_head(&head, handle) == 0 else {
            // unborn branch(커밋 없음) 등은 정상적인 "브랜치 없음" 상태다.
            git_error_clear()
            return nil
        }
        return head
    }

    /// index(=staged) 변경으로 세는 상태 비트.
    private static let indexMask: UInt32 =
        GIT_STATUS_INDEX_NEW.rawValue
        | GIT_STATUS_INDEX_MODIFIED.rawValue
        | GIT_STATUS_INDEX_DELETED.rawValue
        | GIT_STATUS_INDEX_RENAMED.rawValue
        | GIT_STATUS_INDEX_TYPECHANGE.rawValue

    /// 워킹트리 변경으로 세는 상태 비트.
    private static let workdirMask: UInt32 =
        GIT_STATUS_WT_NEW.rawValue
        | GIT_STATUS_WT_MODIFIED.rawValue
        | GIT_STATUS_WT_DELETED.rawValue
        | GIT_STATUS_WT_RENAMED.rawValue
        | GIT_STATUS_WT_TYPECHANGE.rawValue
}
