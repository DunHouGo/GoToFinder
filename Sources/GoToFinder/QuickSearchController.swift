import AppKit
import SwiftUI
import GoToFinderKit

/// 快速搜索面板的状态：查询只走内存，目录扫描在后台完成，输入/导航始终不被阻塞。
@MainActor
final class QuickSearchModel: ObservableObject {
    @Published var query = "" {
        didSet {
            guard query != oldValue else { return }
            selectedIndex = nil
            session.update(query: query, exclusions: exclusions)
            if !PathCompletion.isPathQuery(query) {
                pathResults = []
            }
            publish()
            onQueryChanged?(query)
        }
    }
    @Published private(set) var results: [QuickResult] = []
    @Published private(set) var isIndexing = false
    @Published private(set) var selectedIndex: Int?
    @Published private(set) var mode: QuickSearchMode = .defaultMode
    @Published var focusToken = 0
    @Published private(set) var appOrder = AppLaunchOrder()

    var onQueryChanged: ((String) -> Void)?

    private var session = QuickSearchSession()
    private var pathResults: [QuickResult] = []
    private var exclusions = ExclusionRules()
    private var onActivate: ((QuickResult) -> Void)?

    var selected: QuickResult? {
        guard let selectedIndex, results.indices.contains(selectedIndex) else { return nil }
        return results[selectedIndex]
    }

    func setAppOrder(_ order: AppLaunchOrder) {
        appOrder = order
        session.setAppOrder(order, exclusions: exclusions)
        publish()
    }

    func togglePin(_ result: QuickResult) {
        guard result.kind == .application else { return }
        let store = AppLaunchStore()
        store.togglePin(result.path)
        setAppOrder(store.order)
    }

    func reset(base: [QuickResult], exclusions: ExclusionRules,
               onActivate: @escaping (QuickResult) -> Void) {
        self.exclusions = exclusions
        self.onActivate = onActivate
        session = QuickSearchSession(base: base)
        pathResults = []
        mode = .defaultMode
        query = ""
        setAppOrder(AppLaunchStore().order)
        focusToken += 1
    }

    func setPathResults(_ newResults: [QuickResult], for targetQuery: String) {
        guard query == targetQuery, PathCompletion.isPathQuery(query) else { return }
        pathResults = newResults
        publish()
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
        guard !results.isEmpty else {
            selectedIndex = nil
            return
        }
        let current = selectedIndex ?? (delta > 0 ? -1 : results.count)
        selectedIndex = max(0, min(results.count - 1, current + delta))
    }

    func activateSelected() {
        guard let selected else { return }
        onActivate?(selected)
    }

    func activate(_ result: QuickResult) {
        onActivate?(result)
    }

    private func publish() {
        let previousPath = selected?.path
        if mode == .folders, PathCompletion.isPathQuery(query), !pathResults.isEmpty {
            var merged: [QuickResult] = []
            var seen = Set<String>()
            for item in pathResults + session.results {
                let key = PathKey.normalize(item.path)
                guard seen.insert(key).inserted else { continue }
                merged.append(item)
            }
            results = merged
        } else {
            results = session.results
        }
        isIndexing = session.isIndexing
        if let previousPath, let index = results.firstIndex(where: { $0.path == previousPath }) {
            selectedIndex = index
        } else {
            selectedIndex = results.isEmpty ? nil : 0
        }
    }
}

final class QuickSearchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

struct QuickSearchView: View {
    @ObservedObject var model: QuickSearchModel
    @State private var languageTick = 0
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    private var chrome: QuickSearchChromeTokens {
        QuickSearchChrome.tokens(increaseContrast: colorSchemeContrast == .increased)
    }

