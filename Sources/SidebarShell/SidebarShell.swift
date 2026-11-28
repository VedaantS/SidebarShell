import AppKit
import Combine
import Darwin
import SwiftUI

public enum NewTabMode {
    case direct, picker, search
}

public struct DemoTab: Codable, Hashable, Identifiable {
    public var id: UUID
    public var title: String
    public var icon: String
    public var isPinned: Bool
    public var location: URL?

    public init(id: UUID = UUID(), title: String, icon: String = "square", isPinned: Bool = false, location: URL? = nil) {
        self.id = id
        self.title = title
        self.icon = icon
        self.isPinned = isPinned
        self.location = location
    }
}

public struct TabChoice: Identifiable {
    public let id = UUID()
    public let title: String
    public let icon: String

    public init(_ title: String, icon: String = "square") {
        self.title = title
        self.icon = icon
    }
}

public typealias SidebarTabPicker = (@escaping (DemoTab) -> Void) -> AnyView
public typealias SidebarSearchPicker = (String, @escaping (DemoTab) -> Void) -> AnyView

@MainActor
public struct SidebarShellScene<Content: View>: Scene {
    @StateObject private var store: SidebarStore
    private let mode: NewTabMode
    private let choices: [TabChoice]
    private let content: (DemoTab?) -> Content
    private let makeTab: (DemoTab?) -> DemoTab
    private let picker: SidebarTabPicker?
    private let customSearchPicker: SidebarSearchPicker?
    private let paneBackground: Color?
    private let shellBackground: Color?
    private let sidebarBackground: Color?
    private let sidebarFontName: String?
    private let sidebarSelectionTint: Color?
    private let sidebarColorScheme: ColorScheme?
    private let tint: Color?
    private let squareChrome: Bool
    private let sidebarTracking: CGFloat
    private let closePinnedTabWithControlW: Bool
    private let onCloseTab: (DemoTab) -> Void
    private let detachedScene = "SidebarShell.Detached"

    public init(
        appID: String,
        newTabMode: NewTabMode = .search,
        choices: [TabChoice] = [TabChoice("Blank Tab")],
        initialPins: [DemoTab] = [],
        addedPins: [DemoTab] = [],
        picker: SidebarTabPicker? = nil,
        searchPicker: SidebarSearchPicker? = nil,
        makeTab: @escaping (DemoTab?) -> DemoTab = { _ in DemoTab(title: "New Tab") },
        paneBackground: Color? = nil,
        shellBackground: Color? = nil,
        sidebarBackground: Color? = nil,
        sidebarFontName: String? = nil,
        sidebarTracking: CGFloat = 0,
        sidebarSelectionTint: Color? = nil,
        sidebarColorScheme: ColorScheme? = nil,
        tint: Color? = nil,
        squareChrome: Bool = false,
        closePinnedTabWithControlW: Bool = true,
        onCloseTab: @escaping (DemoTab) -> Void = { _ in },
        @ViewBuilder content: @escaping (DemoTab?) -> Content
    ) {
        _store = StateObject(wrappedValue: SidebarStore(appID: appID, initialPins: initialPins, addedPins: addedPins))
        mode = newTabMode
        self.choices = choices
        self.makeTab = makeTab
        self.picker = picker
        self.customSearchPicker = searchPicker
        self.paneBackground = paneBackground
        self.shellBackground = shellBackground
        self.sidebarBackground = sidebarBackground
        self.sidebarFontName = sidebarFontName
        self.sidebarTracking = sidebarTracking
        self.sidebarSelectionTint = sidebarSelectionTint
        self.sidebarColorScheme = sidebarColorScheme
        self.tint = tint
        self.squareChrome = squareChrome
        self.closePinnedTabWithControlW = closePinnedTabWithControlW
        self.onCloseTab = onCloseTab
        self.content = content
    }

    public var body: some Scene {
        WindowGroup {
            window()
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 900, height: 560)

        WindowGroup("Detached Tab", id: detachedScene, for: DemoTab.self) { $tab in
            window(tab)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 900, height: 560)
    }

