import AppKit
import Foundation
import SwiftLibGit2
import UniformTypeIdentifiers

enum FinderViewMode: String, CaseIterable {
    case list
    case grid

    var title: String {
        switch self {
        case .list: return "List"
        case .grid: return "Grid"
        }
    }

    var systemImage: String {
        switch self {
        case .list: return "list.bullet"
        case .grid: return "square.grid.2x2"
        }
    }
}

@MainActor
final class FinderViewModel: ObservableObject {
    @Published private(set) var currentURL: URL
    @Published private(set) var items: [FinderItem] = []
    @Published var selection = Set<FinderItem.ID>()
    @Published var sortOrder: [KeyPathComparator<FinderItem>] = [
        KeyPathComparator(\.name, comparator: .localizedStandard),
    ]
    @Published var searchText: String = ""
    @Published var showHiddenFiles: Bool = false
    @Published var showChangedOnly: Bool = false
    @Published var showInspector: Bool = true
    @Published var viewMode: FinderViewMode = .list {
        didSet { UserDefaults.standard.set(viewMode.rawValue, forKey: Self.viewModeDefaultsKey) }
    }
    @Published var markFilter: GitFileMark?
    @Published var quickLookURL: URL?
    @Published var isShowingGoToFolder: Bool = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var repoBanner: RepoStatusBanner = .notARepository
    @Published private(set) var isLoading: Bool = false
    @Published private(set) var recentRepositories: [SidebarLocation] = []

    let sidebarLocations: [SidebarLocation]

    private static let viewModeDefaultsKey = "DemoFinder.viewMode"
    private static let recentRepositoriesDefaultsKey = "DemoFinder.recentRepositories"

    private var backStack: [URL] = []
    private var forwardStack: [URL] = []
    private var changeMapCache: [String: GitFileChange] = [:]
    /// 마크 필터를 걸기 전의 "변경된 파일만" 상태. 필터를 풀면 그 상태로 되돌린다.
    private var changedOnlyBeforeMarkFilter: Bool?
    private var folderSummaryCache: [URL: GitStatusSummary] = [:]
    private var loadTask: Task<Void, Never>?
    private var badgeLoadTask: Task<Void, Never>?
    private var loadGeneration: UInt64 = 0
    private var watcher: DirectoryWatcher?

    init(initialURL: URL) {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        var locations: [SidebarLocation] = [
            SidebarLocation(id: "home", title: "Home", systemImage: "house", url: home),
        ]
        if let desktop = fm.urls(for: .desktopDirectory, in: .userDomainMask).first {
            locations.append(SidebarLocation(id: "desktop", title: "Desktop", systemImage: "menubar.dock.rectangle", url: desktop))
        }
        if let downloads = fm.urls(for: .downloadsDirectory, in: .userDomainMask).first {
            locations.append(SidebarLocation(id: "downloads", title: "Downloads", systemImage: "arrow.down.circle", url: downloads))
        }
        if let documents = fm.urls(for: .documentDirectory, in: .userDomainMask).first {
            locations.append(SidebarLocation(id: "documents", title: "Documents", systemImage: "doc", url: documents))
        }
        let applications = URL(fileURLWithPath: "/Applications", isDirectory: true)
        if fm.fileExists(atPath: applications.path) {
            locations.append(SidebarLocation(id: "applications", title: "Applications", systemImage: "square.grid.2x2", url: applications))
        }
        self.sidebarLocations = locations
        self.currentURL = initialURL.standardizedFileURL
        if let rawMode = UserDefaults.standard.string(forKey: Self.viewModeDefaultsKey),
           let savedMode = FinderViewMode(rawValue: rawMode) {
            self.viewMode = savedMode
        }
        self.recentRepositories = Self.loadRecentRepositories()

        self.watcher = DirectoryWatcher { [weak self] in
            Task { @MainActor [weak self] in
                self?.loadCurrentDirectory(clearFolderSummaryCache: false)
            }
        }

        loadCurrentDirectory(clearFolderSummaryCache: true)
    }

