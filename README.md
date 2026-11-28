# SidebarShell

A macOS 14+ SwiftUI package with a reusable window scene.

Run the included example from the package directory with `swift run SidebarShellDemo`.
In an Xcode app, add this directory as a local package, link the SidebarShell
library to the app target, and return a scene from your App body:

```swift
import SidebarShell
import SwiftUI

@main
struct NotesApp: App {
    var body: some Scene {
        SidebarShellScene(appID: "com.example.notes") { tab in
            if let tab {
                Text(tab.title)
            } else {
                Color.clear
            }
        }
    }
}
```

Use a stable, distinct app ID for each consuming app. Pinned tabs and sent chat
messages are saved under that app ID in Application Support. The scene accepts
initial pins and custom choices for picker mode. The host view decides what to do
with tab titles, including submitted search text. The chat sidebar saves sent
messages locally.

Command-S toggles the left sidebar, Command-Option-S toggles chat, Command-T
opens a tab, Command-W closes the selected tab, and Command-Shift-T restores the
most recently closed tab in the current window. Closing a pinned tab keeps its
pin visible and makes it inactive. Control-W also deactivates the selected pin.
Command-1 through Command-9 select tabs in display order. Drag a tab to reorder,
pin, unpin, split, or detach.