    private func t(_ key: L10nKey) -> String {
        _ = languageTick
        return L10n.t(key, language: L10n.currentLanguage())
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: QuickSearchMetrics.headerSpacing) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: QuickSearchMetrics.searchIconSize, weight: .semibold))
                    .foregroundStyle(.secondary)
                IMEQueryField(text: $model.query,
                              placeholder: model.mode == .applications
                                  ? t(.quickSearchAppsPlaceholder) : t(.quickSearchFoldersPlaceholder),
                              focusToken: model.focusToken,
                              fontSize: QuickSearchTypography.size(for: .input))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onChange(of: model.query) { _, query in
                        if (query.hasPrefix("/") || query.hasPrefix("~")) && model.mode == .applications {
                            model.setMode(.folders)
                        }
                    }
                Picker("", selection: Binding(get: { model.mode }, set: model.setMode)) {
                    Text(t(.quickApplicationsMode)).tag(QuickSearchMode.applications)
                    Text(t(.quickFoldersMode)).tag(QuickSearchMode.folders)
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
            .padding(.horizontal, QuickSearchMetrics.headerHorizontalPadding)
            .padding(.vertical, QuickSearchMetrics.headerVerticalPadding)

            Divider()

            Group {
                if model.results.isEmpty {
                    VStack(spacing: QuickSearchMetrics.emptyStateSpacing) {
                        Image(systemName: model.mode == .applications ? "app" : "folder.badge.questionmark")
                            .font(.system(size: QuickSearchMetrics.emptyIconSize))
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
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: QuickSearchMetrics.listRowSpacing) {
                                ForEach(Array(model.results.enumerated()), id: \.element.id) { index, result in
                                    row(result, selected: index == model.selectedIndex)
                                        .onTapGesture { model.activate(result) }
                                    .contextMenu {
                                        if result.kind == .application {
                                            Button(t(model.appOrder.isPinned(result.path)
                                                     ? .quickUnpin : .quickPin)) {
                                                model.togglePin(result)
                                            }
                                        }
                                    }
                                }
                            }
                            .padding(QuickSearchMetrics.listPadding)
                        }
                        // 空查询会列出全部 App：键盘移动时选中行必须跟着滚进视口。
                        .onChange(of: model.selectedIndex) { _, index in
                            guard let index, model.results.indices.contains(index) else { return }
                            proxy.scrollTo(model.results[index].id)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            HStack(spacing: QuickSearchMetrics.footerSpacing) {
                Text(t(.quickFooter))
                    .font(.system(size: QuickSearchTypography.size(for: .footer)))
                    .foregroundStyle(.tertiary)
                Spacer()
                Text("\(model.results.count)")
                    .font(.system(size: QuickSearchTypography.size(for: .footer),
                                  design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, QuickSearchMetrics.footerHorizontalPadding)
            .padding(.vertical, QuickSearchMetrics.footerVerticalPadding)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(t(.quickFooter)))
            .accessibilityValue(Text("\(model.results.count)"))
        }
        .frame(width: QuickSearchMetrics.panelWidth, height: QuickSearchMetrics.panelHeight)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: QuickSearchMetrics.panelCornerRadius,
                                    style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: QuickSearchMetrics.panelCornerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(chrome.borderOpacity), lineWidth: 0.5)
        )
        .shadow(color: Color.black.opacity(0.18), radius: 14, y: 6)
        .onReceive(NotificationCenter.default.publisher(for: L10n.didChangeNotification)) { _ in
            languageTick += 1
        }
    }

    private func row(_ result: QuickResult, selected: Bool) -> some View {
        let content = ResultRowContent.quick(result)
        let pinned = model.appOrder.isPinned(result.path)
        return HStack(spacing: ResultRowLayout.spacing) {
            AsyncFileIcon(
                path: result.path,
                size: ResultRowLayout.iconWidth,
                fallbackSystemName: result.kind == .application ? "app.fill" : "folder.fill",
                fallbackColor: result.kind == .application ? .secondary : .orange
            )
            VStack(alignment: .leading, spacing: 1) {
                Text(content.name)
                    .font(.system(size: QuickSearchTypography.size(for: .rowName),
                                  weight: .semibold))
                    .lineLimit(1)
                Text(content.path)
                    .font(.system(size: QuickSearchTypography.size(for: .rowPath)))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 0)
            if pinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: QuickSearchTypography.size(for: .status)))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, ResultRowLayout.horizontalPadding)
        .padding(.vertical, ResultRowLayout.rowVerticalPadding)
        .background(
            RoundedRectangle(cornerRadius: OverlayControlMetrics.cornerRadius, style: .continuous)
                .fill(selected ? Color.accentColor.opacity(chrome.selectionFillOpacity)
                               : Color.clear)
        )
        .contentShape(Rectangle())
        .help(content.tooltip)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(content.accessibilityLabel()))
        .accessibilityValue(Text(pinned ? content.accessibilityValue + " " + t(.quickPinned)
                                        : content.accessibilityValue))
        .accessibilityAddTraits(selected ? [.isSelected] : [])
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

