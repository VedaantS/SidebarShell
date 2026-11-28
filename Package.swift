// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SidebarShell",
    platforms: [.macOS(.v14)],
    products: [.library(name: "SidebarShell", targets: ["SidebarShell"])],
    targets: [
        .target(name: "SidebarShell"),
        .executableTarget(name: "SidebarShellDemo", dependencies: ["SidebarShell"])
    ]
)
