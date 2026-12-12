import SwiftLibGit2
import SwiftUI

struct InspectorView: View {
    @ObservedObject var viewModel: FinderViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let item = viewModel.selectedItem {
                    singleItemInspector(item)
                } else if viewModel.selection.count > 1 {
                    multiSelectionInspector
                } else {
                    currentFolderInspector
                }
            }
            .padding(14)
        }
        .frame(width: 260)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    @ViewBuilder
    private func singleItemInspector(_ item: FinderItem) -> some View {
        VStack(spacing: 8) {
            Image(nsImage: item.icon)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 56, height: 56)
                .opacity(item.isDeletedPlaceholder ? 0.55 : 1.0)

            Text(item.name)
                .font(.headline)
                .multilineTextAlignment(.center)
                .lineLimit(3)

            Text(item.kindDescription)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)

        Divider()

        VStack(alignment: .leading, spacing: 8) {
            Text("Git Status")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            if let mark = item.gitMark, let change = item.gitChange {
                HStack(spacing: 8) {
                    GitMarkBadge(mark: mark, size: 20)
                    Text(mark.title)
                        .font(.callout.weight(.medium))
                }

                let flags = GitFileMark.detailFlags(for: change)
                if !flags.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(flags, id: \.self) { flag in
                            Label(flag, systemImage: "circle.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .labelStyle(DotLabelStyle(color: mark.color))
                        }
                    }
                    .padding(.top, 2)
                }

                if let oldPath = change.oldPath {
                    inspectorRow(label: "Previous", value: oldPath)
                }
            } else if let summary = item.repoSummary {
                repoSummaryCard(summary: summary, title: "Nested Repository")
            } else if let aggregate = item.folderAggregate {
                HStack(spacing: 8) {
                    GitMarkBadge(mark: aggregate.dominantMark, size: 18)
                    Text("\(aggregate.changedCount) changed inside")
                        .font(.callout.weight(.medium))
                }
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(GitFileMark.allCases) { mark in
                        if let count = aggregate.countsByMark[mark], count > 0 {
                            HStack {
                                GitMarkBadge(mark: mark, size: 14)
                                Text(mark.shortLabel)
                                    .font(.caption)
                                Spacer()
                                Text("\(count)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .padding(.top, 2)
            } else {
                Text(viewModel.isInsideRepository ? "Clean (unmodified)" : "Not in a Git repository")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }

        Divider()

        VStack(alignment: .leading, spacing: 6) {
            Text("Information")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            inspectorRow(label: "Size", value: item.formattedSize)
            inspectorRow(label: "Modified", value: item.formattedDate)
            inspectorRow(label: "Path", value: item.url.path)
        }

        if !item.isDeletedPlaceholder {
            Divider()

            VStack(spacing: 6) {
                Button {
                    viewModel.openItem(item)
                } label: {
                    Label(item.isDirectory ? "Open Folder" : "Open File", systemImage: item.isDirectory ? "folder" : "arrow.up.forward.app")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                HStack(spacing: 6) {
                    Button {
                        viewModel.quickLook(item)
                    } label: {
                        Label("Quick Look", systemImage: "eye")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        viewModel.revealInFinder(item)
                    } label: {
                        Label("Finder", systemImage: "magnifyingglass")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                HStack(spacing: 6) {
                    Button {
                        viewModel.copyPath(item)
                    } label: {
                        Label("Copy Path", systemImage: "doc.on.doc")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    if viewModel.relativePath(for: item) != nil {
                        Button {
                            viewModel.copyRelativePath(item)
                        } label: {
                            Label("Relative", systemImage: "link")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("Copy path relative to repository root")
                    }
                }
            }
        }
    }

    private var multiSelectionInspector: some View {
        let selected = viewModel.selectedItems
        let changedCount = selected.filter(\.hasGitActivity).count
        let totalSize = selected.compactMap { $0.isDirectory ? nil : $0.size }.reduce(0, +)
        let formattedTotal = ByteCountFormatter.string(fromByteCount: totalSize, countStyle: .file)

        return VStack(alignment: .leading, spacing: 12) {
            VStack(spacing: 6) {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 36))
                    .foregroundStyle(.secondary)
                Text("\(selected.count) items selected")
                    .font(.headline)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)

            Divider()

            inspectorRow(label: "Git Changed", value: "\(changedCount)")
            inspectorRow(label: "Files Size", value: formattedTotal)
        }
    }

    @ViewBuilder
    private var currentFolderInspector: some View {
        VStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: viewModel.currentURL.path))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 52, height: 52)

            Text(viewModel.currentURL.lastPathComponent.isEmpty ? "/" : viewModel.currentURL.lastPathComponent)
                .font(.headline)
                .multilineTextAlignment(.center)

            Text("\(viewModel.items.count) items")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)

        Divider()

        switch viewModel.repoBanner {
        case .notARepository:
            VStack(alignment: .leading, spacing: 6) {
                Text("Git Repository")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text("This folder is not inside a Git repository.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

        case let .repository(rootURL, _, summary, isDetached, isEmptyRepo, changeCount, errorNote):
            if let summary {
                repoSummaryCard(summary: summary, title: "Current Repository")
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Current Repository")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    if isDetached {
                        inspectorRow(label: "HEAD", value: "Detached")
                    } else if isEmptyRepo {
                        inspectorRow(label: "State", value: "No commits yet")
                    }
                    inspectorRow(label: "Changed", value: "\(changeCount)")
                }
            }

            if let rootURL {
                inspectorRow(label: "Repo Root", value: rootURL.path)
            }
            if let errorNote {
                Text(errorNote)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }

        Divider()

        VStack(alignment: .leading, spacing: 6) {
            Text("Engine")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            inspectorRow(label: "libgit2", value: LibGit2.version)
            inspectorRow(label: "Features", value: LibGit2.features.joined(separator: ", "))
        }
    }

    private func repoSummaryCard(summary: GitStatusSummary, title: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            inspectorRow(label: "Branch", value: summary.branch ?? "Detached / Unborn")

            changeBreakdownBar(summary: summary)

            if summary.ahead > 0 || summary.behind > 0 {
                inspectorRow(label: "Upstream", value: "↑\(summary.ahead)  ↓\(summary.behind)")
            }
            inspectorRow(label: "Staged", value: "\(summary.staged)")
            inspectorRow(label: "Working Tree", value: "\(summary.changed)")
            if summary.conflicted > 0 {
                inspectorRow(label: "Conflicted", value: "\(summary.conflicted)")
            }
        }
    }

    /// staged / working tree / conflicted 비율을 한 줄 막대로 보여준다.
    @ViewBuilder
    private func changeBreakdownBar(summary: GitStatusSummary) -> some View {
        let total = summary.staged + summary.changed + summary.conflicted
        if total == 0 {
            Label("Working tree clean", systemImage: "checkmark.circle.fill")
                .font(.caption.weight(.medium))
                .foregroundStyle(.green)
                .padding(.vertical, 2)
        } else {
            VStack(alignment: .leading, spacing: 5) {
                GeometryReader { geometry in
                    HStack(spacing: 2) {
                        breakdownSegment(count: summary.staged, total: total, color: .green, width: geometry.size.width)
                        breakdownSegment(count: summary.changed, total: total, color: .orange, width: geometry.size.width)
                        breakdownSegment(count: summary.conflicted, total: total, color: .purple, width: geometry.size.width)
                    }
                }
                .frame(height: 8)
                .clipShape(Capsule())

                HStack(spacing: 10) {
                    breakdownLegend(label: "Staged", count: summary.staged, color: .green)
                    breakdownLegend(label: "Modified", count: summary.changed, color: .orange)
                    if summary.conflicted > 0 {
                        breakdownLegend(label: "Conflict", count: summary.conflicted, color: .purple)
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    @ViewBuilder
    private func breakdownSegment(count: Int, total: Int, color: Color, width: CGFloat) -> some View {
        if count > 0 {
            color
                .frame(width: max(6, width * CGFloat(count) / CGFloat(total)))
        }
    }

    private func breakdownLegend(label: String, count: Int, color: Color) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text("\(label) \(count)")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func inspectorRow(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.tertiary)
            Text(value)
                .font(.caption)
                .foregroundStyle(.primary)
                .textSelection(.enabled)
        }
    }
}

private struct DotLabelStyle: LabelStyle {
    let color: Color

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            configuration.title
        }
    }
}
