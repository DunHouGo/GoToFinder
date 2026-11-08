import AppKit
import SwiftUI
import GoToFinderKit

/// 快速搜索面板的状态：查询只走内存，目录扫描在后台完成，输入/导航始终不被阻塞。
@MainActor
final class QuickSearchModel: ObservableObject {
    @Published var query = "" {
        didSet {
            guard query != oldValue else { return }
            session.update(query: query, exclusions: exclusions)
            publish()
        }
    }
    @Published private(set) var results: [QuickResult] = []
    @Published private(set) var isIndexing = false
    @Published private(set) var selectedIndex: Int?
    @Published private(set) var mode: QuickSearchMode = .folders
    @Published var focusToken = 0

    private var session = QuickSearchSession()
    private var exclusions = ExclusionRules()
    private var onActivate: ((QuickResult) -> Void)?

    var selected: QuickResult? { session.selected }

    func reset(base: [QuickResult], exclusions: ExclusionRules,
               onActivate: @escaping (QuickResult) -> Void) {
        self.exclusions = exclusions
        self.onActivate = onActivate
        session = QuickSearchSession(base: base)
        mode = .folders
        query = ""
        publish()
        focusToken += 1
    }

    func beginScan() {
        session.beginScan()
        publish()
    }

    func finishScan(_ extra: [QuickResult]) {
        session.finishScan(extra, exclusions: exclusions)
        publish()
    }

    func setMode(_ mode: QuickSearchMode) {
        self.mode = mode
        session.setMode(mode, exclusions: exclusions)
        publish()
    }

    func move(by delta: Int) {
        session.moveSelection(by: delta)
        publish()
    }

    func activateSelected() {
        guard let selected else { return }
        onActivate?(selected)
    }

    func activate(_ result: QuickResult) {
        onActivate?(result)
    }

    private func publish() {
        results = session.results
        isIndexing = session.isIndexing
        selectedIndex = session.selectedIndex
    }
}

final class QuickSearchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

struct QuickSearchView: View {
    @ObservedObject var model: QuickSearchModel
    @FocusState private var focused: Bool
    @State private var languageTick = 0

    private func t(_ key: L10nKey) -> String {
        _ = languageTick
        return L10n.t(key, language: L10n.currentLanguage())
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.secondary)
                TextField(model.mode == .applications
                          ? t(.quickSearchAppsPlaceholder) : t(.quickSearchFoldersPlaceholder),
                          text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: QuickSearchTypography.size(for: .input), weight: .medium))
                    .focused($focused)
                    .onChange(of: model.query) { _, query in
                        if (query.hasPrefix("/") || query.hasPrefix("~")) && model.mode == .applications {
                            model.setMode(.folders)
                        }
                    }
                Picker("", selection: Binding(get: { model.mode }, set: model.setMode)) {
                    Text(t(.quickFoldersMode)).tag(QuickSearchMode.folders)
                    Text(t(.quickApplicationsMode)).tag(QuickSearchMode.applications)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
                if model.isIndexing {
                    Text(t(.quickIndexing))
                        .font(.system(size: QuickSearchTypography.size(for: .status),
                                      design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            Divider()

            Group {
                if model.results.isEmpty {
                    VStack(spacing: 5) {
                        Image(systemName: model.mode == .applications ? "app" : "folder.badge.questionmark")
                            .font(.system(size: 20))
                            .foregroundStyle(.tertiary)
                        Text(emptyResultsText)
                            .font(.system(size: QuickSearchTypography.size(for: .emptyTitle),
                                          weight: .medium))
                        Text(t(.quickScope))
                            .font(.system(size: QuickSearchTypography.size(for: .scope)))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityElement(children: .combine)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(model.results.enumerated()), id: \.element.id) { index, result in
                                row(result, selected: index == model.selectedIndex)
                                    .onTapGesture { model.activate(result) }
                            }
                        }
                        .padding(6)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            HStack(spacing: 10) {
                Text(t(.quickFooter))
                    .font(.system(size: QuickSearchTypography.size(for: .footer)))
                    .foregroundStyle(.tertiary)
                Spacer()
                Text("\(model.results.count)")
                    .font(.system(size: QuickSearchTypography.size(for: .footer),
                                  design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(t(.quickFooter)))
            .accessibilityValue(Text("\(model.results.count)"))
        }
        .frame(width: 560, height: 420)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
        )
        .shadow(color: Color.black.opacity(0.18), radius: 14, y: 6)
        .onAppear { focused = true }
        .onChange(of: model.focusToken) { _, _ in focused = true }
        .onReceive(NotificationCenter.default.publisher(for: L10n.didChangeNotification)) { _ in
            languageTick += 1
        }
    }

    private func row(_ result: QuickResult, selected: Bool) -> some View {
        HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: result.path))
                .resizable()
                .interpolation(.high)
                .frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(result.displayName)
                    .font(.system(size: QuickSearchTypography.size(for: .rowName),
                                  weight: .semibold))
                    .lineLimit(1)
                Text((result.path as NSString).abbreviatingWithTildeInPath)
                    .font(.system(size: QuickSearchTypography.size(for: .rowPath)))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 0)
            Text(result.kind == .application ? t(.quickLaunchBadge) : result.source.badge)
                .font(.system(size: QuickSearchTypography.size(for: .badge), weight: .semibold))
                .tracking(0.5)
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(badgeColor(result.source).opacity(0.13), in: RoundedRectangle(cornerRadius: 3))
                .foregroundStyle(badgeColor(result.source))
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(selected ? Color.accentColor.opacity(0.14) : Color.clear)
        )
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(QuickSearchAccessibility.rowLabel(
            name: result.displayName, source: result.source)))
        .accessibilityValue(Text((result.path as NSString).abbreviatingWithTildeInPath))
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private func badgeColor(_ source: QuickSource) -> Color {
        switch source {
        case .favorite: return .orange
        case .app: return .accentColor
        case .recent: return Color(nsColor: .secondaryLabelColor)
        case .finder: return .blue
        case .application: return .green
        }
    }

    private var emptyResultsText: String {
        if model.mode == .applications {
            return model.query.isEmpty
                ? t(.quickApplicationsEmpty)
                : L10n.format(.quickApplicationsEmptySearchFormat, model.query)
        }
        return model.query.isEmpty
            ? t(.quickEmptyNoResults)
            : L10n.format(.quickEmptySearchFormat, model.query)
    }
}

