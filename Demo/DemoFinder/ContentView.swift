import AppKit
import QuickLook
import SwiftLibGit2
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @ObservedObject var viewModel: FinderViewModel
    @State private var isShowingLegend = false
    @State private var goToPathInput = ""
    @State private var goToPathError: String?

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            HStack(spacing: 0) {
                detailPane
                if viewModel.showInspector {
                    Divider()
                    InspectorView(viewModel: viewModel)
                }
            }
        }
        .navigationTitle(viewModel.currentURL.lastPathComponent.isEmpty ? "/" : viewModel.currentURL.lastPathComponent)
        .searchable(text: $viewModel.searchText, placement: .toolbar, prompt: "Filter files")
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button(action: viewModel.goBack) {
                    Image(systemName: "chevron.left")
                }
                .disabled(!viewModel.canGoBack)
                .help("Back (⌘[)")

                Button(action: viewModel.goForward) {
                    Image(systemName: "chevron.right")
                }
                .disabled(!viewModel.canGoForward)
                .help("Forward (⌘])")

                Button(action: viewModel.goUp) {
                    Image(systemName: "arrow.up")
                }
                .disabled(!viewModel.canGoUp)
                .help("Enclosing Folder (⌘↑)")
            }

            ToolbarItemGroup(placement: .automatic) {
                Picker("View Mode", selection: $viewModel.viewMode) {
                    ForEach(FinderViewMode.allCases, id: \.self) { mode in
                        Image(systemName: mode.systemImage)
                            .help(mode.title)
                            .tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .help("List (⌘1) / Grid (⌘2)")

                Button(action: viewModel.openFolderPanel) {
                    Image(systemName: "folder.badge.plus")
                }
                .help("Open Folder… (⌘O)")

                Button(action: viewModel.toggleChangedOnly) {
                    Image(systemName: viewModel.showChangedOnly
                        ? "line.3.horizontal.decrease.circle.fill"
                        : "line.3.horizontal.decrease.circle")
                }
                .help(viewModel.showChangedOnly ? "Show All Files (⌘⇧M)" : "Show Changed Files Only (⌘⇧M)")

                Button(action: viewModel.toggleHiddenFiles) {
                    Image(systemName: viewModel.showHiddenFiles ? "eye" : "eye.slash")
                }
                .help(viewModel.showHiddenFiles ? "Hide Hidden Files (⌘⇧.)" : "Show Hidden Files (⌘⇧.)")

                Button {
                    isShowingLegend.toggle()
                } label: {
                    Image(systemName: "questionmark.circle")
                }
                .help("Git Mark Legend")
                .popover(isPresented: $isShowingLegend, arrowEdge: .bottom) {
                    GitLegendPopover()
                }

                Button(action: viewModel.refresh) {
                    Image(systemName: "arrow.clockwise")
                }
                .help("Refresh (⌘R)")

                Button(action: viewModel.toggleInspector) {
                    Image(systemName: "sidebar.right")
                }
                .help(viewModel.showInspector ? "Hide Inspector (⌘⌥I)" : "Show Inspector (⌘⌥I)")
            }
        }
        .sheet(isPresented: $viewModel.isShowingGoToFolder) {
            goToFolderSheet
        }
        .onChange(of: viewModel.isShowingGoToFolder) { isPresented in
            if isPresented {
                goToPathInput = viewModel.currentURL.path
                goToPathError = nil
            }
        }
        .quickLookPreview($viewModel.quickLookURL)
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            handleDrop(providers: providers)
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !fileProviders.isEmpty else { return false }
        for provider in fileProviders {
            provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                guard let data,
                      let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
                DispatchQueue.main.async {
                    viewModel.openDroppedURLs([url])
                }
            }
        }
        return true
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        List {
            Section("Favorites") {
                ForEach(viewModel.sidebarLocations) { location in
                    sidebarRow(location)
                }
            }

            if !viewModel.recentRepositories.isEmpty {
                Section("Repositories") {
                    ForEach(viewModel.recentRepositories) { repo in
                        sidebarRow(repo)
                    }
                }
            }

            Section {
                Button(action: viewModel.openFolderPanel) {
                    Label("Open Folder…", systemImage: "folder.badge.plus")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
                .padding(.vertical, 2)
            }
        }
        .listStyle(.sidebar)
        .frame(minWidth: 190)
    }

    private func sidebarRow(_ location: SidebarLocation) -> some View {
        let isActive = viewModel.currentURL.standardizedFileURL == location.url.standardizedFileURL
        return Button {
            viewModel.navigate(to: location.url)
        } label: {
            Label(location.title, systemImage: location.systemImage)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
        .padding(.vertical, 2)
        .listRowBackground(
            isActive ? Color.accentColor.opacity(0.18) : Color.clear
        )
    }

    // MARK: - Main Detail Pane

    private var detailPane: some View {
        VStack(spacing: 0) {
            repoStatusBar
            if viewModel.isInsideRepository && !viewModel.gitMarkCounts.isEmpty {
                markFilterBar
            }
            Divider()

            if let errorMessage = viewModel.errorMessage {
                errorStateView(message: errorMessage)
            } else if viewModel.displayedItems.isEmpty {
                emptyFolderView
            } else if viewModel.viewMode == .grid {
                fileGrid
            } else {
                fileTable
            }

            Divider()
            pathBreadcrumbBar
        }
    }

    @ViewBuilder
    private var repoStatusBar: some View {
        HStack(spacing: 8) {
            switch viewModel.repoBanner {
            case .notARepository:
                Image(systemName: "folder")
                    .foregroundStyle(.secondary)
                Text("Not a Git repository")
                    .font(.caption)
                    .foregroundStyle(.secondary)

            case let .repository(rootURL, label, summary, isDetached, isEmptyRepo, changeCount, errorNote):
                Image(systemName: "arrow.triangle.branch")
                    .foregroundStyle(isDetached ? .purple : .accentColor)

                if let branch = summary?.branch {
                    Text(branch)
                        .font(.caption.weight(.semibold))
                } else {
                    Text(label)
                        .font(.caption.weight(.semibold))
                }

                if let summary {
                    if summary.ahead > 0 {
                        statusPill("↑\(summary.ahead)", color: .blue, help: "\(summary.ahead) commit(s) ahead of upstream")
                    }
                    if summary.behind > 0 {
                        statusPill("↓\(summary.behind)", color: .orange, help: "\(summary.behind) commit(s) behind upstream")
                    }
                    if summary.staged > 0 {
                        statusPill("+\(summary.staged) staged", color: .green, help: "\(summary.staged) staged change(s)")
                    }
                    if summary.changed > 0 {
                        statusPill("~\(summary.changed) modified", color: .orange, help: "\(summary.changed) working tree change(s)")
                    }
                    if summary.conflicted > 0 {
                        statusPill("!\(summary.conflicted) conflict", color: .purple, help: "\(summary.conflicted) conflicted file(s)")
                    }
                    if !summary.isDirty && summary.ahead == 0 && summary.behind == 0 && !isEmptyRepo {
                        statusPill("Clean", color: .secondary, help: "Working tree clean")
                    }
                }

                if isDetached {
                    statusPill("Detached HEAD", color: .purple, help: "HEAD is detached from any branch")
                } else if isEmptyRepo {
                    statusPill("No commits", color: .secondary, help: "Repository has no commits yet")
                }

                if let errorNote {
                    Text(errorNote)
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                if let rootURL, rootURL != viewModel.currentURL {
                    Button {
                        viewModel.navigate(to: rootURL)
                    } label: {
                        Text("Repo Root")
                            .font(.caption2)
                    }
                    .buttonStyle(.link)
                    .help("Jump to repository root: \(rootURL.path)")
                }

                if changeCount > 0 {
                    Button {
                        viewModel.toggleChangedOnly()
                    } label: {
                        Text(viewModel.showChangedOnly ? "Showing Changed (\(changeCount))" : "Filter Changed (\(changeCount))")
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(
                                viewModel.showChangedOnly
                                    ? Color.accentColor.opacity(0.22)
                                    : Color.secondary.opacity(0.12),
                                in: Capsule()
                            )
                            .foregroundStyle(viewModel.showChangedOnly ? Color.accentColor : Color.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer()

            if viewModel.isLoading {
                ProgressView()
                    .controlSize(.small)
            }

            let visibleCount = viewModel.displayedItems.count
            let totalCount = viewModel.items.count
            if visibleCount != totalCount {
                Text("\(visibleCount) of \(totalCount) items")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("\(totalCount) items")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func statusPill(_ text: String, color: Color, help: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.14), in: Capsule())
            .foregroundStyle(color)
            .help(help)
    }

    // MARK: - Git Mark Filter Chips

    private var markFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Button {
                    viewModel.clearMarkFilter()
                } label: {
                    Text("All")
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(
                            viewModel.markFilter == nil
                                ? Color.accentColor.opacity(0.22)
                                : Color.secondary.opacity(0.12),
                            in: Capsule()
                        )
                        .foregroundStyle(viewModel.markFilter == nil ? Color.accentColor : Color.secondary)
                }
                .buttonStyle(.plain)

                ForEach(GitFileMark.allCases) { mark in
                    if let count = viewModel.gitMarkCounts[mark], count > 0 {
                        let isSelected = viewModel.markFilter == mark
                        Button {
                            viewModel.toggleMarkFilter(mark)
                        } label: {
                            HStack(spacing: 5) {
                                GitMarkBadge(mark: mark, size: 14)
                                Text("\(mark.shortLabel) \(count)")
                                    .font(.caption.weight(.medium))
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(
                                isSelected ? mark.color.opacity(0.22) : Color.secondary.opacity(0.10),
                                in: Capsule()
                            )
                            .overlay(
                                Capsule().stroke(isSelected ? mark.color.opacity(0.6) : Color.clear, lineWidth: 1)
                            )
                            .foregroundStyle(isSelected ? mark.color : Color.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Show only \(mark.title) files")
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Icon Grid

    private var fileGrid: some View {
        ScrollView {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 118, maximum: 150), spacing: 14)],
                spacing: 14
            ) {
                ForEach(viewModel.displayedItems) { item in
                    gridCell(item)
                }
            }
            .padding(16)
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    private func gridCell(_ item: FinderItem) -> some View {
        let isSelected = viewModel.selection.contains(item.id)
        return VStack(spacing: 6) {
            ZStack(alignment: .topTrailing) {
                Image(nsImage: item.icon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 52, height: 52)
                    .opacity(item.isDeletedPlaceholder ? 0.55 : 1.0)
                    .padding(10)

                if let mark = item.gitMark {
                    GitMarkBadge(mark: mark, size: 18)
                        .offset(x: 4, y: -2)
                        .help(item.gitTooltip ?? mark.title)
                } else if let agg = item.folderAggregate {
                    Text("\(agg.changedCount)")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(agg.dominantMark.color, in: Capsule())
                        .offset(x: 6, y: 0)
                        .help(agg.tooltip)
                }
            }

            Text(item.name)
                .font(.caption)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .truncationMode(.middle)
                .strikethrough(item.isDeletedPlaceholder, color: .red)
                .foregroundStyle(item.isHidden || item.isDeletedPlaceholder ? .secondary : .primary)
                .frame(maxWidth: .infinity)

            if let repoBadge = item.repoBadge {
                Text(repoBadge)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Color.accentColor.opacity(0.14), in: Capsule())
                    .foregroundStyle(Color.accentColor)
            } else {
                Text(item.isDirectory ? "Folder" : item.formattedSize)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, minHeight: 128, alignment: .top)
        .background(
            isSelected ? Color.accentColor.opacity(0.16) : Color.secondary.opacity(0.05),
            in: RoundedRectangle(cornerRadius: 12)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(isSelected ? Color.accentColor.opacity(0.55) : Color.clear, lineWidth: 1.5)
        )
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onTapGesture(count: 2) {
            viewModel.selection = [item.id]
            viewModel.openItem(item)
        }
        .onTapGesture {
            if NSEvent.modifierFlags.contains(.command) {
                if isSelected {
                    viewModel.selection.remove(item.id)
                } else {
                    viewModel.selection.insert(item.id)
                }
            } else {
                viewModel.selection = [item.id]
            }
        }
        .contextMenu {
            itemContextMenu(item)
        }
        .help(item.gitTooltip ?? item.url.path)
    }

    @ViewBuilder
    private func itemContextMenu(_ item: FinderItem) -> some View {
        if !item.isDeletedPlaceholder {
            Button(item.isDirectory ? "Open Folder" : "Open") {
                viewModel.openItem(item)
            }
            Button("Quick Look") {
                viewModel.quickLook(item)
            }
            Button("Reveal in Finder") {
                viewModel.revealInFinder(item)
            }
            Divider()
        }
        Button("Copy Path") {
            viewModel.copyPath(item)
        }
        if viewModel.relativePath(for: item) != nil {
            Button("Copy Relative Path") {
                viewModel.copyRelativePath(item)
            }
        }
    }

    // MARK: - Native Finder Table

    private var fileTable: some View {
        Table(viewModel.displayedItems, selection: $viewModel.selection, sortOrder: $viewModel.sortOrder) {
            TableColumn("Name", value: \.name) { item in
                HStack(spacing: 7) {
                    Image(nsImage: item.icon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 17, height: 17)
                        .opacity(item.isDeletedPlaceholder ? 0.55 : 1.0)

                    if let mark = item.gitMark {
                        GitMarkBadge(mark: mark, size: 16)
                            .layoutPriority(1)
                            .help(item.gitTooltip ?? mark.title)
                    }

                    Text(item.name)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .strikethrough(item.isDeletedPlaceholder, color: .red)
                        .foregroundStyle(
                            item.isDeletedPlaceholder
                                ? .secondary
                                : (item.isHidden ? .secondary : .primary)
                        )

                    if let repoBadge = item.repoBadge {
                        Text(repoBadge)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 1.5)
                            .background(Color.accentColor.opacity(0.14), in: Capsule())
                            .foregroundStyle(Color.accentColor)
                            .layoutPriority(1)
                            .help("Git repository: \(repoBadge)")
                    } else if let agg = item.folderAggregate {
                        HStack(spacing: 3) {
                            Circle()
                                .fill(agg.dominantMark.color)
                                .frame(width: 6, height: 6)
                            Text("\(agg.changedCount)")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(agg.dominantMark.color)
                                .lineLimit(1)
                        }
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(agg.dominantMark.color.opacity(0.13), in: Capsule())
                        .layoutPriority(1)
                        .help(agg.tooltip)
                    }

                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .width(min: 240, ideal: 340)

            TableColumn("Git", value: \.statusSortRank) { item in
                if let mark = item.gitMark {
                    Text(mark.shortLabel)
                        .font(.caption)
                        .foregroundStyle(mark.color)
                        .help(item.gitTooltip ?? mark.title)
                } else if let agg = item.folderAggregate {
                    Text("\(agg.changedCount) changed")
                        .font(.caption)
                        .foregroundStyle(agg.dominantMark.color)
                        .help(agg.tooltip)
                } else if let summary = item.repoSummary {
                    Text(summary.isDirty ? "Dirty repo" : "Clean repo")
                        .font(.caption)
                        .foregroundStyle(summary.isDirty ? .orange : .secondary)
                } else {
                    Text("—")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            .width(min: 72, ideal: 88, max: 120)

            TableColumn("Date Modified", value: \.dateSortValue) { item in
                Text(item.formattedDate)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .width(min: 120, ideal: 150, max: 200)

            TableColumn("Size", value: \.sizeSortValue) { item in
                Text(item.formattedSize)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 60, ideal: 76, max: 100)

            TableColumn("Kind", value: \.kindDescription) { item in
                Text(item.kindDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .width(min: 80, ideal: 110, max: 180)
        }
        .contextMenu(forSelectionType: FinderItem.ID.self) { ids in
            if ids.count == 1, let id = ids.first, let item = viewModel.items.first(where: { $0.id == id }) {
                itemContextMenu(item)
            } else if ids.count > 1 {
                Button("Open Selected Files") {
                    viewModel.openItems(ids)
                }
            } else {
                Button("Refresh") {
                    viewModel.refresh()
                }
            }
        } primaryAction: { ids in
            viewModel.openItems(ids)
        }
    }

    // MARK: - Empty / Error / Breadcrumb

    private var emptyFolderView: some View {
        VStack(spacing: 10) {
            Image(systemName: viewModel.showChangedOnly || !viewModel.searchText.isEmpty ? "magnifyingglass" : "folder")
                .font(.system(size: 32))
                .foregroundStyle(.secondary)

            if let markFilter = viewModel.markFilter {
                Text("No \(markFilter.shortLabel) files in this folder")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Button("Clear Filter") {
                    viewModel.clearMarkFilter()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            } else if viewModel.showChangedOnly {
                Text("No Git changes in this folder")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Button("Show All Files") {
                    viewModel.toggleChangedOnly()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            } else if !viewModel.searchText.isEmpty {
                Text("No files matching \"\(viewModel.searchText)\"")
                    .font(.headline)
                    .foregroundStyle(.secondary)
            } else {
                Text("This folder is empty")
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func errorStateView(message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 32))
                .foregroundStyle(.orange)
            Text(message)
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 24)
            Button("Go Up") {
                viewModel.goUp()
            }
            .disabled(!viewModel.canGoUp)
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var pathBreadcrumbBar: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Array(viewModel.pathComponents.enumerated()), id: \.offset) { index, component in
                        if index > 0 {
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        Button(component.name) {
                            viewModel.navigate(to: component.url)
                        }
                        .buttonStyle(.plain)
                        .font(.caption)
                        .foregroundStyle(index == viewModel.pathComponents.count - 1 ? .primary : .secondary)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }

            if !viewModel.selection.isEmpty {
                Text("\(viewModel.selection.count) selected")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.trailing, 12)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Go to Folder Sheet

    private var goToFolderSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Go to Folder")
                .font(.headline)

            TextField("/path/to/folder or ~/Projects", text: $goToPathInput)
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    submitGoToFolder()
                }

            if let goToPathError {
                Text(goToPathError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Cancel") {
                    viewModel.isShowingGoToFolder = false
                }
                .keyboardShortcut(.cancelAction)

                Button("Go") {
                    submitGoToFolder()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 420)
    }

    private func submitGoToFolder() {
        if let error = viewModel.goToPath(goToPathInput) {
            goToPathError = error
        } else {
            viewModel.isShowingGoToFolder = false
        }
    }
}

struct GitMarkBadge: View {
    let mark: GitFileMark
    var size: CGFloat = 16

    var body: some View {
        Text(mark.rawValue)
            .font(.system(size: max(9, size * 0.62), weight: .bold, design: .monospaced))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(mark.color, in: RoundedRectangle(cornerRadius: max(3, size * 0.25)))
    }
}

private struct GitLegendPopover: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Git File Marks")
                .font(.headline)

            ForEach(GitFileMark.allCases) { mark in
                HStack(spacing: 8) {
                    GitMarkBadge(mark: mark, size: 18)
                    Text(mark.title)
                        .font(.callout)
                }
            }

            Divider()

            Text("Folders show either a repository badge (e.g. main *3) or a dot with the count of changed files inside.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(width: 260)
    }
}
