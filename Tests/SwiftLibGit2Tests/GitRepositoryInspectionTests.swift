import XCTest
import Clibgit2
@testable import SwiftLibGit2

final class GitRepositoryInspectionTests: XCTestCase {
    private func makeEmptyRepository() throws -> URL {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("swift-libgit2-inspect-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        LibGit2.initialize()

        var rawRepo: OpaquePointer?
        XCTAssertEqual(git_repository_init(&rawRepo, tempDir.path, 0), 0)
        if let rawRepo { git_repository_free(rawRepo) }
        return tempDir
    }

    /// 파일 두 개를 커밋해 둔 저장소를 만든다. 이후 `fileStatus` 검사에 쓴다.
    private func commitTwoFiles(in tempDir: URL, rawRepo: OpaquePointer) throws {
        try "hello\nline2\n".write(
            to: tempDir.appendingPathComponent("modified.txt"), atomically: true, encoding: .utf8
        )
        try "clean\n".write(
            to: tempDir.appendingPathComponent("clean.txt"), atomically: true, encoding: .utf8
        )

        var index: OpaquePointer?
        XCTAssertEqual(git_repository_index(&index, rawRepo), 0)
        guard let index else { return }
        defer { git_index_free(index) }

        XCTAssertEqual(git_index_add_bypath(index, "modified.txt"), 0)
        XCTAssertEqual(git_index_add_bypath(index, "clean.txt"), 0)
        XCTAssertEqual(git_index_write(index), 0)

        var treeOid = git_oid()
        XCTAssertEqual(git_index_write_tree(&treeOid, index), 0)
        var tree: OpaquePointer?
        XCTAssertEqual(git_tree_lookup(&tree, rawRepo, &treeOid), 0)
        guard let tree else { return }
        defer { git_tree_free(tree) }

        var sig: UnsafeMutablePointer<git_signature>?
        XCTAssertEqual(git_signature_now(&sig, "Test User", "test@example.com"), 0)
        guard let sig else { return }
        defer { git_signature_free(sig) }

        var commitOid = git_oid()
        XCTAssertEqual(
            git_commit_create(&commitOid, rawRepo, "HEAD", sig, sig, nil, "Initial commit", tree, 0, nil),
            0
        )
    }

    func testUnbornHeadAndDirectoryURLs() throws {
        let tempDir = try makeEmptyRepository()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let repo = try GitRepository(url: tempDir)
        defer { repo.close() }

        XCTAssertTrue(repo.isHeadUnborn)
        XCTAssertNil(repo.headBranchName)
        XCTAssertFalse(repo.isHeadDetached)

        let gitDir = try XCTUnwrap(repo.gitDirectoryURL)
        XCTAssertEqual(gitDir.lastPathComponent, ".git")
        XCTAssertTrue(FileManager.default.fileExists(atPath: gitDir.path))

        // 일반 저장소에서는 gitdir 과 commondir 이 같다.
        let commonDir = try XCTUnwrap(repo.commonDirectoryURL)
        XCTAssertEqual(commonDir.path, gitDir.path)
    }

    func testUnbornBecomesFalseAfterFirstCommit() throws {
        let tempDir = try makeEmptyRepository()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        var rawRepo: OpaquePointer?
        XCTAssertEqual(git_repository_open(&rawRepo, tempDir.path), 0)
        guard let rawRepo else { return XCTFail("저장소를 열지 못했습니다") }
        defer { git_repository_free(rawRepo) }
        try commitTwoFiles(in: tempDir, rawRepo: rawRepo)

        let repo = try GitRepository(url: tempDir)
        defer { repo.close() }

        XCTAssertFalse(repo.isHeadUnborn)
        XCTAssertNotNil(repo.headBranchName)
    }

    func testFileStatusReportsOnlyRequestedPath() throws {
        let tempDir = try makeEmptyRepository()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        var rawRepo: OpaquePointer?
        XCTAssertEqual(git_repository_open(&rawRepo, tempDir.path), 0)
        guard let rawRepo else { return XCTFail("저장소를 열지 못했습니다") }
        defer { git_repository_free(rawRepo) }
        try commitTwoFiles(in: tempDir, rawRepo: rawRepo)

        let repo = try GitRepository(url: tempDir)
        defer { repo.close() }

        // 1) 바뀌지 않은 파일: 빈 집합
        let clean = try XCTUnwrap(repo.fileStatus(atRelativePath: "clean.txt"))
        XCTAssertTrue(clean.isEmpty)

        // 2) 고친 파일: 워킹트리 수정
        try "hello\nline2 edited\n".write(
            to: tempDir.appendingPathComponent("modified.txt"), atomically: true, encoding: .utf8
        )
        let modified = try XCTUnwrap(repo.fileStatus(atRelativePath: "modified.txt"))
        XCTAssertTrue(modified.isUnstaged)

        // 3) 추적하지 않는 새 파일
        try "new\n".write(
            to: tempDir.appendingPathComponent("untracked.txt"), atomically: true, encoding: .utf8
        )
        let untracked = try XCTUnwrap(repo.fileStatus(atRelativePath: "untracked.txt"))
        XCTAssertTrue(untracked.isUntracked)

        // 4) 없는 경로: nil
        XCTAssertNil(try repo.fileStatus(atRelativePath: "no-such-file.txt"))
    }
}