    private func window(_ tab: DemoTab? = nil) -> some View {
        ShellWindow(
            detached: tab, detachedScene: detachedScene, mode: mode, choices: choices,
            picker: picker, searchPicker: customSearchPicker, makeTab: makeTab, paneBackground: paneBackground,
            shellBackground: shellBackground,
            sidebarBackground: sidebarBackground, sidebarFontName: sidebarFontName,
            sidebarTracking: sidebarTracking, sidebarSelectionTint: sidebarSelectionTint,
            sidebarColorScheme: sidebarColorScheme,
            squareChrome: squareChrome, closePinnedTabWithControlW: closePinnedTabWithControlW,
            onCloseTab: onCloseTab, content: content
        )
        .environmentObject(store)
        .tint(tint)
        .accentColor(tint)
    }
}

private struct Message: Codable, Equatable, Identifiable {
    var id = UUID()
    var text: String
}

private struct SidebarState: Codable, Equatable {
    var pins: [DemoTab] = []
    var messages: [Message] = []
    var addedPinIDs: Set<UUID>?
}

@MainActor
private final class SidebarStore: ObservableObject {
    @Published private(set) var state = SidebarState()
    @Published var failure: String?
    private let directory: URL
    private let initial: SidebarState

    init(appID: String, initialPins: [DemoTab], addedPins: [DemoTab]) {
        precondition(
            appID.range(of: #"^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$"#, options: .regularExpression) != nil,
            "Provide a unique reverse-DNS app ID."
        )
        directory = URL.applicationSupportDirectory
            .appendingPathComponent(appID, isDirectory: true)
            .appendingPathComponent("SidebarShell", isDirectory: true)
        var seen = Set<UUID>()
        initial = SidebarState(pins: initialPins.compactMap { tab in
            guard seen.insert(tab.id).inserted else { return nil }
            var pin = tab
            pin.isPinned = true
            return pin
        })
        let _ = edit { state in
            guard !addedPins.isEmpty else { return }
            var applied = state.addedPinIDs ?? []
            for var pin in addedPins where applied.insert(pin.id).inserted {
                guard !state.pins.contains(where: { $0.id == pin.id }) else { continue }
                pin.isPinned = true
                state.pins.append(pin)
            }
            state.addedPinIDs = applied
        }
    }

    func refresh() {
        do {
            let updated = try transaction()
            if state != updated { state = updated }
        } catch {
            // An explicit edit reports the error to the user.
        }
    }

    @discardableResult
    func edit(_ change: (inout SidebarState) -> Void) -> Bool {
        do {
            state = try transaction(write: true, change)
            failure = nil
            return true
        } catch {
            failure = error.localizedDescription
            return false
        }
    }

    private func transaction(write: Bool = false, _ change: (inout SidebarState) -> Void = { _ in }) throws -> SidebarState {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fd = directory.appendingPathComponent("sidebar.lock").path.withCString {
            Darwin.open($0, O_CREAT | O_RDWR, mode_t(0o600))
        }
        guard fd >= 0 else { throw posixError() }
        defer { _ = Darwin.close(fd) }
        guard flock(fd, LOCK_EX) == 0 else { throw posixError() }
        defer { _ = flock(fd, LOCK_UN) }

        let url = directory.appendingPathComponent("sidebar.json")
        let exists = FileManager.default.fileExists(atPath: url.path)
        var current = exists ? try JSONDecoder().decode(SidebarState.self, from: Data(contentsOf: url)) : initial
        change(&current)
        if !exists || write {
            try JSONEncoder().encode(current).write(to: url, options: .atomic)
        }
        return current
    }

    private func posixError() -> NSError {
        NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
    }
}

private enum Area: Hashable { case window, sidebar, pins, pane, tab(UUID) }
private let dragSpace = "SidebarShell.Drag"

private struct Frames: PreferenceKey {
    static var defaultValue: [Area: CGRect] { [:] }
    static func reduce(value: inout [Area: CGRect], nextValue: () -> [Area: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private extension View {
    func measure(_ area: Area) -> some View {
        background {
            GeometryReader { proxy in
                Color.clear.preference(key: Frames.self, value: [area: proxy.frame(in: .named(dragSpace))])
            }
        }
    }
}

private struct Insertion {
    var pinned: Bool
    var before: UUID?
}

private struct ShellWindow<Content: View>: View {
    private enum ClosedTab {
        case pin(UUID)
        case regular(DemoTab, index: Int)
    }

    @EnvironmentObject private var store: SidebarStore
    @Environment(\.openWindow) private var openWindow
    @Environment(\.colorScheme) private var scheme
    @State private var regular: [DemoTab]
    @State private var closedTabs: [ClosedTab] = []
    @State private var inactivePins: Set<UUID> = []
    @State private var hiddenPins: Set<UUID> = []
    @State private var selected: UUID?
    @State private var secondary: UUID?
    @State private var split = false
    @State private var showLeft = true
    @State private var showRight = false
    @State private var showModal = false
    @State private var query = ""
    @State private var modalQuery = ""
    @State private var draft = ""
    @State private var frames: [Area: CGRect] = [:]
    @GestureState private var dragPoint: CGPoint?
    @FocusState private var modalFocused: Bool

    let detachedScene: String
    let mode: NewTabMode
    let choices: [TabChoice]
    let makeTab: (DemoTab?) -> DemoTab
    let picker: SidebarTabPicker?
    let customSearchPicker: SidebarSearchPicker?
    let paneBackground: Color?
    let shellBackground: Color?
    let sidebarBackground: Color?
    let sidebarFontName: String?
    let sidebarTracking: CGFloat
    let sidebarSelectionTint: Color?
    let sidebarColorScheme: ColorScheme?
    let squareChrome: Bool
    let closePinnedTabWithControlW: Bool
    let onCloseTab: (DemoTab) -> Void
    let content: (DemoTab?) -> Content
    private let clock = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    init(
        detached: DemoTab?, detachedScene: String, mode: NewTabMode, choices: [TabChoice],
        picker: SidebarTabPicker?, searchPicker: SidebarSearchPicker?, makeTab: @escaping (DemoTab?) -> DemoTab,
        paneBackground: Color?, shellBackground: Color?, sidebarBackground: Color?, sidebarFontName: String?,
        sidebarTracking: CGFloat, sidebarSelectionTint: Color?, sidebarColorScheme: ColorScheme?, squareChrome: Bool,
        closePinnedTabWithControlW: Bool,
        onCloseTab: @escaping (DemoTab) -> Void,
        content: @escaping (DemoTab?) -> Content
    ) {
        self.detachedScene = detachedScene
        self.mode = mode
        self.choices = choices
        self.makeTab = makeTab
        self.picker = picker
        self.customSearchPicker = searchPicker
        self.paneBackground = paneBackground
        self.shellBackground = shellBackground
        self.sidebarBackground = sidebarBackground
        self.sidebarFontName = sidebarFontName
        self.sidebarTracking = sidebarTracking
        self.sidebarSelectionTint = sidebarSelectionTint
        self.sidebarColorScheme = sidebarColorScheme
        self.squareChrome = squareChrome
        self.closePinnedTabWithControlW = closePinnedTabWithControlW
        self.onCloseTab = onCloseTab
        self.content = content
        _regular = State(initialValue: detached.flatMap { $0.isPinned ? nil : [$0] } ?? [])
        _selected = State(initialValue: detached?.id)
    }

    private var pins: [DemoTab] { store.state.pins.filter { !hiddenPins.contains($0.id) } }
    private var tabs: [DemoTab] { pins + regular }

    var body: some View {
        HStack(spacing: 0) {
            if showLeft {
                sidebar
                    .environment(\.colorScheme, sidebarColorScheme ?? scheme)
                    .background(sidebarBackground ?? chromeBackground)
            }
            mainPane.measure(.pane)
            if showRight {
                chat
                    .environment(\.colorScheme, sidebarColorScheme ?? scheme)
                    .background(sidebarBackground ?? chromeBackground)
            }
        }
        .frame(minWidth: 800, minHeight: 420)
        .background(shellBackground ?? paneBackground ?? (scheme == .dark ? Color(red: 0.17, green: 0.16, blue: 0.20) : Color(red: 0.90, green: 0.88, blue: 0.94)))
        .measure(.window)
        .coordinateSpace(name: dragSpace)
        .onPreferenceChange(Frames.self) { frames = $0 }
        .ignoresSafeArea()
        .overlay(alignment: .topLeading) {
            WindowControls(showLights: showLeft, squareChrome: squareChrome, shortcut: shortcut)
                .frame(width: squareChrome && showLeft ? 260 : 0, height: squareChrome && showLeft ? 42 : 0)
        }
        .onAppear { reconcile() }
        .onReceive(clock) { _ in store.refresh() }
        .onChange(of: store.state.pins) { _, _ in reconcile() }
        .sheet(isPresented: $showModal) { modal }
        .alert("Sidebar storage error", isPresented: Binding(
            get: { store.failure != nil },
            set: { if !$0 { store.failure = nil } }
        )) {
            Button("OK") { store.failure = nil }
        } message: {
            Text(store.failure ?? "")
        }
    }

    private var chromeBackground: Color {
        shellBackground != nil || paneBackground == nil ? .clear : Color(nsColor: .windowBackgroundColor)
    }

    private var sidebar: some View {
        VStack(spacing: 8) {
            if mode == .search {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search or enter a URL", text: $query)
                        .textFieldStyle(.plain)
                        .onSubmit {
                            if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                if customSearchPicker == nil {
                                    addSearch(query)
                                } else {
                                    modalQuery = query
                                    showModal = true
                                }
                            }
                        }
                }
                .padding(.horizontal, 10)
                .frame(width: 228, height: 34)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
            }

            ScrollView {
                VStack(spacing: 4) {
                    VStack(spacing: 4) {
                        PinnedSectionTitle(title: "Pinned", fontName: sidebarFontName, tracking: sidebarTracking)
                        if !pins.isEmpty {
                            PinnedGrid {
                                ForEach(pins) { tab in tabView(tab) }
                            }
                        }
                    }
                    .padding(.bottom, 6)
                    .measure(.pins)

                    Divider().padding(.horizontal, 8)
                    Button(action: requestTab) {
                        Label("New Tab", systemImage: "plus")
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    ForEach(regular) { tab in tabView(tab) }
                }
            }
            .scrollIndicators(.hidden)
        }
        .font(sidebarFontName.map { .custom($0, size: 13) } ?? .system(size: 13, weight: .medium))
        .tracking(13 * sidebarTracking)
        .padding(.horizontal, 8)
        .padding(.top, 52)
        .padding(.bottom, 10)
        .frame(width: 260)
        .measure(.sidebar)
    }

    private func tabView(_ tab: DemoTab) -> some View {
        TabItem(
            tab: tab, selected: selected == tab.id || secondary == tab.id,
            selectionTint: sidebarSelectionTint, squareChrome: squareChrome,
            select: { select(tab.id) }, close: { close(tab) }
        ) {
            DragGesture(minimumDistance: 5, coordinateSpace: .named(dragSpace))
                .updating($dragPoint) { value, location, _ in location = value.location }
                .onEnded { finishDrag(tab, at: $0.location) }
        }
        .measure(.tab(tab.id))
        .contextMenu {
            Button(tab.isPinned ? "Unpin Tab" : "Pin Tab") {
                move(tab, to: Insertion(pinned: !tab.isPinned, before: nil))
            }
            if tab.isPinned {
                Picker("Change Icon", selection: Binding(
                    get: { tab.icon },
                    set: { icon in
                        store.edit { state in
                            guard let index = state.pins.firstIndex(where: { $0.id == tab.id }) else { return }
                            state.pins[index].icon = icon
                        }
                    }
                )) {
                    if !PinnedSymbol.allCases.contains(where: { $0.rawValue == tab.icon }) {
                        Label("Current Icon", systemImage: tab.icon).tag(tab.icon)
                    }
                    ForEach(PinnedSymbol.allCases, id: \.rawValue) { symbol in
                        Label(symbol.title, systemImage: symbol.rawValue).tag(symbol.rawValue)
                    }
                }
                .pickerStyle(.menu)
            }
            Button("Move to New Window") { detach(tab) }
            Button("Close Tab") { close(tab) }
        }
    }

    private var mainPane: some View {
        Group {
            if split {
                HSplitView {
                    pane(selected).frame(minWidth: 100)
                    pane(secondary).frame(minWidth: 100)
                }
            } else {
                pane(selected)
            }
        }
        .padding(paneBackground == nil ? 10 : 0)
        .overlay(alignment: .trailing) {
            if let dragPoint, isSplitTarget(dragPoint) {
                GeometryReader { proxy in
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.accentColor.opacity(0.16))
                        .frame(width: proxy.size.width / 2)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .padding(10)
                .allowsHitTesting(false)
            }
        }
    }

    private func pane(_ id: UUID?) -> some View {
        content(tabs.first { $0.id == id })
            .id(id)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(paneBackground ?? Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: paneBackground == nil ? 14 : 0, style: .continuous))
    }

    private var chat: some View {
        VStack(spacing: 8) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .trailing, spacing: 8) {
                        ForEach(store.state.messages) { message in
                            Text(message.text)
                                .textSelection(.enabled)
                                .padding(8)
                                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
                                .id(message.id)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .onChange(of: store.state.messages.last?.id, initial: true) { _, id in
                    if let id { proxy.scrollTo(id, anchor: .bottom) }
                }
            }
            HStack(spacing: 8) {
                TextField("Message", text: $draft).textFieldStyle(.plain).onSubmit(send)
                Button(action: send) {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 19))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Send message")
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(10)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
        }
        .font(sidebarFontName.map { .custom($0, size: 13) } ?? .system(size: 13))
        .tracking(13 * sidebarTracking)
        .padding(10)
        .frame(width: 260)
    }