    var displayedItems: [FinderItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        var filtered = items

        if showChangedOnly {
            filtered = filtered.filter { $0.hasGitActivity }
        }
        if let markFilter {
            filtered = filtered.filter { item in
                item.gitMark == markFilter
                    || (item.folderAggregate?.countsByMark[markFilter] ?? 0) > 0
            }
        }
        if !query.isEmpty {
            filtered = filtered.filter { $0.name.localizedCaseInsensitiveContains(query) }
        }

        filtered.sort(using: sortOrder)

        // 기본 이름 정렬일 때는 Finder처럼 폴더를 상단에 유지
        if let primary = sortOrder.first, primary.keyPath == \FinderItem.name {
            let dirs = filtered.filter(\.isDirectory)
            let files = filtered.filter { !$0.isDirectory }
            return dirs + files
        }
        return filtered
    }

    var selectedItem: FinderItem? {
        guard selection.count == 1, let id = selection.first else { return nil }
        return items.first { $0.id == id }
    }

    var selectedItems: [FinderItem] {
        items.filter { selection.contains($0.id) }
    }

    var canGoBack: Bool { !backStack.isEmpty }
    var canGoForward: Bool { !forwardStack.isEmpty }
    var canGoUp: Bool { currentURL.path != "/" }

    var isInsideRepository: Bool {
        if case .repository = repoBanner { return true }
        return false
    }

    /// 저장소 전체 변경을 마크별로 센 개수. 필터 칩에 쓴다.
    var gitMarkCounts: [GitFileMark: Int] {
        var counts: [GitFileMark: Int] = [:]
        for change in changeMapCache.values {
            if let mark = GitFileMark.from(status: change.status) {
                counts[mark, default: 0] += 1
            }
        }
        return counts
    }

    var repositoryRootURL: URL? {
        if case let .repository(rootURL, _, _, _, _, _, _) = repoBanner {
            return rootURL
        }
        return nil
    }

    var pathComponents: [(name: String, url: URL)] {
        var components: [(String, URL)] = []
        var cursor = currentURL.standardizedFileURL
        while true {
            let name = cursor.lastPathComponent.isEmpty ? "/" : cursor.lastPathComponent
            components.append((name, cursor))
            if cursor.path == "/" { break }
            cursor = cursor.deletingLastPathComponent()
        }
        return components.reversed()
    }

    func navigate(to url: URL) {
        let target = url.standardizedFileURL
        guard target != currentURL else { return }
        backStack.append(currentURL)
        forwardStack.removeAll()
        currentURL = target
        selection.removeAll()
        markFilter = nil
        changedOnlyBeforeMarkFilter = nil
        loadCurrentDirectory(clearFolderSummaryCache: true)
    }

    func goBack() {
        guard let previous = backStack.popLast() else { return }
        forwardStack.append(currentURL)
        currentURL = previous
        selection.removeAll()
        markFilter = nil
        changedOnlyBeforeMarkFilter = nil
        loadCurrentDirectory(clearFolderSummaryCache: true)
    }

    func goForward() {
        guard let next = forwardStack.popLast() else { return }
        backStack.append(currentURL)
        currentURL = next
        selection.removeAll()
        markFilter = nil
        changedOnlyBeforeMarkFilter = nil
        loadCurrentDirectory(clearFolderSummaryCache: true)
    }

    func goUp() {
        guard canGoUp else { return }
        navigate(to: currentURL.deletingLastPathComponent())
    }

    func openItem(_ item: FinderItem) {
        guard !item.isDeletedPlaceholder else { return }
        if item.isDirectory {
            navigate(to: item.url)
        } else {
            NSWorkspace.shared.open(item.url)
        }
    }

    func openItems(_ ids: Set<FinderItem.ID>) {
        let targets = items.filter { ids.contains($0.id) }
        if targets.count == 1, let single = targets.first {
            openItem(single)
        } else {
            for item in targets where !item.isDirectory && !item.isDeletedPlaceholder {
                NSWorkspace.shared.open(item.url)
            }
        }
    }

