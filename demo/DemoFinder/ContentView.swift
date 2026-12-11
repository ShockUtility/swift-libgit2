import SwiftUI

struct ContentView: View {
    @ObservedObject var viewModel: FinderViewModel

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            detailPane
        }
        .navigationTitle(viewModel.currentURL.lastPathComponent.isEmpty ? "/" : viewModel.currentURL.lastPathComponent)
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button(action: viewModel.goBack) {
                    Image(systemName: "chevron.left")
                }
                .disabled(!viewModel.canGoBack)
                .help("Back")

                Button(action: viewModel.goForward) {
                    Image(systemName: "chevron.right")
                }
                .disabled(!viewModel.canGoForward)
                .help("Forward")

                Button(action: viewModel.goUp) {
                    Image(systemName: "arrow.up")
                }
                .disabled(!viewModel.canGoUp)
                .help("Enclosing Folder")
            }

            ToolbarItemGroup(placement: .automatic) {
                Button(action: viewModel.toggleHiddenFiles) {
                    Image(systemName: viewModel.showHiddenFiles ? "eye" : "eye.slash")
                }
                .help(viewModel.showHiddenFiles ? "Hide Hidden Files (⌘⇧.)" : "Show Hidden Files (⌘⇧.)")

                Button(action: viewModel.refresh) {
                    Image(systemName: "arrow.clockwise")
                }
                .help("Refresh (⌘R)")
            }
        }
    }

    private var sidebar: some View {
        List {
            Section("Favorites") {
                ForEach(viewModel.sidebarLocations) { location in
                    Button {
                        viewModel.navigate(to: location.url)
                    } label: {
                        Label(location.title, systemImage: location.systemImage)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .padding(.vertical, 2)
                    .listRowBackground(
                        viewModel.currentURL.standardizedFileURL == location.url.standardizedFileURL
                            ? Color.accentColor.opacity(0.18)
                            : Color.clear
                    )
                }
            }
        }
        .listStyle(.sidebar)
        .frame(minWidth: 180)
    }

    private var detailPane: some View {
        VStack(spacing: 0) {
            repoStatusBar
            Divider()

            if let errorMessage = viewModel.errorMessage {
                errorStateView(message: errorMessage)
            } else if viewModel.items.isEmpty {
                emptyFolderView
            } else {
                fileListHeader
                Divider()
                fileList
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
            case let .repository(label, isDetached, isEmptyRepo, changeCount, errorNote):
                Image(systemName: "arrow.triangle.branch")
                    .foregroundStyle(isDetached ? .purple : .accentColor)
                Text(label)
                    .font(.caption.weight(.semibold))
                if isDetached {
                    Text("Detached HEAD")
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.purple.opacity(0.14), in: Capsule())
                        .foregroundStyle(.purple)
                } else if isEmptyRepo {
                    Text("No commits yet")
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.14), in: Capsule())
                        .foregroundStyle(.secondary)
                }
                if let errorNote {
                    Text(errorNote)
                        .font(.caption)
                        .foregroundStyle(.red)
                } else {
                    Text("• \(changeCount) changed")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text("\(viewModel.items.count) items")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var fileListHeader: some View {
        HStack(spacing: 8) {
            Text("Name")
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("Date Modified")
                .frame(width: 150, alignment: .leading)
            Text("Size")
                .frame(width: 72, alignment: .trailing)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14)
        .padding(.vertical, 5)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private var fileList: some View {
        List(viewModel.items, selection: $viewModel.selectedItemID) { item in
            FileRowView(item: item)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    viewModel.openItem(item)
                }
                .tag(item.id)
        }
        .listStyle(.inset(alternatesRowBackgrounds: true))
    }

    private var emptyFolderView: some View {
        VStack(spacing: 8) {
            Image(systemName: "folder")
                .font(.system(size: 32))
                .foregroundStyle(.secondary)
            Text("This folder is empty")
                .font(.headline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func errorStateView(message: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 32))
                .foregroundStyle(.orange)
            Text(message)
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var pathBreadcrumbBar: some View {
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
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct FileRowView: View {
    let item: FinderItem

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: item.icon)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 18, height: 18)
                .opacity(item.isDeletedPlaceholder ? 0.55 : 1.0)

            if let mark = item.gitMark {
                Text(mark.rawValue)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
                    .frame(width: 16, height: 16)
                    .background(mark.color, in: RoundedRectangle(cornerRadius: 4))
                    .help(item.gitTooltip ?? mark.title)
            }

            Text(item.name)
                .lineLimit(1)
                .truncationMode(.middle)
                .strikethrough(item.isDeletedPlaceholder, color: .red)
                .foregroundStyle(item.isDeletedPlaceholder ? .secondary : .primary)

            if let repoBadge = item.repoBadge {
                Text(repoBadge)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.14), in: Capsule())
                    .foregroundStyle(Color.accentColor)
                    .help("Git repository: \(repoBadge)")
            }

            Spacer(minLength: 8)

            Text(item.formattedDate)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 150, alignment: .leading)

            Text(item.formattedSize)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 72, alignment: .trailing)
        }
        .padding(.vertical, 2)
    }
}