    @ViewBuilder
    private var modal: some View {
        switch mode {
        case .direct:
            EmptyView()
        case .picker:
            if let picker {
                picker(add)
                    .onExitCommand { showModal = false }
            } else {
                defaultPicker
            }
        case .search:
            if let customSearchPicker {
                customSearchPicker(modalQuery, add)
                    .onExitCommand { showModal = false }
            } else {
                searchPicker
            }
        }
    }

    private var defaultPicker: some View {
        VStack(alignment: .leading, spacing: 4) {
            PinnedSectionTitle(title: "New Tab")
            if !choices.isEmpty {
                let rows = (choices.count - 1) / PinnedGridLayout.columnCount + 1
                let visibleRows = CGFloat(min(rows, 6))
                ScrollView {
                    PinnedGrid {
                        ForEach(choices) { choice in
                            Button { add(DemoTab(title: choice.title, icon: choice.icon)) } label: {
                                PinnedIcon(symbol: choice.icon)
                            }
                            .buttonStyle(PinnedChoiceStyle())
                            .accessibilityLabel(choice.title)
                            .help(choice.title)
                        }
                    }
                }
                .frame(height: visibleRows * PinnedGridLayout.tileHeight + (visibleRows - 1) * PinnedGridLayout.spacing)
            }
        }
        .padding(8)
        .frame(width: 260)
        .onExitCommand { showModal = false }
    }

