import AppKit
import SwiftLibGit2
import SwiftUI

final class DemoFinderAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct DemoFinderApp: App {
    @NSApplicationDelegateAdaptor(DemoFinderAppDelegate.self) private var appDelegate
    @StateObject private var viewModel: FinderViewModel

    init() {
        let initialURL: URL
        if let arg = CommandLine.arguments.dropFirst().first {
            let expanded = (arg as NSString).expandingTildeInPath
            initialURL = URL(fileURLWithPath: expanded, isDirectory: true).standardizedFileURL
        } else {
            let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
            if GitStatusBadge.isRepository(at: cwd) {
                initialURL = cwd
            } else {
                initialURL = FileManager.default.homeDirectoryForCurrentUser
            }
        }
        _viewModel = StateObject(wrappedValue: FinderViewModel(initialURL: initialURL))
    }

    var body: some Scene {
        WindowGroup {
            ContentView(viewModel: viewModel)
                .frame(minWidth: 920, minHeight: 560)
        }
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open Folder…") {
                    viewModel.openFolderPanel()
                }
                .keyboardShortcut("o", modifiers: .command)
            }

            CommandMenu("Go") {
                Button("Back") {
                    viewModel.goBack()
                }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(!viewModel.canGoBack)

                Button("Forward") {
                    viewModel.goForward()
                }
                .keyboardShortcut("]", modifiers: .command)
                .disabled(!viewModel.canGoForward)

                Button("Enclosing Folder") {
                    viewModel.goUp()
                }
                .keyboardShortcut(.upArrow, modifiers: .command)
                .disabled(!viewModel.canGoUp)

                Divider()

                Button("Go to Folder…") {
                    viewModel.isShowingGoToFolder = true
                }
                .keyboardShortcut("g", modifiers: [.command, .shift])
            }

            CommandGroup(after: .sidebar) {
                Button("List View") {
                    viewModel.viewMode = .list
                }
                .keyboardShortcut("1", modifiers: .command)

                Button("Grid View") {
                    viewModel.viewMode = .grid
                }
                .keyboardShortcut("2", modifiers: .command)

                Button("Quick Look") {
                    viewModel.quickLookSelection()
                }
                .keyboardShortcut("y", modifiers: .command)
                .disabled(viewModel.selectedItem == nil || viewModel.selectedItem?.isDeletedPlaceholder == true)

                Divider()

                Button(viewModel.showHiddenFiles ? "Hide Hidden Files" : "Show Hidden Files") {
                    viewModel.toggleHiddenFiles()
                }
                .keyboardShortcut(".", modifiers: [.command, .shift])

                Button(viewModel.showChangedOnly ? "Show All Files" : "Show Changed Files Only") {
                    viewModel.toggleChangedOnly()
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])

                Button(viewModel.showInspector ? "Hide Inspector" : "Show Inspector") {
                    viewModel.toggleInspector()
                }
                .keyboardShortcut("i", modifiers: [.command, .option])

                Divider()

                Button("Refresh") {
                    viewModel.refresh()
                }
                .keyboardShortcut("r", modifiers: .command)
            }
        }
    }
}
