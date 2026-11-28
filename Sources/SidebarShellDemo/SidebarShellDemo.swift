import AppKit
import SidebarShell
import SwiftUI

@main
struct SidebarShellDemo: App {
    @NSApplicationDelegateAdaptor(ActivationDelegate.self) private var delegate

    var body: some Scene {
        SidebarShellScene(
            appID: "com.example.sidebarshell.demo",
            newTabMode: .picker,
            choices: [
                TabChoice("Blank Tab"),
                TabChoice("Notes", icon: "note.text"),
                TabChoice("Files", icon: "folder")
            ]
        ) { tab in
            if let tab {
                Text(tab.title)
            } else {
                Color.clear
            }
        }
    }
}

final class ActivationDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        DispatchQueue.main.async { NSApp.activate() }
    }
}