    private var searchPicker: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search or enter a URL", text: $modalQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 17))
                .focused($modalFocused)
                .onSubmit { addSearch(modalQuery) }
        }
        .padding(18)
        .frame(width: 480)
        .onAppear { modalFocused = true }
        .onExitCommand { showModal = false }
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty, store.edit({ $0.messages.append(Message(text: text)) }) { draft = "" }
    }

    private func requestTab() {
        if mode == .direct {
            let activeID = selected ?? secondary
            add(makeTab(tabs.first { $0.id == activeID }))
        } else {
            modalQuery = ""
            showModal = true
        }
    }

    private func addSearch(_ input: String) {
        let title = input.trimmingCharacters(in: .whitespacesAndNewlines)
        add(DemoTab(title: title.isEmpty ? "New Tab" : title, icon: "magnifyingglass"))
    }

    private func add(_ tab: DemoTab) {
        if !store.state.pins.contains(where: { $0.id == tab.id }),
           !regular.contains(where: { $0.id == tab.id }) {
            if tab.isPinned {
                guard store.edit({ $0.pins.append(tab) }) else { return }
            } else {
                regular.append(tab)
            }
        }
        hiddenPins.remove(tab.id)
        select(tab.id)
        query = ""
        showModal = false
    }

    private func select(_ id: UUID) {
        reactivatePin(id)
        if secondary == id { secondary = selected }
        selected = id
    }

    private func reactivatePin(_ id: UUID) {
        guard inactivePins.remove(id) != nil else { return }
        closedTabs.removeAll {
            if case .pin(let pinID) = $0 { return pinID == id }
            return false
        }
    }

    private func reconcile() {
        let sharedIDs = Set(store.state.pins.map(\.id))
        hiddenPins.formIntersection(sharedIDs)
        inactivePins.formIntersection(sharedIDs)
        regular.removeAll { sharedIDs.contains($0.id) }
        let ids = Set(tabs.map(\.id))
        if let secondary, !ids.contains(secondary) {
            self.secondary = nil
            split = false
        }
        if let selected, ids.contains(selected) { return }
        selected = tabs.first { $0.id != secondary && !inactivePins.contains($0.id) }?.id
    }

    private func close(_ tab: DemoTab) {
        if tab.isPinned {
            guard selected == tab.id || secondary == tab.id else { return }
            inactivePins.insert(tab.id)
            closedTabs.append(.pin(tab.id))
        } else {
            guard let index = regular.firstIndex(where: { $0.id == tab.id }) else { return }
            regular.remove(at: index)
            closedTabs.append(.regular(tab, index: index))
            onCloseTab(tab)
        }
        if secondary == tab.id {
            secondary = nil
            split = false
        } else if selected == tab.id {
            selected = secondary
            secondary = nil
            split = false
        }
        reconcile()
    }

    private func restoreTab() {
        while let closed = closedTabs.popLast() {
            switch closed {
            case .pin(let id):
                guard inactivePins.contains(id), pins.contains(where: { $0.id == id }) else { continue }
                select(id)
            case .regular(let tab, let index):
                guard !tabs.contains(where: { $0.id == tab.id }) else { continue }
                regular.insert(tab, at: min(index, regular.count))
                select(tab.id)
            }
            return
        }
    }

    private func detach(_ tab: DemoTab) {
        openWindow(id: detachedScene, value: tab)
        if tab.isPinned {
            hiddenPins.insert(tab.id)
        } else {
            regular.removeAll { $0.id == tab.id }
        }
        reconcile()
    }

    private func move(_ original: DemoTab, to target: Insertion) {
        var tab = original
        tab.isPinned = target.pinned

        if target.pinned {
            guard store.edit({ state in
                if original.isPinned {
                    guard let current = state.pins.first(where: { $0.id == tab.id }) else { return }
                    tab = current
                }
                state.pins.removeAll { $0.id == tab.id }
                let index = target.before.flatMap { id in state.pins.firstIndex { $0.id == id } }
                    ?? state.pins.endIndex
                state.pins.insert(tab, at: index)
            }) else { return }
            regular.removeAll { $0.id == tab.id }
        } else {
            if original.isPinned {
                var removed = false
                guard store.edit({ state in
                    guard let index = state.pins.firstIndex(where: { $0.id == tab.id }) else { return }
                    tab = state.pins.remove(at: index)
                    tab.isPinned = false
                    removed = true
                }), removed else { return }
                reactivatePin(tab.id)
            }
            regular.removeAll { $0.id == tab.id }
            let index = target.before.flatMap { id in regular.firstIndex { $0.id == id } }
                ?? regular.endIndex
            regular.insert(tab, at: index)
        }
    }

    private func finishDrag(_ tab: DemoTab, at point: CGPoint) {
        if frames[.sidebar]?.contains(point) == true, let pinArea = frames[.pins] {
            let pinned = point.y <= pinArea.maxY
            let before = (pinned ? pins : regular).first { candidate in
                guard candidate.id != tab.id, let frame = frames[.tab(candidate.id)] else { return false }
                if !pinned { return point.y < frame.midY }
                if point.y < frame.minY { return true }
                if point.y > frame.maxY { return false }
                return point.x < frame.midX
            }?.id
            move(tab, to: Insertion(pinned: pinned, before: before))
        } else if isSplitTarget(point) {
            reactivatePin(tab.id)
            if selected == tab.id {
                selected = tabs.first { $0.id != tab.id && !inactivePins.contains($0.id) }?.id
            }
            secondary = tab.id
            split = true
        } else if let frame = frames[.window], !frame.contains(point) {
            detach(tab)
        }
    }

    private func isSplitTarget(_ point: CGPoint) -> Bool {
        guard let pane = frames[.pane] else { return false }
        return pane.contains(point) && point.x >= pane.midX
    }

    private func shortcut(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .shift, .control])
        let key = event.charactersIgnoringModifiers?.lowercased()
        if flags == .command, key == "q" {
            if !event.isARepeat { NSApp.terminate(nil) }
            return true
        }
        guard !showModal else { return false }
        if flags == [.command, .option], key == "s" {
            withAnimation(.easeOut(duration: 0.18)) { showRight.toggle() }
            return true
        }
        if flags == [.command, .shift], key == "t" {
            restoreTab()
            return true
        }
        if closePinnedTabWithControlW, flags == [.control], key == "w" {
            guard let pin = pins.first(where: { $0.id == (selected ?? secondary) }) else { return false }
            close(pin)
            return true
        }
        guard flags == [.command] else { return false }
        switch key {
        case "s": withAnimation(.easeOut(duration: 0.18)) { showLeft.toggle() }
        case "t": requestTab()
        case "w":
            guard let tab = tabs.first(where: { $0.id == (selected ?? secondary) }) else { return false }
            close(tab)
        default:
            guard let key, let number = Int(key), (1...9).contains(number),
                  tabs.indices.contains(number - 1) else { return false }
            select(tabs[number - 1].id)
        }
        return true
    }
}

