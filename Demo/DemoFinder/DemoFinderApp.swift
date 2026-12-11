import AppKit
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
            initialURL = FileManager.default.homeDirectoryForCurrentUser
        }
        _viewModel = StateObject(wrappedValue: FinderViewModel(initialURL: initialURL))
    }

    var body: some Scene {
        WindowGroup {
            ContentView(viewModel: viewModel)
                .frame(minWidth: 780, minHeight: 500)
        }
        .commands {
            CommandGroup(after: .sidebar) {
                Button(viewModel.showHiddenFiles ? "Hide Hidden Files" : "Show Hidden Files") {
                    viewModel.toggleHiddenFiles()
                }
                .keyboardShortcut(".", modifiers: [.command, .shift])

                Button("Refresh") {
                    viewModel.refresh()
                }
                .keyboardShortcut("r", modifiers: .command)
            }
        }
    }
}