    func revealInFinder(_ item: FinderItem) {
        guard !item.isDeletedPlaceholder else {
            NSWorkspace.shared.activateFileViewerSelecting([currentURL])
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    func copyPath(_ item: FinderItem) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(item.url.path, forType: .string)
    }

    /// 저장소 루트 기준 상대 경로. 저장소 밖이면 `nil`.
    func relativePath(for item: FinderItem) -> String? {
        if let change = item.gitChange {
            return change.path
        }
        return Self.relativePath(of: item.url, to: repositoryRootURL)
    }

    func copyRelativePath(_ item: FinderItem) {
        guard let relativePath = relativePath(for: item) else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(relativePath, forType: .string)
    }

    func quickLook(_ item: FinderItem) {
        guard !item.isDeletedPlaceholder else { return }
        quickLookURL = item.url
    }

    func quickLookSelection() {
        if let item = selectedItem {
            quickLook(item)
        }
    }

    func toggleMarkFilter(_ mark: GitFileMark) {
        if markFilter == mark {
            clearMarkFilter()
            return
        }
        if changedOnlyBeforeMarkFilter == nil {
            changedOnlyBeforeMarkFilter = showChangedOnly
        }
        markFilter = mark
        showChangedOnly = true
    }

    func clearMarkFilter() {
        markFilter = nil
        if let previous = changedOnlyBeforeMarkFilter {
            showChangedOnly = previous
            changedOnlyBeforeMarkFilter = nil
        }
    }

    /// 창에 끌어다 놓은 폴더(또는 파일의 상위 폴더)로 이동한다.
    func openDroppedURLs(_ urls: [URL]) {
        guard let first = urls.first else { return }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: first.path, isDirectory: &isDir) else { return }
        navigate(to: isDir.boolValue ? first : first.deletingLastPathComponent())
    }