private enum PinnedSymbol: String, CaseIterable {
    case terminal
    case folder
    case code = "chevron.left.forwardslash.chevron.right"
    case branch = "arrow.triangle.branch"
    case hammer
    case wrench
    case shippingbox
    case server = "server.rack"
    case drive = "internaldrive"
    case network
    case globe
    case document = "doc.text"
    case books = "books.vertical"
    case flask = "flask"
    case bolt
    case star

    var title: String {
        switch self {
        case .shippingbox: "Package"
        default: String(describing: self).capitalized
        }
    }
}

private enum PinnedGridLayout {
    static let columnCount = 3
    static let spacing: CGFloat = 8
    static let tileHeight: CGFloat = 48
    static let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)

    static func fill(highlighted: Bool) -> Color {
        Color.primary.opacity(highlighted ? 0.09 : 0.045)
    }
}

private struct PinnedSectionTitle: View {
    let title: String
    var fontName: String? = nil
    var tracking: CGFloat = 0

    var body: some View {
        Text(title)
            .font(fontName.map { .custom($0, size: 11) } ?? .system(size: 11, weight: .semibold))
            .tracking(11 * tracking)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .frame(height: 24)
    }
}

private struct PinnedGrid<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        let column = GridItem(.flexible(), spacing: PinnedGridLayout.spacing)
        LazyVGrid(columns: Array(repeating: column, count: PinnedGridLayout.columnCount), spacing: PinnedGridLayout.spacing, content: content)
    }
}

