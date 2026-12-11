import XCTest
import Clibgit2
@testable import SwiftLibGit2

final class GitFileChangesTests: XCTestCase {
    func testDetectsAddedModifiedUntrackedDeletedAndRenamedFiles() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("swift-libgit2-changes-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        LibGit2.initialize()

        // 1. git_repository_init
        var rawRepo: OpaquePointer?
        XCTAssertEqual(git_repository_init(&rawRepo, tempDir.path, 0), 0)
        guard let rawRepo else {
            XCTFail("Failed to init repo")
            return
        }
        defer { git_repository_free(rawRepo) }

        // Empty repo (no commits) should not crash
        do {
            let repo = try GitRepository(url: tempDir)
            defer { repo.close() }
            XCTAssertNil(repo.headBranchName)
            XCTAssertFalse(repo.isHeadDetached)
            let emptyChanges = try repo.changes()
            XCTAssertTrue(emptyChanges.isEmpty)
        }

        // Create initial files and commit
        let modifiedURL = tempDir.appendingPathComponent("modified.txt")
        let deletedURL = tempDir.appendingPathComponent("deleted.txt")
        let oldRenameURL = tempDir.appendingPathComponent("before.txt")
        try "hello\nline2\nline3\n".write(to: modifiedURL, atomically: true, encoding: .utf8)
        try "bye\n".write(to: deletedURL, atomically: true, encoding: .utf8)
        try "rename content line 1\nrename content line 2\nrename content line 3\n".write(
            to: oldRenameURL, atomically: true, encoding: .utf8
        )

        var index: OpaquePointer?
        XCTAssertEqual(git_repository_index(&index, rawRepo), 0)
        guard let index else { return }
        defer { git_index_free(index) }

        XCTAssertEqual(git_index_add_bypath(index, "modified.txt"), 0)
        XCTAssertEqual(git_index_add_bypath(index, "deleted.txt"), 0)
        XCTAssertEqual(git_index_add_bypath(index, "before.txt"), 0)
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

        // 2. Create A (staged new), M (workdir modified), N (untracked), D (workdir deleted), R (staged rename)
        let addedURL = tempDir.appendingPathComponent("added.txt")
        try "new staged file\n".write(to: addedURL, atomically: true, encoding: .utf8)
        XCTAssertEqual(git_index_add_bypath(index, "added.txt"), 0)

        try "hello\nline2 edited\nline3\n".write(to: modifiedURL, atomically: true, encoding: .utf8)

        let untrackedURL = tempDir.appendingPathComponent("untracked.txt")
        try "untracked\n".write(to: untrackedURL, atomically: true, encoding: .utf8)

        try FileManager.default.removeItem(at: deletedURL)

        let newRenameURL = tempDir.appendingPathComponent("after.txt")
        try FileManager.default.moveItem(at: oldRenameURL, to: newRenameURL)
        XCTAssertEqual(git_index_remove_bypath(index, "before.txt"), 0)
        XCTAssertEqual(git_index_add_bypath(index, "after.txt"), 0)
        XCTAssertEqual(git_index_write(index), 0)

        let repo = try GitRepository(url: tempDir)
        defer { repo.close() }

        let changes = try repo.changes()
        let byPath = Dictionary(uniqueKeysWithValues: changes.map { ($0.path, $0) })

        XCTAssertTrue(byPath["added.txt"]?.status.contains(.indexNew) == true)
        XCTAssertTrue(byPath["modified.txt"]?.status.contains(.workdirModified) == true)
        XCTAssertTrue(byPath["untracked.txt"]?.status.contains(.workdirNew) == true)
        XCTAssertTrue(byPath["deleted.txt"]?.status.contains(.workdirDeleted) == true)
        XCTAssertTrue(byPath["after.txt"]?.status.contains(.indexRenamed) == true)
        XCTAssertEqual(byPath["after.txt"]?.oldPath, "before.txt")
    }
}
