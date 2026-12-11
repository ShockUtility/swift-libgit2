import XCTest
import SwiftLibGit2

final class GitStatusSummaryTests: XCTestCase {
    func testCleanBranchShowsOnlyBranchName() {
        let summary = GitStatusSummary(branch: "main")
        XCTAssertFalse(summary.isDirty)
        XCTAssertEqual(summary.badgeText, "main")
    }

    func testChangesAndDivergenceAreFormatted() {
        let summary = GitStatusSummary(branch: "main", ahead: 1, behind: 2, staged: 1, changed: 2)
        XCTAssertTrue(summary.isDirty)
        XCTAssertEqual(summary.badgeText, "main ↑1 ↓2 *3")
    }

    func testConflictsReplaceChangeCount() {
        let summary = GitStatusSummary(branch: "feature", staged: 2, conflicted: 1)
        XCTAssertEqual(summary.badgeText, "feature !1")
    }

    func testEmptySummaryHasNoBadge() {
        XCTAssertNil(GitStatusSummary().badgeText)
    }

    func testDetachedHeadAndNoChangesHasNoBadge() {
        let summary = GitStatusSummary(branch: nil)
        XCTAssertNil(summary.badgeText)
    }
}

final class LibGit2Tests: XCTestCase {
    func testReportsVendoredVersion() {
        let parts = LibGit2.version.split(separator: ".")
        XCTAssertEqual(parts.count, 3, "unexpected version \(LibGit2.version)")
        XCTAssertEqual(Int(parts[0]), 1, "libgit2 major")
    }

    func testNonRepositoryFolderIsNotARepository() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("swift-libgit2-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        XCTAssertFalse(GitStatusBadge.isRepository(at: folder))
        XCTAssertNil(GitStatusBadge.summary(forFolder: folder))
    }
}

final class GitRepositoryTests: XCTestCase {
    /// 이 패키지의 체크아웃 자체를 저장소로 연다. (테스트는 clone 안에서 돈다는 전제)
    func testOpensPackageCheckout() throws {
        let packageRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        let repository = try GitRepository(url: packageRoot)
        defer { repository.close() }

        XCTAssertTrue(GitStatusBadge.isRepository(at: packageRoot))
        XCTAssertNotNil(repository.headBranchName)

        let summary = try repository.snapshot()
        XCTAssertGreaterThanOrEqual(summary.staged, 0)
        XCTAssertGreaterThanOrEqual(summary.changed, 0)
    }
}