private struct PinnedIcon: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 19, weight: .medium))
            .frame(maxWidth: .infinity)
    }
}

private struct PinnedChoiceStyle: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(height: PinnedGridLayout.tileHeight)
            .background(PinnedGridLayout.fill(highlighted: hovered || configuration.isPressed), in: PinnedGridLayout.shape)
            .contentShape(PinnedGridLayout.shape)
            .onHover { hovered = $0 }
    }
}

private struct TabItem<Drag: Gesture>: View {
    @Environment(\.colorScheme) private var scheme
    @State private var hovered = false
    @State private var closeHovered = false
    let tab: DemoTab
    let selected: Bool
    let selectionTint: Color?
    let squareChrome: Bool
    let select: () -> Void
    let close: () -> Void
    let drag: () -> Drag

    var body: some View {
        HStack(spacing: 4) {
            Group {
                if tab.isPinned {
                    PinnedIcon(symbol: tab.icon)
                } else {
                    HStack(spacing: 7) {
                        if let selectionTint {
                            Rectangle()
                                .fill(selected ? selectionTint : .clear)
                                .frame(width: 5, height: 5)
                                .accessibilityHidden(true)
                        }
                        Label(tab.title, systemImage: tab.icon)
                    }
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture(perform: select)
            .simultaneousGesture(drag())
            .accessibilityLabel(tab.title)
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { select() }

            if !tab.isPinned {
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .semibold))
                        .frame(width: 20, height: 20)
                        .background(Color.primary.opacity(closeHovered ? 0.13 : 0), in: RoundedRectangle(cornerRadius: squareChrome ? 0 : 5))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { closeHovered = $0 }
                .opacity(hovered || closeHovered ? 1 : 0)
                .accessibilityLabel("Close \(tab.title)")
            }
        }
        .padding(.horizontal, 8)
        .frame(height: tab.isPinned ? PinnedGridLayout.tileHeight : 36)
        .background(fill, in: shape)
        .overlay {
            if tab.isPinned, selected, let selectionTint {
                shape
                    .strokeBorder(selectionTint, lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .onHover { hovered = $0 }
        .help(tab.location?.path ?? tab.title)
    }

    private var shape: RoundedRectangle {
        squareChrome ? RoundedRectangle(cornerRadius: 0) : PinnedGridLayout.shape
    }

    private var fill: Color {
        if selected { return .white.opacity(scheme == .dark ? 0.14 : 0.72) }
        if tab.isPinned { return PinnedGridLayout.fill(highlighted: hovered) }
        return hovered ? Color.primary.opacity(0.045) : .clear
    }
}

private struct WindowControls: NSViewRepresentable {
    let showLights: Bool
    let squareChrome: Bool
    let shortcut: (NSEvent) -> Bool

    func makeNSView(context: Context) -> Controls { Controls(squareChrome: squareChrome) }

    func updateNSView(_ view: Controls, context: Context) {
        view.showLights = showLights
        view.shortcut = shortcut
        view.updateLights()
    }

    static func dismantleNSView(_ view: Controls, coordinator: ()) { view.removeMonitor() }

    final class Controls: NSView {
        var showLights = true
        var shortcut: ((NSEvent) -> Bool)?
        private var monitor: Any?
        private let squareChrome: Bool
        private let buttons: [(NSWindow.ButtonType, Selector)] = [
            (.closeButton, #selector(NSWindow.performClose(_:))),
            (.miniaturizeButton, #selector(NSWindow.miniaturize(_:))),
            (.zoomButton, #selector(NSWindow.toggleFullScreen(_:)))
        ]
        private var windowButtons: [NSButton] = []

        init(squareChrome: Bool) {
            self.squareChrome = squareChrome
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func mouseDown(with event: NSEvent) {
            if squareChrome { window?.performDrag(with: event) }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            removeMonitor()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let window = self.window, window.isKeyWindow,
                      event.window === window else { return event }
                return self.shortcut?(event) == true ? nil : event
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window else { return }
                if self.squareChrome { self.configureSquareWindow(window) }
                self.updateLights()
            }
        }

        private func configureSquareWindow(_ window: NSWindow) {
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.styleMask.insert(.fullSizeContentView)
            for (type, _) in buttons { window.standardWindowButton(type)?.isHidden = true }
            window.isMovableByWindowBackground = true
            if windowButtons.isEmpty {
                for (index, entry) in buttons.enumerated() {
                    let (type, action) = entry
                    guard let button = NSWindow.standardWindowButton(type, for: .titled) else { continue }
                    button.frame.origin = CGPoint(x: 16 + index * 20, y: 14)
                    addSubview(button)
                    windowButtons.append(button)
                    button.action = action
                }
            }
            for button in windowButtons { button.target = window }
        }

        func updateLights() {
            if squareChrome {
                for button in windowButtons { button.isHidden = !showLights }
            } else {
                for (type, _) in buttons { window?.standardWindowButton(type)?.isHidden = !showLights }
            }
        }

        func removeMonitor() {
            guard let monitor else { return }
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
}
