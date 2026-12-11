import Foundation
import SwiftLibGit2

@MainActor
final class FinderViewModel: ObservableObject {
    @Published private(set) var currentURL: URL
    @Published private(set) var items: [FinderItem] = []
    @Published var selectedItemID: String?
    @Published var showHiddenFiles: Bool = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var repoBanner: RepoStatusBanner = .notARepository
    @Published private(set) var isLoading: Bool = false

    let sidebarLocations: [SidebarLocation]

    private var backStack: [URL] = []
    private var forwardStack: [URL] = []
    private var changeMapCache: [String: GitFileChange] = [:]
    private var folderBadgeCache: [URL: String] = [:]
    private var badgeLoadTask: Task<Void, Never>?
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
        self.sidebarLocations = locations
        self.currentURL = initialURL

        self.watcher = DirectoryWatcher { [weak self] in
            Task { @MainActor [weak self] in
                self?.loadCurrentDirectory(clearFolderBadgeCache: false)
            }
        }

        loadCurrentDirectory(clearFolderBadgeCache: true)
    }

    var canGoBack: Bool { !backStack.isEmpty }
    var canGoForward: Bool { !forwardStack.isEmpty }
    var canGoUp: Bool { currentURL.path != "/" }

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
        selectedItemID = nil
        loadCurrentDirectory(clearFolderBadgeCache: true)
    }

    func goBack() {
        guard let previous = backStack.popLast() else { return }
        forwardStack.append(currentURL)
        currentURL = previous
        selectedItemID = nil
        loadCurrentDirectory(clearFolderBadgeCache: true)
    }

    func goForward() {
        guard let next = forwardStack.popLast() else { return }
        backStack.append(currentURL)
        currentURL = next
        selectedItemID = nil
        loadCurrentDirectory(clearFolderBadgeCache: true)
    }

    func goUp() {
        guard canGoUp else { return }
        navigate(to: currentURL.deletingLastPathComponent())
    }

    func openItem(_ item: FinderItem) {
        guard item.isDirectory, !item.isDeletedPlaceholder else { return }
        navigate(to: item.url)
    }

    func toggleHiddenFiles() {
        showHiddenFiles.toggle()
        loadCurrentDirectory(clearFolderBadgeCache: false)
    }

    func refresh() {
        loadCurrentDirectory(clearFolderBadgeCache: true)
    }

    private func loadCurrentDirectory(clearFolderBadgeCache: Bool) {
        badgeLoadTask?.cancel()
        if clearFolderBadgeCache {
            folderBadgeCache.removeAll()
        }
        isLoading = true
        errorMessage = nil

        let targetURL = currentURL
        let includeHidden = showHiddenFiles

        // 1. Read directory entries safely
        let keys: [URLResourceKey] = [
            .isDirectoryKey,
            .isHiddenKey,
            .fileSizeKey,
            .contentModificationDateKey,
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
            items = []
            changeMapCache = [:]
            repoBanner = .notARepository
            errorMessage = "Cannot open \"\(targetURL.lastPathComponent)\": \(error.localizedDescription)"
            isLoading = false
            watcher?.stop()
            return
        }

        // 2. Single-pass git status for the enclosing repository (cached in changeMapCache)
        let repoInfo = Self.loadRepositoryStatus(for: targetURL)
        changeMapCache = repoInfo.changeMap
        repoBanner = repoInfo.banner

        let watchTarget = repoInfo.workdirURL ?? targetURL
        watcher?.watch(url: watchTarget)

        // 3. Build FinderItem rows using the cached changeMap
        var builtItems: [FinderItem] = []
        builtItems.reserveCapacity(rawURLs.count)

        var seenRelativePaths = Set<String>()

        for fileURL in rawURLs {
            let resourceValues = try? fileURL.resourceValues(forKeys: Set(keys))
            let isDirectory = resourceValues?.isDirectory ?? false
            let isHidden = resourceValues?.isHidden ?? fileURL.lastPathComponent.hasPrefix(".")
            let fileSize = resourceValues?.fileSize.map { Int64($0) }
            let modDate = resourceValues?.contentModificationDate

            let relPath = Self.relativePath(of: fileURL, to: repoInfo.workdirURL)
            if let relPath {
                seenRelativePaths.insert(relPath)
            }

            let change = relPath.flatMap { changeMapCache[$0] }
            let mark = isDirectory ? nil : change.flatMap { GitFileMark.from(status: $0.status) }
            let tooltip = isDirectory ? nil : change.map { GitFileMark.tooltip(for: $0) }
            let cachedBadge = isDirectory ? folderBadgeCache[fileURL] : nil

            builtItems.append(
                FinderItem(
                    id: fileURL.path,
                    url: fileURL,
                    name: fileURL.lastPathComponent,
                    isDirectory: isDirectory,
                    isHidden: isHidden,
                    size: fileSize,
                    modificationDate: modDate,
                    isDeletedPlaceholder: false,
                    gitMark: mark,
                    gitTooltip: tooltip,
                    repoBadge: cachedBadge
                )
            )
        }

        // 4. Include deleted files in the current directory so 'D' marks are visible
        if let workdirURL = repoInfo.workdirURL {
            let currentDirRel = Self.relativePath(of: targetURL, to: workdirURL) ?? ""
            for (relPath, change) in changeMapCache where change.status.isDeleted {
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
                        isDeletedPlaceholder: true,
                        gitMark: .deleted,
                        gitTooltip: GitFileMark.tooltip(for: change),
                        repoBadge: nil
                    )
                )
            }
        }

        builtItems.sort { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory && !rhs.isDirectory
            }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }

        items = builtItems
        isLoading = false

        // 5. Load subfolder repository badges asynchronously (non-repo folders get nil)
        let folderURLsToCheck = builtItems
            .filter { $0.isDirectory && folderBadgeCache[$0.url] == nil }
            .map(\.url)

        guard !folderURLsToCheck.isEmpty else { return }

        badgeLoadTask = Task.detached(priority: .utility) { [weak self] in
            var computed: [URL: String] = [:]
            for folderURL in folderURLsToCheck {
                if Task.isCancelled { return }
                if let badge = GitStatusBadge.summary(forFolder: folderURL)?.badgeText {
                    computed[folderURL] = badge
                }
            }
            if Task.isCancelled { return }
            let resolvedBadges = computed
            await MainActor.run { [weak self] in
                guard let self, self.currentURL == targetURL else { return }
                for (url, badge) in resolvedBadges {
                    self.folderBadgeCache[url] = badge
                }
                for index in self.items.indices {
                    let itemURL = self.items[index].url
                    if let badge = resolvedBadges[itemURL] {
                        self.items[index].repoBadge = badge
                    }
                }
            }
        }
    }

    private struct RepoStatusResult {
        let workdirURL: URL?
        let changeMap: [String: GitFileChange]
        let banner: RepoStatusBanner
    }

    private static func loadRepositoryStatus(for folderURL: URL) -> RepoStatusResult {
        guard let repo = try? GitRepository(url: folderURL, searchParentDirectories: true) else {
            return RepoStatusResult(workdirURL: nil, changeMap: [:], banner: .notARepository)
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
            for change in changes {
                map[change.path] = change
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
                banner: .repository(
                    label: label,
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
                banner: .repository(
                    label: branch ?? (isDetached ? "Detached HEAD" : "Git Repository"),
                    isDetached: isDetached,
                    isEmptyRepo: isEmptyRepo,
                    changeCount: 0,
                    errorNote: error.localizedDescription
                )
            )
        }
    }

    private static func relativePath(of fileURL: URL, to workdirURL: URL?) -> String? {
        guard let workdirURL else { return nil }
        let rootPath = workdirURL.standardizedFileURL.path
        let targetPath = fileURL.standardizedFileURL.path
        if targetPath == rootPath { return "" }
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        guard targetPath.hasPrefix(prefix) else { return nil }
        return String(targetPath.dropFirst(prefix.count))
    }
}