/// 全局快速搜索窗口：⌥Space / 双击 Ctrl 唤起，输入即搜，↑↓ 选择，Return 执行。
@MainActor
final class QuickSearchController {
    private var window: QuickSearchPanel?
    private var keyMonitor: Any?
    private var resignObserver: NSObjectProtocol?
    private var scanTask: Task<Void, Never>?
    private var applicationScanTask: Task<Void, Never>?
    private var previousApp: NSRunningApplication?
    private(set) var isVisible = false

    private let store: SQLiteStore
    private weak var coordinator: AppCoordinator?
    let model = QuickSearchModel()

    init(store: SQLiteStore, coordinator: AppCoordinator) {
        self.store = store
        self.coordinator = coordinator
    }

    func toggle() {
        isVisible ? hide() : show()
    }

    func show() {
        guard !isVisible else { return }
        previousApp = NSWorkspace.shared.frontmostApplication
        let settings = AppSettings()
        let exclusions = ExclusionStore().rules
        let started = Date().timeIntervalSinceReferenceDate
        let base = loadBase(exclusions: exclusions)
        model.reset(base: base, exclusions: exclusions) { [weak self] result in
            self?.activate(result)
        }

        let panel = ensureWindow()
        NSApp.unhide(nil)
        let activated = NSRunningApplication.current.activate(options: [.activateAllWindows,
                                                                       .activateIgnoringOtherApps])
        panel.center()
        panel.orderFrontRegardless()
        panel.makeKeyAndOrderFront(nil)
        isVisible = true
        installKeyMonitor()
        installResignObserver()

        let finder = (try? store.finderDirectory()) ?? nil
        if let finderPath = finder?.path {
            scheduleScan(root: finderPath, depth: settings.quickSearchScanDepth, exclusions: exclusions)
        }
        scheduleApplicationScan()
        let elapsed = (Date().timeIntervalSinceReferenceDate - started) * 1000
        Diagnostics.shared.log(String(format: "quick search show base=%d finder=%@ elapsed=%.1fms",
                                       base.count, finder?.path ?? "-", elapsed))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self, weak panel] in
            guard let self, let panel else { return }
            Diagnostics.shared.log("quick search state visible=\(panel.isVisible) "
                + "frame=\(panel.frame) active=\(NSApp.isActive) hidden=\(NSApp.isHidden) "
                + "key=\(panel.isKeyWindow) activeSpace=\(panel.isOnActiveSpace) "
                + "activated=\(activated) "
                + "content=\(panel.contentView?.frame ?? .zero) occlusion=\(panel.occlusionState.rawValue) "
                + "screen=\(panel.screen?.frame ?? .zero)")
        }
    }

    func hide(reactivatePrevious: Bool = true) {
        guard isVisible else { return }
        scanTask?.cancel()
        scanTask = nil
        applicationScanTask?.cancel()
        applicationScanTask = nil
        removeKeyMonitor()
        if let resignObserver {
            NotificationCenter.default.removeObserver(resignObserver)
            self.resignObserver = nil
        }
        window?.orderOut(nil)
        isVisible = false
        // 用户自己点了别的 App 导致失焦时，不能把焦点又抢回来。
        if reactivatePrevious, let previousApp,
           previousApp.bundleIdentifier != Bundle.main.bundleIdentifier {
            previousApp.activate()
        }
        previousApp = nil
        Diagnostics.shared.log("quick search hide")
    }

    /// 关闭 App 时清理监听与窗口。
    func close() {
        hide()
        if let window {
            window.contentView = nil
            window.orderOut(nil)
            self.window = nil
        }
    }

    // MARK: - 数据

    private func loadBase(exclusions: ExclusionRules) -> [QuickResult] {
        var groups: [(QuickSource, [String])] = []
        groups.append((.favorite, (try? store.favoritePaths()) ?? []))
        groups.append((.app, ((try? store.appMemoryRows(limit: 30)) ?? []).map(\.path)))
        groups.append((.recent, ((try? store.recentFolders(limit: 60)) ?? []).map(\.path)))
        var finderPaths: [String] = []
        if let finder = (try? store.finderDirectory()) ?? nil { finderPaths.append(finder.path) }
        groups.append((.finder, finderPaths))
        return QuickSearch.merge(groups, query: "", exclusions: exclusions)
    }

    private func scheduleScan(root: String, depth: Int, exclusions: ExclusionRules) {
        scanTask?.cancel()
        model.beginScan()
        scanTask = Task { [weak self] in
            let scanned = await Task.detached(priority: .userInitiated) {
                DirectoryScan.scan(root: root, depth: depth, exclusions: exclusions)
            }.value
            guard !Task.isCancelled else { return }
            self?.model.finishScan(scanned)
            Diagnostics.shared.log("quick search scan root=\(root) depth=\(depth) found=\(scanned.count)")
        }
    }

    private func scheduleApplicationScan() {
        applicationScanTask?.cancel()
        model.beginScan()
        applicationScanTask = Task { [weak self] in
            let applications = await Task.detached(priority: .utility) {
                QuickApplicationCatalog.scan()
            }.value
            guard !Task.isCancelled else { return }
            self?.model.finishScan(applications)
            Diagnostics.shared.log("quick search application catalog count=\(applications.count)")
        }
    }

    private func activate(_ result: QuickResult) {
        hide()
        switch QuickSearchActivation.action(for: result, panelVisible: coordinator?.currentPanel != nil) {
        case .launchApplication(let path):
            let url = URL(fileURLWithPath: path, isDirectory: true)
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
                if let error {
                    Diagnostics.shared.error("quick search launch app failed path=\(path): \(error.localizedDescription)")
                }
            }
            Diagnostics.shared.log("quick search launch app path=\(path)")
        case .jumpToPanel(let path):
            coordinator?.activate(path: path)
            Diagnostics.shared.log("quick search jump path=\(result.path) source=\(result.source.badge)")
        case .openInFinder(let path):
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
            Diagnostics.shared.log("quick search open Finder path=\(result.path) source=\(result.source.badge)")
        }
    }

    // MARK: - 键盘与窗口

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isVisible else { return event }
            switch event.keyCode {
            case 53:                       // Esc
                self.hide()
                return nil
            case 36, 76:                   // Return / Enter
                self.model.activateSelected()
                return nil
            case 126:                      // ↑
                self.model.move(by: -1)
                return nil
            case 125:                      // ↓
                self.model.move(by: 1)
                return nil
            case 48:                       // Tab
                self.model.move(by: event.modifierFlags.contains(.shift) ? -1 : 1)
                return nil
            default:
                return event
            }
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    private func installResignObserver() {
        guard resignObserver == nil else { return }
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.hide(reactivatePrevious: false) }
        }
    }

    private func ensureWindow() -> QuickSearchPanel {
        if let window { return window }
        let panel = QuickSearchPanel(contentRect: NSRect(x: 0, y: 0, width: 560, height: 420),
                                     styleMask: [.borderless, .fullSizeContentView],
                                     backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovable = true
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: QuickSearchView(model: model))
        window = panel
        return panel
    }
}