    func openFolderPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = currentURL
        panel.prompt = "Open"
        panel.message = "Choose a folder or Git repository to browse"
        if panel.runModal() == .OK, let url = panel.url {
            navigate(to: url)
        }
    }

    func goToPath(_ rawPath: String) -> String? {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Enter a folder path." }
        let expanded = (trimmed as NSString).expandingTildeInPath
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: expanded, isDirectory: &isDir) else {
            return "Path does not exist: \(expanded)"
        }
        let targetURL = URL(fileURLWithPath: expanded, isDirectory: isDir.boolValue).standardizedFileURL
        if isDir.boolValue {
            navigate(to: targetURL)
        } else {
            navigate(to: targetURL.deletingLastPathComponent())
        }
        return nil
    }

    func toggleHiddenFiles() {
        showHiddenFiles.toggle()
        loadCurrentDirectory(clearFolderSummaryCache: false)
    }

    func toggleChangedOnly() {
        showChangedOnly.toggle()
    }

    func toggleInspector() {
        showInspector.toggle()
    }

    func refresh() {
        loadCurrentDirectory(clearFolderSummaryCache: true)
    }

    private func recordRecentRepository(rootURL: URL) {
        let standardized = rootURL.standardizedFileURL
        let entry = SidebarLocation(
            id: "repo:\(standardized.path)",
            title: standardized.lastPathComponent,
            systemImage: "arrow.triangle.branch",
            url: standardized
        )
        recentRepositories.removeAll { $0.url == standardized }
        recentRepositories.insert(entry, at: 0)
        if recentRepositories.count > 6 {
            recentRepositories = Array(recentRepositories.prefix(6))
        }
        UserDefaults.standard.set(
            recentRepositories.map { $0.url.path },
            forKey: Self.recentRepositoriesDefaultsKey
        )
    }

    private static func loadRecentRepositories() -> [SidebarLocation] {
        let paths = UserDefaults.standard.stringArray(forKey: recentRepositoriesDefaultsKey) ?? []
        return paths.compactMap { path in
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else {
                return nil
            }
            let url = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
            return SidebarLocation(
                id: "repo:\(url.path)",
                title: url.lastPathComponent,
                systemImage: "arrow.triangle.branch",
                url: url
            )
        }
    }

    private func loadCurrentDirectory(clearFolderSummaryCache: Bool) {
        loadTask?.cancel()
        badgeLoadTask?.cancel()
        loadGeneration &+= 1
        let generation = loadGeneration

        if clearFolderSummaryCache {
            folderSummaryCache.removeAll()
        }
        isLoading = true
        errorMessage = nil

        let targetURL = currentURL
        let includeHidden = showHiddenFiles
        let cachedSummaries = folderSummaryCache

        loadTask = Task.detached(priority: .userInitiated) { [weak self] in
            let outcome = Self.scanDirectory(
                targetURL: targetURL,
                includeHidden: includeHidden,
                cachedSummaries: cachedSummaries
            )
            if Task.isCancelled { return }

            await MainActor.run { [weak self] in
                guard let self, self.loadGeneration == generation, self.currentURL == targetURL else { return }

                switch outcome {
                case let .failure(message):
                    self.items = []
                    self.changeMapCache = [:]
                    self.repoBanner = .notARepository
                    self.errorMessage = message
                    self.isLoading = false
                    self.watcher?.stop()

                case let .success(result):
                    self.changeMapCache = result.changeMap
                    self.repoBanner = result.banner
                    self.items = result.items
                    self.isLoading = false

                    if let repoRoot = result.workdirURL {
                        self.recordRecentRepository(rootURL: repoRoot)
                        self.watcher?.watch(url: repoRoot)
                    } else {
                        self.watcher?.watch(url: targetURL)
                    }

                    self.loadSubfolderRepoSummaries(
                        for: result.items,
                        targetURL: targetURL,
                        generation: generation
                    )
                }
            }
        }
    }

    private func loadSubfolderRepoSummaries(
        for builtItems: [FinderItem],
        targetURL: URL,
        generation: UInt64
    ) {
        let folderURLsToCheck = builtItems
            .filter { $0.isDirectory && !Self.isGitMetadataURL($0.url) && folderSummaryCache[$0.url] == nil }
            .map(\.url)

        guard !folderURLsToCheck.isEmpty else { return }

        badgeLoadTask = Task.detached(priority: .utility) { [weak self] in
            var computed: [URL: GitStatusSummary] = [:]
            for folderURL in folderURLsToCheck {
                if Task.isCancelled { return }
                if let summary = GitStatusBadge.summary(forFolder: folderURL) {
                    computed[folderURL] = summary
                }
            }
            if Task.isCancelled { return }
            let resolvedSummaries = computed
            await MainActor.run { [weak self] in
                guard let self, self.loadGeneration == generation, self.currentURL == targetURL else { return }
                for (url, summary) in resolvedSummaries {
                    self.folderSummaryCache[url] = summary
                }
                for index in self.items.indices {
                    let itemURL = self.items[index].url
                    if let summary = resolvedSummaries[itemURL] {
                        self.items[index].repoSummary = summary
                    }
                }
            }
        }
    }

    // MARK: - Background Directory & Git Scan

    private enum ScanOutcome {
        case success(ScanResult)
        case failure(String)
    }

    private struct ScanResult {
        let workdirURL: URL?
        let changeMap: [String: GitFileChange]
        let banner: RepoStatusBanner
        let items: [FinderItem]
    }

    private struct RepoStatusResult {
        let workdirURL: URL?
        let changeMap: [String: GitFileChange]
        let folderAggregates: [String: FolderGitAggregate]
        let banner: RepoStatusBanner
    }

    private nonisolated static func scanDirectory(
        targetURL: URL,
        includeHidden: Bool,
        cachedSummaries: [URL: GitStatusSummary]
    ) -> ScanOutcome {
        let keys: [URLResourceKey] = [
            .isDirectoryKey,
            .isHiddenKey,
            .fileSizeKey,
            .contentModificationDateKey,
            .localizedTypeDescriptionKey,
        ]
        let options: FileManager.DirectoryEnumerationOptions = includeHidden ? [] : [.skipsHiddenFiles]

        let rawURLs: [URL]
        do {
            rawURLs = try FileManager.default.contentsOfDirectory(
                at: targetURL,
                includingPropertiesForKeys: keys,
                options: options
            )
        } catch {
            return .failure("Cannot open \"\(targetURL.lastPathComponent)\": \(error.localizedDescription)")
        }

        let repoInfo = isGitMetadataURL(targetURL)
            ? RepoStatusResult(workdirURL: nil, changeMap: [:], folderAggregates: [:], banner: .notARepository)
            : loadRepositoryStatus(for: targetURL)
        var builtItems: [FinderItem] = []
        builtItems.reserveCapacity(rawURLs.count)

        var seenRelativePaths = Set<String>()

        for fileURL in rawURLs {
            let resourceValues = try? fileURL.resourceValues(forKeys: Set(keys))
            let isDirectory = resourceValues?.isDirectory ?? false
            let isHidden = resourceValues?.isHidden ?? fileURL.lastPathComponent.hasPrefix(".")
            let fileSize = resourceValues?.fileSize.map { Int64($0) }
            let modDate = resourceValues?.contentModificationDate
            let kindDesc = resourceValues?.localizedTypeDescription ?? (isDirectory ? "Folder" : "Document")

            let isGitMetadata = isGitMetadataURL(fileURL)
            let relPath = isGitMetadata ? nil : relativePath(of: fileURL, to: repoInfo.workdirURL)
            if let relPath {
                seenRelativePaths.insert(relPath)
            }

            let change = relPath.flatMap { repoInfo.changeMap[$0] }
            let mark = (isDirectory || isGitMetadata) ? nil : change.flatMap { GitFileMark.from(status: $0.status) }
            let tooltip = (isDirectory || isGitMetadata) ? nil : change.map { GitFileMark.tooltip(for: $0) }
            let aggregate = (isDirectory && !isGitMetadata) ? relPath.flatMap { repoInfo.folderAggregates[$0] } : nil
            let cachedSummary = (isDirectory && !isGitMetadata) ? cachedSummaries[fileURL] : nil

            builtItems.append(
                FinderItem(
                    id: fileURL.path,
                    url: fileURL,
                    name: fileURL.lastPathComponent,
                    isDirectory: isDirectory,
                    isHidden: isHidden,
                    size: fileSize,
                    modificationDate: modDate,
                    kindDescription: kindDesc,
                    isDeletedPlaceholder: false,
                    gitMark: mark,
                    gitChange: change,
                    gitTooltip: tooltip,
                    folderAggregate: aggregate,
                    repoSummary: cachedSummary
                )
            )
        }

        // 현재 폴더 내에서 삭제된 파일('D')을 가상 행으로 표시
        if let workdirURL = repoInfo.workdirURL {
            let currentDirRel = relativePath(of: targetURL, to: workdirURL) ?? ""
            for (relPath, change) in repoInfo.changeMap where change.status.isDeleted {
                guard !seenRelativePaths.contains(relPath) else { continue }
                let nsPath = relPath as NSString
                let parentRel = nsPath.deletingLastPathComponent
                guard parentRel == currentDirRel else { continue }
                let fileName = nsPath.lastPathComponent
                if !includeHidden && fileName.hasPrefix(".") { continue }

                let syntheticURL = targetURL.appendingPathComponent(fileName)
                builtItems.append(
                    FinderItem(
                        id: "deleted:\(syntheticURL.path)",
                        url: syntheticURL,
                        name: fileName,
                        isDirectory: false,
                        isHidden: fileName.hasPrefix("."),
                        size: nil,
                        modificationDate: nil,
                        kindDescription: "Deleted File",
                        isDeletedPlaceholder: true,
                        gitMark: .deleted,
                        gitChange: change,
                        gitTooltip: GitFileMark.tooltip(for: change),
                        folderAggregate: nil,
                        repoSummary: nil
                    )
                )
            }
        }

        return .success(
            ScanResult(
                workdirURL: repoInfo.workdirURL,
                changeMap: repoInfo.changeMap,
                banner: repoInfo.banner,
                items: builtItems
            )
        )
    }

    private nonisolated static func loadRepositoryStatus(for folderURL: URL) -> RepoStatusResult {
        guard !isGitMetadataURL(folderURL),
              let repo = try? GitRepository(url: folderURL, searchParentDirectories: true) else {
            return RepoStatusResult(workdirURL: nil, changeMap: [:], folderAggregates: [:], banner: .notARepository)
        }
        defer { repo.close() }

        let workdirURL = repo.workdirURL?.standardizedFileURL
        let isDetached = repo.isHeadDetached
        let branch = repo.headBranchName
        let isEmptyRepo = (branch == nil && !isDetached)

        do {
            let changes = try repo.changes(
                includeUntracked: true,
                recurseUntrackedDirectories: true,
                includeIgnored: false,
                detectRenames: true
            )
            var map: [String: GitFileChange] = [:]
            map.reserveCapacity(changes.count)
            var folderBuckets: [String: [GitFileMark: Int]] = [:]

            for change in changes {
                if isGitMetadataRelativePath(change.path) { continue }
                map[change.path] = change
                guard let mark = GitFileMark.from(status: change.status) else { continue }

                // 모든 상위 디렉터리에 변경 집계 전파
                var parent = (change.path as NSString).deletingLastPathComponent
                while !parent.isEmpty && parent != "." && parent != "/" {
                    folderBuckets[parent, default: [:]][mark, default: 0] += 1
                    let next = (parent as NSString).deletingLastPathComponent
                    if next == parent { break }
                    parent = next
                }
            }

            var aggregates: [String: FolderGitAggregate] = [:]
            aggregates.reserveCapacity(folderBuckets.count)
            for (folderPath, counts) in folderBuckets {
                let total = counts.values.reduce(0, +)
                if let dominant = counts.keys.min(by: { $0.priority < $1.priority }) {
                    aggregates[folderPath] = FolderGitAggregate(
                        dominantMark: dominant,
                        changedCount: total,
                        countsByMark: counts
                    )
                }
            }

            let summary = try? repo.snapshot()
            let label: String
            if let badge = summary?.badgeText {
                label = badge
            } else if isDetached {
                label = "Detached HEAD"
            } else if isEmptyRepo {
                label = "Empty repository (no commits)"
            } else {
                label = branch ?? "Git Repository"
            }

            return RepoStatusResult(
                workdirURL: workdirURL,
                changeMap: map,
                folderAggregates: aggregates,
                banner: .repository(
                    rootURL: workdirURL,
                    label: label,
                    summary: summary,
                    isDetached: isDetached,
                    isEmptyRepo: isEmptyRepo,
                    changeCount: changes.count,
                    errorNote: nil
                )
            )
        } catch {
            return RepoStatusResult(
                workdirURL: workdirURL,
                changeMap: [:],
                folderAggregates: [:],
                banner: .repository(
                    rootURL: workdirURL,
                    label: branch ?? (isDetached ? "Detached HEAD" : "Git Repository"),
                    summary: nil,
                    isDetached: isDetached,
                    isEmptyRepo: isEmptyRepo,
                    changeCount: 0,
                    errorNote: error.localizedDescription
                )
            )
        }
    }

    private nonisolated static func relativePath(of fileURL: URL, to workdirURL: URL?) -> String? {
        guard let workdirURL else { return nil }
        let rootPath = workdirURL.standardizedFileURL.path
        let targetPath = fileURL.standardizedFileURL.path
        if targetPath == rootPath { return "" }
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        guard targetPath.hasPrefix(prefix) else { return nil }
        return String(targetPath.dropFirst(prefix.count))
    }

    private nonisolated static func isGitMetadataURL(_ url: URL) -> Bool {
        url.standardizedFileURL.pathComponents.contains(".git")
    }

    private nonisolated static func isGitMetadataRelativePath(_ path: String) -> Bool {
        path.split(separator: "/").contains(".git")
    }
}