/// 支持中文输入法组词的搜索输入框：用 NSTextField 替代 SwiftUI TextField，
/// 组词（marked text）变化也会实时写入绑定，拼音未上屏时就能驱动搜索。
struct IMEQueryField: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var focusToken: Int
    var fontSize: CGFloat

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField()
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.backgroundColor = .clear
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        field.lineBreakMode = .byTruncatingTail
        field.font = NSFont.systemFont(ofSize: fontSize, weight: .medium)
        field.textColor = .labelColor
        field.placeholderString = placeholder
        field.stringValue = text
        field.delegate = context.coordinator
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        context.coordinator.field = field
        context.coordinator.lastFocusToken = focusToken
        context.coordinator.focus(field)
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        field.placeholderString = placeholder
        if field.font?.pointSize != fontSize {
            field.font = NSFont.systemFont(ofSize: fontSize, weight: .medium)
        }
        // 以字段编辑器内容为准：组词变化会经 controlTextDidChange 写回绑定，二者一致时不打扰；
        // 外部重置（重新唤起面板清空查询）时二者不一致，连同组词一起清掉并回写。
        let editor = field.currentEditor() as? NSTextView
        let current = editor?.string ?? field.stringValue
        if current != text {
            if let editor {
                if editor.hasMarkedText() { editor.unmarkText() }
                editor.string = text
                editor.selectedRange = NSRange(location: (text as NSString).length, length: 0)
            }
            field.stringValue = text
        }
        if context.coordinator.lastFocusToken != focusToken {
            context.coordinator.lastFocusToken = focusToken
            context.coordinator.focus(field)
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: IMEQueryField
        weak var field: NSTextField?
        var lastFocusToken = 0

        init(_ parent: IMEQueryField) {
            self.parent = parent
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            let current = (field.currentEditor() as? NSTextView)?.string ?? field.stringValue
            if parent.text != current {
                parent.text = current
            }
        }

        func focus(_ field: NSTextField) {
            DispatchQueue.main.async { [weak field] in
                guard let field, let window = field.window else { return }
                window.makeFirstResponder(field)
            }
        }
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
    private var pathCompletionTask: Task<Void, Never>?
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
        // 唤起前先看一眼剪贴板：有路径就直接询问，确认后不再展开搜索面板。
        if coordinator?.clipboardPrompt.presentIfNeeded(trigger: "quick search") == .jumped {
            return
        }
        previousApp = NSWorkspace.shared.frontmostApplication
        let settings = AppSettings()
        let exclusions = ExclusionStore().rules
        let started = Date().timeIntervalSinceReferenceDate
        let base = loadBase(exclusions: exclusions)
        model.onQueryChanged = { [weak self] query in
            self?.schedulePathCompletion(query: query, exclusions: exclusions)
        }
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
            scheduleScan(root: finderPath, legacyDepthCap: settings.legacyScanDepthCap,
                         exclusions: exclusions)
        }
        scheduleApplicationScan()
        let elapsed = (Date().timeIntervalSinceReferenceDate - started) * 1000
        Diagnostics.shared.log(String(format: "quick search show base=%d finder=%@ elapsed=%.1fms",
                                       base.count, finder?.path ?? "-", elapsed))
        DispatchQueue.main.async { [weak self] in
            self?.focusQueryField()
        }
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
        pathCompletionTask?.cancel()
        pathCompletionTask = nil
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

    private func scheduleScan(root: String, legacyDepthCap: Int?, exclusions: ExclusionRules) {
        scanTask?.cancel()
        model.beginScan()
        scanTask = Task { [weak self] in
            let outcome = await Task.detached(priority: .userInitiated) {
                DirectoryScan.scanAutomatic(root: root, exclusions: exclusions,
                                            legacyDepthCap: legacyDepthCap)
            }.value
            guard !Task.isCancelled else { return }
            self?.model.finishScan(outcome.results)
            Diagnostics.shared.log("quick search scan root=\(root) depth=\(outcome.depth) "
                + "rootEntries=\(outcome.rootEntryCount) truncated=\(outcome.truncated) "
                + "found=\(outcome.results.count)")
        }
    }

    /// 设置页改了 App 启动目录：作废进程级 catalog 缓存；
    /// 面板可见时立刻重扫，不可见则下一次唤起自然读到新 roots。
    func rescanApplicationCatalog() {
        QuickApplicationCatalog.invalidate()
        guard isVisible else { return }
        scheduleApplicationScan()
    }

    private func scheduleApplicationScan() {
        applicationScanTask?.cancel()
        model.beginScan()
        applicationScanTask = Task { [weak self] in
            let applications = await Task.detached(priority: .utility) {
                let apps = QuickApplicationCatalog.scan()
                QuickSearch.warm(names: apps.flatMap { [$0.displayName] + $0.aliases })
                return apps
            }.value
            guard !Task.isCancelled else { return }
            self?.model.finishScan(applications)
            Diagnostics.shared.log("quick search application catalog count=\(applications.count)")
        }
    }

    private func schedulePathCompletion(query: String, exclusions: ExclusionRules) {
        pathCompletionTask?.cancel()
        pathCompletionTask = nil
        guard PathCompletion.isPathQuery(query) else { return }
        pathCompletionTask = Task { [weak self] in
            let results = await Task.detached(priority: .userInitiated) {
                PathCompletion.complete(query, exclusions: exclusions, limit: 50)
            }.value
            guard !Task.isCancelled else { return }
            self?.model.setPathResults(results, for: query)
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
                } else {
                    AppLaunchStore().recordLaunch(path)
                }
            }
            Diagnostics.shared.log("quick search launch app path=\(path)")
        case .jumpToPanel(let path):
            coordinator?.activateAfterDeactivating(path: path, source: "quick search")
            Diagnostics.shared.log("quick search jump path=\(result.path) source=\(result.source.rawValue)")
        case .openInFinder(let path):
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
            Diagnostics.shared.log("quick search open Finder path=\(result.path) source=\(result.source.rawValue)")
        }
    }

    // MARK: - 键盘与窗口

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isVisible else { return event }
            // 输入法组词中（拼音未上屏）时，Return/Esc/方向键属于输入法候选，不能抢去激活/关闭。
            let composing = (self.window?.firstResponder as? NSTextInputClient)?.hasMarkedText() == true
            let action = QuickSearchKeyPolicy.action(
                keyCode: event.keyCode,
                modifiers: .from(nsFlags: event.modifierFlags),
                composing: composing,
                mode: self.model.mode)
            switch action {
            case .switchMode(let mode):
                self.model.setMode(mode)
                return nil
            case .togglePin:
                if let selected = self.model.selected { self.model.togglePin(selected) }
                return nil
            case .close:
                self.hide()
                return nil
            case .activate:
                self.model.activateSelected()
                return nil
            case .move(let delta):
                self.model.move(by: delta)
                return nil
            case .pass:
                return event
            }
        }
    }

    /// 面板显示后把键盘焦点交给搜索框（中文输入法需要 field editor 成为 first responder）。
    private func focusQueryField() {
        guard let window, let content = window.contentView,
              let field = Self.firstTextField(in: content) else { return }
        window.makeFirstResponder(field)
    }

    private static func firstTextField(in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField { return field }
        for subview in view.subviews {
            if let hit = firstTextField(in: subview) { return hit }
        }
        return nil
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
        let panel = QuickSearchPanel(contentRect: NSRect(x: 0, y: 0,
                                                          width: QuickSearchMetrics.panelWidth,
                                                          height: QuickSearchMetrics.panelHeight),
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
