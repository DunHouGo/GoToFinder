import SwiftUI
import AppKit
import GoToFinderKit

/// 行矩形上报。坐标空间名固定：SwiftUI 与 AppKit 层都用“左上原点、y 向下”。
struct OverlayRowRectsKey: PreferenceKey {
    static let coordinateSpace = "overlay-rows"
    static let defaultValue: [OverlayRowRect] = []

    static func reduce(value: inout [OverlayRowRect], nextValue: () -> [OverlayRowRect]) {
        value.append(contentsOf: nextValue())
    }
}

/// 齿轮按钮的命中矩形。AppKit 点击入口先测齿轮，再测行，避免齿轮误触发跳转。
struct OverlayGearRectKey: PreferenceKey {
    static let defaultValue: CGRect = .zero

    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next.width > 0, next.height > 0 { value = next }
    }
}

/// 横栏“…”按钮的命中矩形（同样走 AppKit 命中）。
struct OverlayBarMenuRectKey: PreferenceKey {
    static let defaultValue: CGRect = .zero

    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next.width > 0, next.height > 0 { value = next }
    }
}

/// 横栏 `+N` 溢出按钮的命中矩形。
struct OverlayBarOverflowRectKey: PreferenceKey {
    static let defaultValue: CGRect = .zero

    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next.width > 0, next.height > 0 { value = next }
    }
}

/// 横栏输入区的命中矩形（优先级高于 chip/行）。
struct OverlayBarInputRectKey: PreferenceKey {
    static let defaultValue: CGRect = .zero

    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next.width > 0, next.height > 0 { value = next }
    }
}

/// 3 秒撤销按钮的命中矩形（非 key 浮层里 SwiftUI Button 收不到点击，必须走 AppKit 命中）。
struct OverlayUndoRectKey: PreferenceKey {
    static let defaultValue: CGRect = .zero

    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next.width > 0, next.height > 0 { value = next }
    }
}

/// 失败横幅 Retry / Copy / Dismiss 与清空搜索按钮的 AppKit 命中矩形。
struct OverlayRetryRectKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next.width > 0, next.height > 0 { value = next }
    }
}

struct OverlayCopyPathRectKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next.width > 0, next.height > 0 { value = next }
    }
}

struct OverlayDismissRectKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next.width > 0, next.height > 0 { value = next }
    }
}

struct OverlayClearQueryRectKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next.width > 0, next.height > 0 { value = next }
    }
}

struct OverlaySettingsActionRectKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next.width > 0, next.height > 0 { value = next }
    }
}

@MainActor
public final class OverlayModel: ObservableObject {
    @Published public var items: [FolderSuggestion] = [] {
        didSet { invalidateDerivedCache() }
    }
    @Published public var panel: PanelInfo?
    @Published public var selectedID: Int64?
    /// 非失败的一次性状态（例如“已跳转”）。
    @Published public var status: String?
    /// status 是否是“进行中”（用箭头图标），避免靠文案前缀判断而破坏本地化。
    @Published public var statusProgress = false
    /// 面板刚出现、候选还没查完。
    @Published public var isLoading = false
    /// 上一次跳转失败（面板目录没变）。失败没被解决前不会被“有候选”覆盖。
    @Published public var failure: JumpFailureInfo?
    /// 浮层内过滤词。
    @Published public var query = "" {
        didSet {
            if query != oldValue { invalidateDerivedCache() }
            if caretIndex > query.count { caretIndex = query.count }
            if query.isEmpty { selectAll = false }
        }
    }
    /// 光标在 `query` 中的字符偏移（0...query.count）。
    @Published public var caretIndex: Int = 0
    /// 是否全选了 `query`（⌘A）。
    @Published public var selectAll: Bool = false
    /// 输入法组词中的未上屏文本（如拼音 `zhongw`）。组词期间也参与搜索，选词后无缝切到中文。
    @Published public var markedText = "" {
        didSet {
            guard markedText != oldValue else { return }
            invalidateDerivedCache()
            guard !suppressesMarkedNotifications else { return }
            notifyQueryChanged()
            onResultsChanged?()
        }
    }
    private var suppressesMarkedNotifications = false

    /// 搜索实际使用的查询：已提交文本 + 输入法组词文本。
    public var activeQuery: String {
        SearchQuery.effective(committed: query, marked: markedText)
    }

    /// 输入法组词变化：同步派生缓存并通知文件/路径搜索（由 IME 视图回调）。
    public func setMarkedText(_ text: String) {
        markedText = text
    }

    /// 退出输入态/隐藏浮层时清空组词：只刷新派生缓存，不再触发面板/文件搜索回调，
    /// 避免关闭浮层后又把旧查询写回 Finder 搜索框或重新排队文件搜索。
    public func clearMarkedTextSilently() {
        guard !markedText.isEmpty else { return }
        suppressesMarkedNotifications = true
        markedText = ""
        suppressesMarkedNotifications = false
    }
    @Published public var clickMode: OverlayClickMode = .defaultValue
    /// 表面背景不透明度（1 = 当前观感）。设置页拖动时直接改这里做实时预览，不写盘；
    /// 视图再按当前深/浅外观与 Increase Contrast 夹到对比度下限。
    @Published public var surfaceOpacity: Double = OverlaySurfaceOpacity.defaultValue
    /// 只有用户真的在浮层里选过行（方向键/点击/输入过滤）之后，Return 才归浮层消费。
    @Published public var selectionUserDriven = false
    /// 有面板 → 跳转面板；无面板 → 用 Finder 打开。
    @Published public var sessionMode: OverlaySessionMode = .panel
    /// 无面板时 THIS APP 分组所属的前台 App 名称。
    @Published public var globalAppName: String?

    /// 权限在运行中被撤销：浮层降级为只读，明确提示且不再发任何合成键。
    @Published public var readOnlyMessage: String?

    /// 用户设置的浮层位置（`.auto` / `.bottom` / `.top` / `.side`）。
    @Published public var placementMode: OverlayPlacementMode = .auto
    /// 本次实际解析出的位置；`.side` 表示沿用旧侧栏布局。
    @Published public var resolvedPlacement: OverlayPlacementMode = .side
    /// 面板当前目录（来自 Finder 状态），横栏第一个 chip。
    @Published public var currentFolderPath: String? {
        didSet { invalidateDerivedCache() }
    }

    /// 横栏模式（bottom/top）与旧侧栏模式的渲染开关。
    public var isBarMode: Bool {
        resolvedPlacement == .bottom || resolvedPlacement == .top
    }

    /// 横栏当前可见的 chip 数量上限（随窗口宽度更新，供 `+N` 菜单复用）。
    @Published public var barChipLimit = 8 {
        didSet { if barChipLimit != oldValue { cachedBarChipSet = nil } }
    }

    /// 横栏输入区是否处于真正的输入态：只有这时才画光标；浮层刚出现/鼠标 hover chip 时为 false。
    @Published public var inputFocused = false
    /// 键盘焦点链当前元素（OV-9）。浮层不是 key window，Tab 由 CGEvent tap 接管，
    /// 焦点只能由我们自己维护；`nil` 表示还没进入焦点链，不画焦点环。
    @Published public var focusedElement: OverlayFocusElement?

    /// Tab 的遍历顺序：搜索框 → 当前 chip → 其余 chip → 齿轮 → 省略号 → 展开行。
    /// 展开面板只有在可见时才入链，避免焦点落到看不见的行上。
    public var focusChain: [OverlayFocusElement] {
        OverlayFocusChain.elements(
            chipIDs: isBarMode ? barChips.map(\.id) : [],
            hasGear: true,
            hasOverflow: isBarMode,
            hasMoreChips: isBarMode && !barOverflowChips.isEmpty,
            expansionRowCount: isExpansionVisible ? expansionRows.count : 0)
    }
    /// 当前目录一层扫描出的文件（只在有查询时展示，不做全盘索引）。
    @Published public var fileItems: [SearchResultItem] = [] {
        didSet { invalidateDerivedCache() }
    }
    /// 输入 `/` 或 `~` 时后台枚举出的父目录实时子目录补全。
    @Published public var pathSuggestions: [FolderSuggestion] = [] {
        didSet { invalidateDerivedCache() }
    }
    /// 二次弹出面板里键盘选中的行（与 chips 的 selectedID 独立）。
    @Published public var expansionIndex = 0
    /// 鼠标 hover 的行（非 key 窗口由 AppKit 跟踪区驱动）；与键盘选中分开，选中态优先。
    @Published public var hoveredExpansionIndex: Int?

    /// 二次弹出行在宿主视图坐标（左上原点）里的 frame，供非 key 窗口的 AppKit 点击命中。
    public var expansionRowFrames: [CGRect] = []

    // MARK: - 派生结果缓存（避免单帧重复分组/排序/拼音转换）
    private var cachedGroupedSections: SuggestionGrouping.Sections?
    private var cachedVisibleItems: [FolderSuggestion]?
    private var cachedSections: SuggestionGrouping.Sections?
    private var cachedExpansionSections: [BarExpansionSection]?
    private var cachedExpansionRows: [BarResultRow]?
    private var cachedBarChipSet: (limit: Int, set: OverlayBarChipSet)?

    private func invalidateDerivedCache() {
        cachedGroupedSections = nil
        cachedVisibleItems = nil
        cachedSections = nil
        cachedExpansionSections = nil
        cachedExpansionRows = nil
        cachedBarChipSet = nil
    }

    private var groupedSections: SuggestionGrouping.Sections {
        if let cachedGroupedSections { return cachedGroupedSections }
        let computed = SuggestionGrouping.sections(items)
        cachedGroupedSections = computed
        return computed
    }

    /// 结果变化时通知控制器重排二次弹出面板（控制器注入，模型不碰窗口）。
    public var onResultsChanged: (() -> Void)?
    /// 文件行点击：跳到父目录后尝试写入文件名（由 App 层实现）。
    public var onOpenFile: ((SearchResultItem) -> Void)?
    /// 查询变化后由 App 层扫描当前目录一层，补文件结果。
    public var onQueryChangedForFiles: ((String) -> Void)?
    /// 查询为 `/` 或 `~` 开头时由 App 层后台补全父目录子项。
    public var onQueryChangedForPaths: ((String) -> Void)?

    public var isExpansionVisible: Bool {
        guard isBarMode else { return false }
        return BarExpansionTrigger.shouldExpand(focused: inputFocused, query: query,
                                                hasContent: isSearching || !expansionSections.isEmpty)
    }

    /// 二次面板的分段：空闲态只列 RECENT → THIS APP（固定入口已由横栏承担，避免内容重复）；
    /// 搜索态 Folders → Files；`/` 或 `~` 路径态置顶实时父目录补全。空段由 Kit 省略。
    public var expansionSections: [BarExpansionSection] {
        if let cachedExpansionSections { return cachedExpansionSections }
        let grouped = groupedSections
        let result: [BarExpansionSection]
        if !isSearching {
            result = BarExpansionSections.idlePanel(recent: grouped.recent, app: grouped.app)
        } else {
            var built = BarExpansionSections.build(query: activeQuery,
                                                   recent: grouped.recent,
                                                   favorites: grouped.favorites,
                                                   app: grouped.app,
                                                   current: currentFolderSuggestion(),
                                                   files: fileItems)
            if PathCompletion.isPathQuery(activeQuery), !pathSuggestions.isEmpty {
                let liveRows = pathSuggestions.map { BarResultRow.folder($0) }
                let liveKeys = Set(pathSuggestions.map { PathKey.normalize($0.path) })
                if let folderIdx = built.firstIndex(where: { $0.kind == .folders }) {
                    let remaining = built[folderIdx].rows.filter { !liveKeys.contains(PathKey.normalize($0.path)) }
                    built[folderIdx] = BarExpansionSection(kind: .folders, rows: liveRows + remaining)
                } else {
                    built.insert(BarExpansionSection(kind: .folders, rows: liveRows), at: 0)
                }
            }
            result = built
        }
        cachedExpansionSections = result
        return result
    }

    public var expansionRows: [BarResultRow] {
        if let cachedExpansionRows { return cachedExpansionRows }
        let rows = expansionSections.flatMap(\.rows)
        cachedExpansionRows = rows
        return rows
    }

    public var selectedExpansionRow: BarResultRow? {
        let rows = expansionRows
        guard !rows.isEmpty else { return nil }
        return rows[min(max(0, expansionIndex), rows.count - 1)]
    }

    public func setFileItems(_ newItems: [SearchResultItem]) {
        if fileItems != newItems { fileItems = newItems }
        let rows = expansionRows
        if expansionIndex >= rows.count { expansionIndex = max(0, rows.count - 1) }
        onResultsChanged?()
    }

    public func setPathSuggestions(_ newItems: [FolderSuggestion], for targetQuery: String) {
        guard query == targetQuery, PathCompletion.isPathQuery(query) else { return }
        if pathSuggestions != newItems { pathSuggestions = newItems }
        let rows = expansionRows
        if expansionIndex >= rows.count { expansionIndex = max(0, rows.count - 1) }
        onResultsChanged?()
    }

    /// ↑↓ 在二次面板内移动，首尾循环。
    public func moveExpansion(by delta: Int) {
        let count = expansionRows.count
        guard count > 0 else { expansionIndex = 0; return }
        expansionIndex = (expansionIndex + delta + count) % count
    }

    /// 横栏 chips：只放固定快捷入口——当前目录 → FINDER SIDEBAR → 收藏；
    /// 最近访问与此 App 交给展开面板，两个表面不再重复同一批内容。
    public var barChipSet: OverlayBarChipSet { barChipSet(limit: barChipLimit) }

    /// `limit` 由横栏宽度决定，保证宽度不足时走 `+N` 而不是把 chip 裁掉。
    public func barChipSet(limit: Int) -> OverlayBarChipSet {
        if let cachedBarChipSet, cachedBarChipSet.limit == limit {
            return cachedBarChipSet.set
        }
        // 用未拉平的分组，过滤交给 `chips`，这样搜索时分组仍按原顺序追加。
        let grouped = groupedSections
        let set = OverlayBarLayout.shortcutChips(currentPath: currentFolderPath,
                                                 favorites: grouped.favorites,
                                                 finderSidebar: grouped.finderSidebar,
                                                 query: activeQuery,
                                                 limit: limit)
        cachedBarChipSet = (limit, set)
        return set
    }

    public var barChips: [OverlayBarChip] { barChipSet.visible }
    public var barOverflowChips: [OverlayBarChip] { barChipSet.overflow }

    /// THIS APP 分组标题：有面板取面板 App，无面板取前台 App。
    public var thisAppName: String? {
        OverlayBarLayout.thisAppName(panelApp: panel.flatMap { panelName($0) },
                                     frontmostApp: globalAppName)
    }

    private func panelName(_ panel: PanelInfo) -> String? {
        panel.appName.isEmpty ? panel.bundleID : panel.appName
    }

    /// 当前目录是否已在收藏里（决定菜单显示 Pin 还是 Unpin）。
    public var currentFolderIsFavorite: Bool {
        guard let currentFolderPath else { return false }
        let key = PathKey.normalize(currentFolderPath)
        return items.contains { PathKey.normalize($0.path) == key && $0.isFavorite }
    }

    /// 当前目录是否已是该面板 App 的默认目录（决定是否还显示 Set as default）。
    public var currentFolderIsDefaultForApp: Bool {
        guard sessionMode == .panel, let currentFolderPath else { return false }
        let key = PathKey.normalize(currentFolderPath)
        return items.contains { PathKey.normalize($0.path) == key && $0.isAppDefault }
    }

    public var barMenuContext: OverlayBarMenuContext {
        OverlayBarMenuContext(
            hasCurrentPath: currentFolderPath?.isEmpty == false,
            hasPanel: sessionMode == .panel,
            appName: thisAppName,
            isFavorite: currentFolderIsFavorite,
            isDefaultForApp: currentFolderIsDefaultForApp)
    }

    /// 横栏点击命中：行 id → 可跳转条目（-2 是当前目录的合成 chip）。
    public func jumpItem(forOverlayID id: Int64) -> FolderSuggestion? {
        if id == -2, let path = currentFolderPath {
            return FolderSuggestion(id: -2, path: path,
                                    displayName: (path as NSString).lastPathComponent,
                                    score: 0, visitCount: 0, lastVisited: nil,
                                    isFavorite: false, isAppMemory: false, isMissing: false)
        }
        return items.first { $0.id == id }
    }

    /// 当前目录的合成条目（用于右键菜单的 Pin / Set as default）。
    public func currentFolderSuggestion() -> FolderSuggestion? {
        guard let path = currentFolderPath, !path.isEmpty else { return nil }
        return FolderSuggestion(id: -2, path: path,
                                displayName: (path as NSString).lastPathComponent,
                                score: 0, visitCount: 0, lastVisited: nil,
                                isFavorite: currentFolderIsFavorite,
                                isAppMemory: currentFolderIsDefaultForApp,
                                isMissing: false)
    }

    public var onJump: ((FolderSuggestion) -> Void)?
    /// 无面板浮层的执行动作：在 Finder 中打开该目录。
    public var onOpenInFinder: ((FolderSuggestion) -> Void)?
    /// ⌃⌥F：跳到 Finder 当前目录。
    public var onJumpFinder: (() -> Void)?
    /// ⌃1–9：跳到第 n 个收藏。
    public var onFavorite: ((Int) -> Void)?
    /// 齿轮按钮 / 右键 Settings…：打开设置窗口（不关闭浮层）。
    public var onOpenSettings: (() -> Void)?
    public var onCopyPath: ((String) -> Void)?
    public var onReveal: ((String) -> Void)?
    public var onToggleFavorite: ((FolderSuggestion) -> Void)?
    /// 把任意目录设为当前面板 App 的默认目录（写入 app_memory 并 pinned）。
    public var onSetDefaultForApp: ((FolderSuggestion) -> Void)?
    public var onRemoveFromRecent: ((FolderSuggestion) -> Void)?
    /// 自动跳转后的 3 秒撤销入口；nil 表示没有可撤销的跳转。
    @Published public var undo: AutoJumpUndo?
    /// Retry：真的重跑一次跳转。
    public var onRetry: ((String) -> Void)?
    /// 撤销自动跳转：把面板跳回原目录。
    public var onUndoAutoJump: ((String) -> Void)?
    /// 过滤词变化：用于把关键字同步到面板自身的搜索框。
    public var onQueryChanged: ((String) -> Void)?
    /// 输入事件日志（点击命中 / 被合并 / 选中 / 请求跳转）。
    public var onInputEvent: ((String) -> Void)?

    /// 单击跳转模式下合并双击的第二下。
    private var clickCoalescer = JumpClickCoalescer()

    public init() {}

    public var isSearching: Bool {
        !activeQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 查询（含输入法组词）变化后统一通知：面板搜索同步、文件搜索、路径补全。
    private func notifyQueryChanged() {
        // 面板自身搜索只同步已上屏文本：输入法组词中的拼音不外泄到 Finder 搜索框。
        onQueryChanged?(query)
        let effective = activeQuery
        onQueryChangedForFiles?(effective)
        onQueryChangedForPaths?(effective)
    }

    /// 页脚只显示当前可用的快捷键符号；完整解释在 `accessibilityText`（tooltip / VoiceOver）。
    public var footerShortcut: OverlayFooterHint {
        OverlayHint.footerKeys(mode: sessionMode, clickMode: clickMode,
                               hasItems: !visibleItems.isEmpty,
                               readOnly: readOnlyMessage != nil,
                               language: L10n.currentLanguage())
    }

    public var selectedItem: FolderSuggestion? {
        visibleItems.first { $0.id == selectedID }
    }

    /// 界面分组后的可见顺序（收藏 → 当前 App → 最近），键盘选择必须与之一致。
    public var orderedItems: [FolderSuggestion] {
        groupedSections.all
    }

    /// 过滤后的可见顺序：
    /// - 无过滤词：按分组（收藏 → APP → 最近）；
    /// - 有过滤词：按 `FolderSearch` 的相关度拉平展示（名称前缀优先）。
    public var visibleItems: [FolderSuggestion] {
        if let cachedVisibleItems { return cachedVisibleItems }
        let computed = isSearching
            ? SuggestionRanking.deduped(FolderSearch.filter(items, query: activeQuery))
            : groupedSections.all
        cachedVisibleItems = computed
        return computed
    }

    public var sections: SuggestionGrouping.Sections {
        if let cachedSections { return cachedSections }
        let computed: SuggestionGrouping.Sections
        if isSearching {
            computed = SuggestionGrouping.Sections(favorites: visibleItems, app: [], recent: [])
        } else {
            computed = groupedSections
        }
        cachedSections = computed
        return computed
    }

    public var state: OverlayState {
        OverlayStateMachine.state(isLoading: isLoading, itemCount: visibleItems.count, failure: failure)
    }

    /// 候选读取完成：结束 loading，并保证选中项仍然可见。
    public func setItems(_ newItems: [FolderSuggestion]) {
        if items != newItems { items = newItems }
        isLoading = false
        syncSelection()
        if expansionIndex >= expansionRows.count { expansionIndex = 0 }
        onResultsChanged?()
    }

    public func setQuery(_ newQuery: String, caretIndex newCaret: Int? = nil) {
        let changed = newQuery != query
        guard changed else {
            if let newCaret { caretIndex = min(max(0, newCaret), query.count) }
            selectAll = false
            return
        }
        query = newQuery
        caretIndex = min(max(0, newCaret ?? newQuery.count), newQuery.count)
        selectAll = false
        if !PathCompletion.isPathQuery(newQuery) {
            pathSuggestions = []
        }
        status = nil
        statusProgress = false
        failure = nil
        undo = nil
        isLoading = false
        syncSelection()
        expansionIndex = 0
        if isSearching { selectionUserDriven = !visibleItems.isEmpty }
        onInputEvent?("query: \"\(newQuery)\" visible=\(visibleItems.count)")
        notifyQueryChanged()
        onResultsChanged?()
    }

    /// 在光标位置插入文本（若处于全选态则替换整个查询）。
    public func insertQueryText(_ text: String) {
        guard !text.isEmpty else { return }
        inputFocused = true
        if selectAll {
            setQuery(text, caretIndex: text.count)
            return
        }
        let idx = min(max(0, caretIndex), query.count)
        let insertPos = query.index(query.startIndex, offsetBy: idx)
        var updated = query
        updated.insert(contentsOf: text, at: insertPos)
        setQuery(updated, caretIndex: idx + text.count)
    }

    public func appendQuery(_ text: String) {
        // 用户开始打字就是进入输入态：光标出现，二次面板按 focused 的规则展开。
        insertQueryText(text)
    }

    public func moveCaret(by delta: Int) {
        guard !query.isEmpty else {
            caretIndex = 0
            selectAll = false
            return
        }
        if selectAll {
            caretIndex = delta < 0 ? 0 : query.count
            selectAll = false
            return
        }
        caretIndex = min(max(0, caretIndex + delta), query.count)
    }

    public func selectAllQuery() {
        guard !query.isEmpty else { return }
        selectAll = true
        caretIndex = query.count
    }

    /// 点击横栏输入区：进入输入态并立即展开二级面板（即使查询为空）。
    public func focusInput() {
        guard !inputFocused else { return }
        inputFocused = true
        caretIndex = query.count
        selectAll = false
        selectionUserDriven = false
        onResultsChanged?()
    }

    public func blurInput() {
        guard inputFocused || focusedElement != nil || !markedText.isEmpty || selectAll else { return }
        inputFocused = false
        focusedElement = nil
        markedText = ""
        selectAll = false
        onResultsChanged?()
    }

    public func deleteBackward() {
        guard !query.isEmpty else { return }
        if selectAll {
            setQuery("", caretIndex: 0)
            return
        }
        let idx = min(max(0, caretIndex), query.count)
        guard idx > 0 else { return }
        var updated = query
        let removeIndex = updated.index(updated.startIndex, offsetBy: idx - 1)
        updated.remove(at: removeIndex)
        setQuery(updated, caretIndex: idx - 1)
    }

    public func clearQuery() {
        if !markedText.isEmpty {
            markedText = ""
        }
        setQuery("", caretIndex: 0)
    }

    private func syncSelection() {
        let visible = visibleItems
        if let selectedID, visible.contains(where: { $0.id == selectedID }) { return }
        selectedID = visible.first?.id
        if visible.isEmpty { selectionUserDriven = false }
    }

    /// 失败态：红色“未生效” + Retry + 复制路径的数据来源。
    public func showFailure(_ info: JumpFailureInfo) {
        isLoading = false
        failure = info
        status = nil
        statusProgress = false
        undo = nil
    }

    /// 自动跳转成功后的 3 秒撤销提示：只在读得到原目录时才调用。
    public func showUndo(_ undo: AutoJumpUndo, message: String) {
        isLoading = false
        failure = nil
        status = message
        statusProgress = false
        self.undo = undo
    }

    public func clearUndo() {
        undo = nil
    }

    /// 清除横栏或侧栏上的当前反馈提示（失败/状态/撤销），让列表或 chips 立即恢复。
    public func dismissFeedback() {
        failure = nil
        status = nil
        statusProgress = false
        undo = nil
    }

    /// 撤销按钮：过期或已被覆盖时不执行。
    public func requestUndo(now: Date = Date()) {
        guard let undo, undo.canUndo(at: now) else {
            self.undo = nil
            return
        }
        let path = undo.previousPath
        self.undo = nil
        status = L10n.t(.overlayUndoInProgress)
        statusProgress = true
        failure = nil
        onInputEvent?("undo: path=\(path)")
        onUndoAutoJump?(path)
    }

    /// Retry 必须真的重跑：先回到 loading 并清掉失败，再交给 `onRetry`。
    public func retry() {
        guard let failure, let path = OverlayStateMachine.retryPath(for: failure) else {
            onInputEvent?("retry: refused (no path)")
            return
        }
        self.failure = nil
        status = nil
        statusProgress = false
        undo = nil
        isLoading = true
        onInputEvent?("retry: path=\(path)")
        onRetry?(path)
    }

    public func select(_ item: FolderSuggestion) {
        selectedID = item.id
        selectionUserDriven = true
        status = nil
        statusProgress = false
        failure = nil
        undo = nil
        onInputEvent?("select: item=\(item.id) path=\(item.path)")
    }

    /// 单击模式入口：同一时间窗内的第二下（双击）不再触发跳转。
    public func jumpFromClick(_ item: FolderSuggestion,
                              now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard clickCoalescer.accept(at: now) else {
            onInputEvent?("click: ignored (double-click coalesced) item=\(item.id) path=\(item.path)")
            return
        }
        onInputEvent?("click: hit row item=\(item.id) path=\(item.path)")
        jump(item)
    }

    public func resetClickCoalescer() {
        clickCoalescer.reset()
    }

    /// AppKit 点击命中用：SwiftUI 上报的行矩形（左上原点、y 向下）。
    /// 故意不用 @Published，避免“布局 → 上报 → 再布局”的循环。
    public private(set) var rowRects: [OverlayRowRect] = []

    public func setRowRects(_ rects: [OverlayRowRect]) {
        if rowRects != rects { rowRects = rects }
    }

    /// 齿轮按钮的命中矩形；AppKit 层优先用它，命中即打开设置，不落到行上。
    public private(set) var gearRect: CGRect = .zero

    public func setGearRect(_ rect: CGRect) {
        if gearRect != rect { gearRect = rect }
    }

    /// 3 秒撤销按钮的命中矩形；nil/zero 表示当前没有撤销入口。
    public private(set) var undoRect: CGRect = .zero

    public func setUndoRect(_ rect: CGRect) {
        if undoRect != rect { undoRect = rect }
    }

    /// 横栏“…”溢出菜单的命中矩形。
    public private(set) var barMenuRect: CGRect = .zero

    public func setBarMenuRect(_ rect: CGRect) {
        if barMenuRect != rect { barMenuRect = rect }
    }

    /// 横栏 `+N` 溢出按钮的命中矩形。
    public private(set) var barOverflowRect: CGRect = .zero

    public func setBarOverflowRect(_ rect: CGRect) {
        if barOverflowRect != rect { barOverflowRect = rect }
    }

    /// 横栏输入区的命中矩形：点击它进入输入态并展开二级面板，绝不落到 chip/行跳转。
    public private(set) var barInputRect: CGRect = .zero

    public func setBarInputRect(_ rect: CGRect) {
        if barInputRect != rect { barInputRect = rect }
    }

    public private(set) var retryRect: CGRect = .zero
    public func setRetryRect(_ rect: CGRect) {
        if retryRect != rect { retryRect = rect }
    }

    public private(set) var copyPathRect: CGRect = .zero
    public func setCopyPathRect(_ rect: CGRect) {
        if copyPathRect != rect { copyPathRect = rect }
    }

    public private(set) var dismissFeedbackRect: CGRect = .zero
    public func setDismissFeedbackRect(_ rect: CGRect) {
        if dismissFeedbackRect != rect { dismissFeedbackRect = rect }
    }

    public private(set) var clearQueryRect: CGRect = .zero
    public func setClearQueryRect(_ rect: CGRect) {
        if clearQueryRect != rect { clearQueryRect = rect }
    }

    public private(set) var readOnlySettingsRect: CGRect = .zero
    public func setReadOnlySettingsRect(_ rect: CGRect) {
        if readOnlySettingsRect != rect { readOnlySettingsRect = rect }
    }

    /// AppKit 层唯一的点击入口。语义与 SwiftUI 手势时代一致，统一由 `OverlayClickSemantics` 决定。
    public func handleClick(_ item: FolderSuggestion, mode: OverlayClickMode, clickCount: Int) {
        switch OverlayClickSemantics.intent(mode: mode, clickCount: clickCount) {
        case .jump:
            if mode == .singleJump {
                jumpFromClick(item)
            } else {
                jump(item)
            }
        case .select:
            select(item)
        case .none:
            break
        }
    }

    public func jump(_ item: FolderSuggestion) {
        selectedID = item.id
        selectionUserDriven = true
        failure = nil
        status = nil
        statusProgress = false
        undo = nil
        if sessionMode == .global {
            onInputEvent?("open: finder item=\(item.id) path=\(item.path)")
            onOpenInFinder?(item)
            return
        }
        if let readOnlyMessage {
            onInputEvent?("jump: blocked by read-only overlay (\(readOnlyMessage)) item=\(item.id)")
            return
        }
        onInputEvent?("jump: request item=\(item.id) path=\(item.path)")
        onJump?(item)
    }

    public func showUnavailable(_ item: FolderSuggestion) {
        selectedID = item.id
        selectionUserDriven = true
        showFailure(JumpFailureInfo(message: L10n.format(.overlayUnavailableFormat, item.displayName),
                                    path: item.path, isRetryable: false))
    }
}

/// 焦点环渲染参数：非 key 窗口用中性色（不借强调蓝），Increase Contrast 时加重。
struct OverlayFocusRingStyle {
    let ink: Color
    let increaseContrast: Bool
    let reduceMotion: Bool

    var strokeColor: Color {
        ink.opacity(OverlayFocusRing.strokeOpacity(increaseContrast: increaseContrast))
    }
}

private struct OverlayFocusRingModifier: ViewModifier {
    let isFocused: Bool
    let style: OverlayFocusRingStyle
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        content
            .overlay {
                if isFocused {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(style.strokeColor, lineWidth: OverlayFocusRing.lineWidth)
                        .padding(-2)
                        .allowsHitTesting(false)
                }
            }
            // Reduce Motion 下直接切换，不靠动画表达焦点。
            .animation(style.reduceMotion ? nil : .easeOut(duration: 0.12), value: isFocused)
    }
}

extension View {
    func overlayFocusRing(_ isFocused: Bool, style: OverlayFocusRingStyle,
                          cornerRadius: CGFloat = OverlayFocusRing.cornerRadius) -> some View {
        modifier(OverlayFocusRingModifier(isFocused: isFocused, style: style,
                                          cornerRadius: cornerRadius))
    }
}

public struct OverlayView: View {
    @ObservedObject var model: OverlayModel
    @State private var hoveredID: Int64?
    @State private var hoveredChipID: Int64?
    @GestureState private var pressedID: Int64?
    @State private var languageTick = 0
    /// 每次按键的短促强调：背景变亮 80ms，让输入有即时反馈。
    @State private var queryPulse = false
    @State private var queryPulseToken = 0
    /// 焦点链变化时同步 VoiceOver 焦点；非 key 窗口能否真正跟随由探针/实录验证。
    @AccessibilityFocusState private var accessibilityFocus: OverlayFocusElement?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 表面 token：深色外观沿用深灰 HUD，浅色外观翻成浅色玻璃。
    /// 不透明度只作用于背景层，文字/图标/焦点环仍按原 token 全量绘制。
    private var tone: OverlaySurfaceTone { colorScheme == .dark ? .dark : .light }

    private var surfaceOpacity: Double {
        OverlaySurfaceOpacity.clamped(model.surfaceOpacity, tone: tone,
                                      increaseContrast: colorSchemeContrast == .increased)
    }

    private var surface: OverlaySurfaceTokens {
        OverlaySurfaceStyle.tokens(tone: tone,
                                   increaseContrast: colorSchemeContrast == .increased,
                                   surfaceOpacity: surfaceOpacity)
    }

    /// 浮层窗口恒为非 key（`canBecomeKey = false`），选中态因此只能用中性色。
    private var chrome: OverlayChromeTokens {
        OverlayWindowChrome.tokens(isKey: false,
                                   increaseContrast: colorSchemeContrast == .increased)
    }

    /// 文字/图标基色随表面反转。
    private var ink: Color { surface.ink == .light ? .white : .black }

    private var animationScale: Double { reduceMotion ? 0 : 1 }

    /// 焦点环参数：非 key 窗口用中性色，不借强调蓝；画在控件外侧，避免挤变形。
    private func focusRingStyle() -> OverlayFocusRingStyle {
        OverlayFocusRingStyle(ink: ink,
                              increaseContrast: colorSchemeContrast == .increased,
                              reduceMotion: reduceMotion)
    }

    private func t(_ key: L10nKey) -> String {
        _ = languageTick
        return L10n.t(key, language: L10n.currentLanguage())
    }

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter
    }()

    public init(model: OverlayModel) {
        self.model = model
    }

    public var body: some View {
        Group {
            if model.isBarMode { barLayout } else { sideLayout }
        }
        .coordinateSpace(name: OverlayRowRectsKey.coordinateSpace)
        .onPreferenceChange(OverlayRowRectsKey.self) { model.setRowRects($0) }
        .onPreferenceChange(OverlayGearRectKey.self) { rect in
            model.setGearRect(rect)
            if rect.width > 0, rect.height > 0 {
                Diagnostics.shared.log("overlay gear rect=\(rect)")
            }
        }
        .onPreferenceChange(OverlayUndoRectKey.self) { rect in
            model.setUndoRect(rect)
        }
        .onPreferenceChange(OverlayBarMenuRectKey.self) { rect in
            model.setBarMenuRect(rect)
        }
        .onPreferenceChange(OverlayBarOverflowRectKey.self) { rect in
            model.setBarOverflowRect(rect)
        }
        .onPreferenceChange(OverlayBarInputRectKey.self) { rect in
            model.setBarInputRect(rect)
        }
        .onPreferenceChange(OverlayRetryRectKey.self) { model.setRetryRect($0) }
        .onPreferenceChange(OverlayCopyPathRectKey.self) { model.setCopyPathRect($0) }
        .onPreferenceChange(OverlayDismissRectKey.self) { model.setDismissFeedbackRect($0) }
        .onPreferenceChange(OverlayClearQueryRectKey.self) { model.setClearQueryRect($0) }
        .onPreferenceChange(OverlaySettingsActionRectKey.self) { model.setReadOnlySettingsRect($0) }
        .onReceive(NotificationCenter.default.publisher(for: L10n.didChangeNotification)) { _ in
            languageTick += 1
        }
        .onChange(of: model.focusedElement) { _, focus in
            accessibilityFocus = focus
        }
    }

    /// 旧侧栏布局：完整列表 + 页脚。
    private var sideLayout: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            divider
            if model.sessionMode == .panel, let notice = model.readOnlyMessage {
                readOnlyBanner(notice)
                divider
            }
            stateContent
            if showsFooter {
                divider
                footer
            }
        }
        .frame(width: 320, height: 348)
        .background(OverlayBackdrop(opacity: surfaceOpacity))
        .clipShape(RoundedRectangle(cornerRadius: BarOverlayVisualStyle.panelCornerRadius,
                                    style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: BarOverlayVisualStyle.panelCornerRadius,
                             style: .continuous)
                .strokeBorder(Color.primary.opacity(chrome.surfaceBorderOpacity), lineWidth: 0.5)
        )
        .shadow(color: Color.black.opacity(0.16), radius: 10, y: 4)
    }

    // MARK: - 横栏（贴对话框）

    private var barCornerShape: RoundedRectangle {
        // 四角统一圆角；贴面板一侧不再切直角，视觉缝隙靠 1pt 描边衔接。
        RoundedRectangle(cornerRadius: BarOverlayVisualStyle.barCornerRadius, style: .continuous)
    }

    /// 深色外观：模糊 + 近黑底 + 轻白；浅色外观：模糊 + 轻黑底 + 高白，文字同步转深色。
    private var barSurface: some View {
        ZStack {
            OverlayBackdrop(opacity: surfaceOpacity)
            Rectangle().fill(Color.black.opacity(surface.scrimBlack * surfaceOpacity))
            Rectangle().fill(Color.white.opacity(surface.fillWhite * surfaceOpacity))
        }
    }

    private var barLayout: some View {
        let feedback = BarFeedbackPolicy.resolve(
            readOnlyMessage: model.readOnlyMessage,
            failure: model.failure,
            status: model.status,
            statusProgress: model.statusProgress,
            hasUndo: model.undo != nil)
        return GeometryReader { proxy in
            let limit = OverlayBarLayout.chipLimit(availableWidth: proxy.size.width)
            HStack(spacing: BarOverlayVisualStyle.barItemSpacing) {
                barAppBadge
                barSearchField
                if feedback == .none {
                    barChipsRow(limit: limit)
                } else {
                    barFeedbackBanner(feedback)
                }
                Spacer(minLength: 2)
                if OverlayBarLayout.showsShortcutHint(mode: model.resolvedPlacement) {
                    barShortcutHint
                }
                barGearButton
                barMenuButton
            }
            .padding(.horizontal, BarOverlayVisualStyle.barHorizontalPadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onAppear { model.barChipLimit = limit }
            .onChange(of: proxy.size.width) { _ in model.barChipLimit = limit }
        }
        .background(barSurface)
        .clipShape(barCornerShape)
        .overlay(barCornerShape.strokeBorder(
            ink.opacity(surface.borderOpacity), lineWidth: 1))
        .shadow(color: Color.black.opacity(0.28), radius: 10, y: 4)
    }

    @ViewBuilder
    private func barFeedbackBanner(_ feedback: BarFeedbackContent) -> some View {
        switch feedback {
        case .none:
            EmptyView()
        case .readOnly(let message):
            HStack(spacing: 6) {
                Image(systemName: "lock.fill")
                    .font(.system(size: OverlayTypography.size(for: .secondary), weight: .semibold))
                    .foregroundStyle(.orange)
                Text(message)
                    .font(.system(size: OverlayTypography.size(for: .secondary)))
                    .foregroundStyle(ink.opacity(surface.primaryTextOpacity))
                    .lineLimit(1)
                    .truncationMode(.tail)
                barActionChip(t(.menuSettings), tint: .orange,
                              key: OverlaySettingsActionRectKey.self)
            }
            .padding(.horizontal, 8)
            .frame(minHeight: OverlayMetrics.minimumHitTarget)
            .background(Color.orange.opacity(0.16),
                        in: RoundedRectangle(cornerRadius: OverlayControlMetrics.cornerRadius,
                                             style: .continuous))
            .help(message)
        case .failure(let info):
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: OverlayTypography.size(for: .secondary), weight: .semibold))
                    .foregroundStyle(.red)
                Text(info.message)
                    .font(.system(size: OverlayTypography.size(for: .secondary), weight: .medium))
                    .foregroundStyle(ink.opacity(surface.primaryTextOpacity))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if OverlayStateMachine.retryPath(for: info) != nil {
                    barActionChip(t(.overlayRetry), tint: .red, key: OverlayRetryRectKey.self)
                }
                if info.path != nil {
                    barActionChip(t(.overlayCopyPath), tint: ink.opacity(surface.primaryTextOpacity),
                                  key: OverlayCopyPathRectKey.self)
                }
                Image(systemName: "xmark")
                    .font(.system(size: OverlayTypography.size(for: .caption), weight: .semibold))
                    .foregroundStyle(ink.opacity(surface.secondaryTextOpacity))
                    .frame(width: 22, height: OverlayMetrics.minimumHitTarget)
                    .contentShape(Rectangle())
                    .background(reportRect(OverlayDismissRectKey.self))
            }
            .padding(.horizontal, 8)
            .frame(minHeight: OverlayMetrics.minimumHitTarget)
            .background(Color.red.opacity(0.14),
                        in: RoundedRectangle(cornerRadius: OverlayControlMetrics.cornerRadius,
                                             style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: OverlayControlMetrics.cornerRadius, style: .continuous)
                    .strokeBorder(Color.red.opacity(0.28), lineWidth: 0.5)
            )
            .help(info.path.map { "\(info.message)\n\($0)" } ?? info.message)
        case .undo(let message):
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: OverlayTypography.size(for: .secondary), weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                Text(message)
                    .font(.system(size: OverlayTypography.size(for: .secondary)))
                    .foregroundStyle(ink.opacity(surface.primaryTextOpacity))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(t(.overlayUndoAutoJump))
                    .font(.system(size: OverlayTypography.size(for: .secondary), weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 6)
                    .frame(minWidth: OverlayUndoLink.minimumHitWidth,
                           minHeight: OverlayMetrics.minimumHitTarget)
                    .background(ink.opacity(0.08),
                                in: RoundedRectangle(cornerRadius: OverlayControlMetrics.cornerRadius,
                                                     style: .continuous))
                    .background(reportRect(OverlayUndoRectKey.self))
            }
            .padding(.horizontal, 8)
            .frame(minHeight: OverlayMetrics.minimumHitTarget)
            .background(ink.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: OverlayControlMetrics.cornerRadius,
                                             style: .continuous))
        case .status(let message, let inProgress):
            HStack(spacing: 6) {
                Image(systemName: inProgress ? "arrow.right.circle.fill" : "checkmark.circle.fill")
                    .font(.system(size: OverlayTypography.size(for: .secondary), weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                Text(message)
                    .font(.system(size: OverlayTypography.size(for: .secondary)))
                    .foregroundStyle(ink.opacity(surface.primaryTextOpacity))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(.horizontal, 8)
            .frame(minHeight: OverlayMetrics.minimumHitTarget)
            .background(ink.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: OverlayControlMetrics.cornerRadius,
                                             style: .continuous))
            .help(message)
        }
    }

    private func barActionChip<Key: PreferenceKey>(
        _ title: String, tint: Color, key: Key.Type
    ) -> some View where Key.Value == CGRect {
        Text(title)
            .font(.system(size: OverlayTypography.size(for: .secondary), weight: .semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .frame(minHeight: OverlayMetrics.minimumHitTarget)
            .background(ink.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: OverlayControlMetrics.cornerRadius,
                                             style: .continuous))
            .contentShape(Rectangle())
            .background(reportRect(key))
    }

    private func reportRect<Key: PreferenceKey>(_ key: Key.Type) -> some View where Key.Value == CGRect {
        GeometryReader { proxy in
            Color.clear.preference(
                key: key,
                value: proxy.frame(in: .named(OverlayRowRectsKey.coordinateSpace)))
        }
    }

    /// 横栏最左侧的 App 徽标：白字首字母 + 圆角方块，对应参考图里搜索框左边的方块图标。
    private var barAppBadge: some View {
        Text(BarOverlayVisualStyle.appBadgeInitial(name: barAppName))
            .font(.system(size: OverlayTypography.size(for: .body), weight: .semibold))
            .foregroundStyle(ink.opacity(surface.primaryTextOpacity))
            .frame(width: BarOverlayVisualStyle.appBadgeSize,
                   height: BarOverlayVisualStyle.appBadgeSize)
            .background(ink.opacity(0.14),
                        in: RoundedRectangle(cornerRadius: BarOverlayVisualStyle.appBadgeCornerRadius,
                                             style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: BarOverlayVisualStyle.appBadgeCornerRadius,
                                 style: .continuous)
                    .strokeBorder(ink.opacity(chrome.surfaceBorderOpacity), lineWidth: 0.5)
            )
            .help(barAppName ?? "GoToFinder")
    }

    private var barAppName: String? {
        if let name = model.panel?.appName, !name.isEmpty { return name }
        if let name = model.globalAppName, !name.isEmpty { return name }
        return nil
    }


    /// 非激活面板不能成为 key window，真正的输入走 `OverlayKeyTap`；
    /// 这里只是同一份 `model.query` 的只读展示。
    /// 光标只在真正的输入态出现，位置按输入文字的真实排版宽度计算。
    private var barSearchField: some View {
        let displayText = model.activeQuery
        let hasClearButton = !displayText.isEmpty
        let maxTextWidth = 190.0 - 16.0 - 20.0 - (hasClearButton ? 22.0 : 0.0)
            - BarInputCaretModel.horizontalPadding - 6.0
        let effectiveCaretIndex = model.markedText.isEmpty
            ? model.caretIndex
            : displayText.count
        let caret = BarInputCaretModel(
            isActive: model.inputFocused,
            text: displayText,
            placeholder: t(.overlayBarPlaceholder),
            caretIndex: effectiveCaretIndex,
            selectAll: model.selectAll && model.markedText.isEmpty,
            maxTextWidth: maxTextWidth,
            measureTextWidth: { Self.textWidth($0, weight: displayText.isEmpty ? .regular : .medium) })
        return HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: OverlayTypography.size(for: .secondary), weight: .medium))
                .foregroundStyle(ink.opacity(surface.secondaryTextOpacity))
            ZStack(alignment: .leading) {
                if caret.showsPlaceholder {
                    Text(caret.placeholder)
                        .font(.system(size: OverlayTypography.size(for: .body)))
                        .foregroundStyle(ink.opacity(surface.tertiaryTextOpacity))
                        .lineLimit(1)
                        .padding(.leading, caret.placeholderX)
                }
                if caret.showsSelection {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(Color.accentColor.opacity(0.32))
                        .frame(width: max(4, min(caret.selectionWidth, maxTextWidth)), height: 15)
                        .padding(.leading, BarInputCaretModel.horizontalPadding)
                        .offset(x: caret.textOffset)
                }
                if !displayText.isEmpty {
                    (Text(model.query) + Text(model.markedText).underline())
                        .font(.system(size: OverlayTypography.size(for: .body), weight: .medium))
                        .foregroundStyle(ink.opacity(surface.primaryTextOpacity))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.leading, BarInputCaretModel.horizontalPadding)
                        .offset(x: caret.textOffset)
                }
                if caret.showsCaret {
                    TimelineView(.periodic(from: .now, by: BarSearchFeedback.caretPeriod)) { context in
                        let elapsed = context.date.timeIntervalSince1970
                        RoundedRectangle(cornerRadius: 0.8)
                            .fill(ink.opacity(0.85))
                            .frame(width: BarInputCaretModel.caretWidth, height: 12)
                            .opacity(BarSearchFeedback.caretVisible(at: elapsed) ? 1 : 0.35)
                    }
                    .offset(x: caret.caretX)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipped()
            if hasClearButton {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: OverlayTypography.size(for: .secondary)))
                    .foregroundStyle(ink.opacity(surface.secondaryTextOpacity))
                    .frame(width: 18, height: OverlayMetrics.minimumHitTarget)
                    .contentShape(Rectangle())
                    .help(t(.overlayClearFilter))
                    .background(reportRect(OverlayClearQueryRectKey.self))
            }
        }
        .padding(.horizontal, 8)
        .frame(width: 190, height: OverlayMetrics.minimumHitTarget, alignment: .leading)
        // 参考图里输入区平时没有药丸/边框，只有真正聚焦时浮出一层很轻的底。
        .background(
            RoundedRectangle(cornerRadius: OverlayControlMetrics.cornerRadius, style: .continuous)
                .fill(ink.opacity(queryPulse ? 0.10 : (model.inputFocused ? 0.06 : 0)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: OverlayControlMetrics.cornerRadius, style: .continuous)
                .strokeBorder(ink.opacity(model.inputFocused ? 0.10 : 0), lineWidth: 0.5)
        )
        .animation(.easeOut(duration: BarSearchFeedback.focusFadeDuration * animationScale),
                   value: model.inputFocused)
        .animation(.easeOut(duration: BarSearchFeedback.focusFadeDuration * animationScale),
                   value: model.activeQuery)
        .background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: OverlayBarInputRectKey.self,
                    value: proxy.frame(in: .named(OverlayRowRectsKey.coordinateSpace)))
            }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(t(.overlayBarPlaceholder)))
        .accessibilityValue(Text(model.activeQuery))
        .accessibilityFocused($accessibilityFocus, equals: .searchField)
        .overlayFocusRing(model.focusedElement == .searchField, style: focusRingStyle(),
                          cornerRadius: OverlayControlMetrics.cornerRadius)
        .onChange(of: model.query) { _ in
            queryPulseToken += 1
            let token = queryPulseToken
            queryPulse = true
            DispatchQueue.main.asyncAfter(deadline: .now() + BarSearchFeedback.keyEmphasisDuration) {
                guard queryPulseToken == token else { return }
                queryPulse = false
            }
        }
    }

    /// 与 SwiftUI `Text` 同一字体测量排版宽度，光标不写死坐标。
    private static func textWidth(_ text: String,
                                  weight: NSFont.Weight) -> Double {
        let font = NSFont.systemFont(ofSize: OverlayTypography.bodySize, weight: weight)
        return Double((text as NSString).size(withAttributes: [.font: font]).width)
    }

    /// 参考图没有 keycap 盒子：只留浅灰快捷键符号；"前往" 文字进 tooltip / VoiceOver。
    private var barShortcutHint: some View {
        let hint = OverlayHint.barShortcut(language: L10n.currentLanguage())
        return Text(hint.keys.joined(separator: " "))
            .font(.system(size: OverlayTypography.size(for: .caption), weight: .medium,
                          design: .monospaced))
            .foregroundStyle(ink.opacity(surface.secondaryTextOpacity))
            .fixedSize()
            .help(hint.accessibilityText)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(hint.accessibilityText))
    }

    private func barChipsRow(limit: Int) -> some View {
        let set = model.barChipSet(limit: limit)
        return HStack(spacing: 4) {
            ForEach(Array(set.visible.enumerated()), id: \.element.id) { offset, chip in
                barChipView(chip)
                // 参考图里当前项之后有一根竖分隔线，把“当前”与其它位置隔开。
                if chip.isCurrent, offset + 1 < set.visible.count {
                    Rectangle()
                        .fill(ink.opacity(chrome.dividerOpacity))
                        .frame(width: 1, height: 16)
                        .padding(.horizontal, 2)
                }
            }
            if !set.overflow.isEmpty {
                barOverflowButton(count: set.overflow.count)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
    }

    private func barChipView(_ chip: OverlayBarChip) -> some View {
        let isHovered = hoveredChipID == chip.id
        let isPressed = pressedID == chip.id
        let isSelected = model.selectedID == chip.id
        let visual = OverlayChipStyle.state(isHovered: isHovered, isPressed: isPressed,
                                            isSelected: isSelected)
        let presentation = BarOverlayVisualStyle.chipPresentation(isCurrent: chip.isCurrent)
        // 当前项有一层静态浅底，其余 chip 只有 hover/按下/键盘选中时才出现底色。
        // 选中态用中性 token：浮层窗口不是 key window，不能用强调色假装焦点。
        let fill = max(presentation.showsCurrentLabel
                       ? BarOverlayVisualStyle.currentChipFillOpacity : 0,
                       visual == .selected ? chrome.selectionFillOpacity
                                           : BarOverlayVisualStyle.chipFillOpacity(visual))
        let borderOpacity = visual == .selected ? chrome.selectionBorderOpacity
                                                : BarOverlayVisualStyle.chipBorderOpacity(visual)
        return HStack(spacing: 5) {
            if presentation.showsStatusDot {
                Circle()
                    .fill(Color(red: BarOverlayVisualStyle.statusDotColor.red,
                                green: BarOverlayVisualStyle.statusDotColor.green,
                                blue: BarOverlayVisualStyle.statusDotColor.blue))
                    .frame(width: 6, height: 6)
            } else {
                Image(systemName: barChipIcon(chip.kind))
                    .font(.system(size: OverlayTypography.size(for: .secondary), weight: .semibold))
                    .foregroundStyle(Color.orange)
            }
            Text(chip.title)
                .font(.system(size: OverlayTypography.size(for: .body),
                              weight: chip.isCurrent ? .medium : .regular))
                .foregroundStyle(ink.opacity(chip.isCurrent ? surface.primaryTextOpacity
                                                            : surface.secondaryTextOpacity))
                .lineLimit(1)
                // 宽度不足时截断目录名，而不是让“当前”徽标被裁掉。
                .truncationMode(.tail)
            if presentation.showsCurrentLabel {
                Text(t(.overlayBarCurrent))
                    .font(.system(size: OverlayTypography.size(for: .caption)))
                    .foregroundStyle(ink.opacity(surface.tertiaryTextOpacity))
                    .fixedSize()
                    .layoutPriority(1)
            }
        }
        .padding(.horizontal, 8)
        .frame(minHeight: OverlayChipStyle.minHitHeight)
        .background(
            RoundedRectangle(cornerRadius: OverlayControlMetrics.cornerRadius, style: .continuous)
                .fill(ink.opacity(fill))
        )
        .overlay(
            RoundedRectangle(cornerRadius: OverlayControlMetrics.cornerRadius, style: .continuous)
                .strokeBorder(ink.opacity(borderOpacity),
                              lineWidth: visual == .selected ? 1 : 0.5)
        )
        .animation(.easeOut(duration: OverlayChipStyle.hoverFadeDuration * animationScale),
                   value: isHovered)
        .contentShape(RoundedRectangle(cornerRadius: OverlayControlMetrics.cornerRadius))
        .onHover { hovering in
            hoveredChipID = hovering ? chip.id : nil
            if hovering { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
        }
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.03)
                .updating($pressedID) { _, state, _ in state = chip.id }
        )
        .contextMenu { barChipMenu(chip) }
        .background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: OverlayRowRectsKey.self,
                    value: [OverlayRowRect(id: chip.id,
                                           rect: proxy.frame(in: .named(OverlayRowRectsKey.coordinateSpace)))])
            }
        )
        .help(chip.path)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(chip.isCurrent
                                 ? "\(chip.title), \(t(.overlayBarCurrent))"
                                 : chip.title))
        .accessibilityValue(Text(abbreviated(chip.path)))
        .accessibilityFocused($accessibilityFocus, equals: .chip(chip.id))
        .overlayFocusRing(model.focusedElement == .chip(chip.id), style: focusRingStyle())
    }

    /// 参考图里磁盘/卷用磁盘图标，其余都是黄色文件夹；当前项用绿点替代图标。
    private func barChipIcon(_ kind: OverlayBarChipKind) -> String {
        switch kind {
        case .finderSidebar: return "externaldrive.fill"
        case .app: return "app.badge"
        case .favorite, .recent, .current: return "folder.fill"
        }
    }

    @ViewBuilder
    private func barChipMenu(_ chip: OverlayBarChip) -> some View {
        let context = model.barMenuContext
        let item = model.jumpItem(forOverlayID: chip.id) ?? model.currentFolderSuggestion()
        if let item {
            let groups = OverlayContextMenu.groups(for: item, context: context)
            ForEach(Array(groups.enumerated()), id: \.offset) { index, group in
                if index > 0 { Divider() }
                ForEach(group, id: \.self) { action in
                    Button(action.title(language: L10n.currentLanguage(),
                                        appName: context.appName)) {
                        perform(action, item: item, context: context)
                    }
                }
            }
        }
    }

    private func perform(_ action: OverlayContextAction, item: FolderSuggestion,
                         context: OverlayBarMenuContext) {
        switch action {
        case .pin, .unpin:
            model.onToggleFavorite?(item)
        case .setAsDefault:
            model.onSetDefaultForApp?(item)
        case .removeFromRecent:
            model.onRemoveFromRecent?(item)
        case .copyPath:
            model.onCopyPath?(item.path)
        case .revealInFinder:
            model.onReveal?(item.path)
        case .settings:
            model.onOpenSettings?()
        }
    }

    private func barOverflowButton(count: Int) -> some View {
        Text("+\(count)")
            .font(.system(size: OverlayTypography.size(for: .secondary), weight: .semibold))
            .foregroundStyle(ink.opacity(surface.secondaryTextOpacity))
            .padding(.horizontal, 8)
            .frame(minHeight: OverlayMetrics.minimumHitTarget)
            .background(ink.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: OverlayControlMetrics.cornerRadius,
                                             style: .continuous))
            .contentShape(Rectangle())
            .help(t(.overlayBarMore))
            .accessibilityLabel(Text(t(.overlayBarMore)))
            .accessibilityValue(Text("\(count)"))
            .accessibilityFocused($accessibilityFocus, equals: .moreChips)
            .overlayFocusRing(model.focusedElement == .moreChips, style: focusRingStyle())
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: OverlayBarOverflowRectKey.self,
                        value: proxy.frame(in: .named(OverlayRowRectsKey.coordinateSpace))
                    )
                }
            )
    }

    private var barGearButton: some View {
        Image(systemName: "gearshape.fill")
            .font(.system(size: OverlayTypography.size(for: .secondary), weight: .semibold))
            .foregroundStyle(ink.opacity(surface.secondaryTextOpacity))
            .frame(width: OverlayMetrics.minimumHitTarget,
                   height: OverlayMetrics.minimumHitTarget)
            .contentShape(Rectangle())
            .help(t(.menuSettings))
            .accessibilityLabel(Text(t(.menuSettings)))
            .accessibilityFocused($accessibilityFocus, equals: .gear)
            .overlayFocusRing(model.focusedElement == .gear, style: focusRingStyle())
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: OverlayGearRectKey.self,
                        value: proxy.frame(in: .named(OverlayRowRectsKey.coordinateSpace))
                    )
                }
            )
    }

    private var barMenuButton: some View {
        Image(systemName: "ellipsis")
            .font(.system(size: OverlayTypography.size(for: .secondary), weight: .semibold))
            .foregroundStyle(ink.opacity(surface.secondaryTextOpacity))
            .frame(width: OverlayMetrics.minimumHitTarget,
                   height: OverlayMetrics.minimumHitTarget)
            .contentShape(Rectangle())
            .help(t(.overlayBarMore))
            .accessibilityLabel(Text(t(.overlayBarMore)))
            .accessibilityFocused($accessibilityFocus, equals: .overflow)
            .overlayFocusRing(model.focusedElement == .overflow, style: focusRingStyle())
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: OverlayBarMenuRectKey.self,
                        value: proxy.frame(in: .named(OverlayRowRectsKey.coordinateSpace))
                    )
                }
            )
    }

    /// 四种状态各自有独立视觉：loading 有进度、empty 有说明、ready 是列表、failure 顶部有红色横幅。
    @ViewBuilder
    private var stateContent: some View {
        let sections = model.sections
        switch model.state {
        case .loading:
            loadingState
        case .empty:
            emptyState
        case .ready:
            listView(sections)
        case .failure(let info):
            VStack(alignment: .leading, spacing: 0) {
                failureBanner(info)
                if sections.all.isEmpty {
                    emptyState
                } else {
                    listView(sections)
                }
            }
        }
    }

    private func listView(_ sections: SuggestionGrouping.Sections) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if model.isSearching {
                        section(t(.overlaySectionResults), items: sections.favorites)
                    } else {
                        section(t(.overlaySectionFinderSidebar), items: sections.finderSidebar)
                        section(t(.overlaySectionFavorites), items: sections.favorites)
                        section(t(.overlaySectionApp), items: sections.app)
                        section(t(.overlaySectionRecent), items: sections.recent)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 9)
            }
            .onChange(of: model.selectedID) { _, newValue in
                guard let newValue else { return }
                withAnimation(.easeOut(duration: 0.12)) {
                    proxy.scrollTo(newValue, anchor: .center)
                }
            }
        }
    }

    private var divider: some View {
        Rectangle().fill(Color.primary.opacity(chrome.dividerOpacity)).frame(height: 0.5)
    }

    private var header: some View {
        HStack(spacing: 7) {
            Image(systemName: "folder.fill")
                .font(.system(size: OverlayTypography.size(for: .body), weight: .semibold))
                .foregroundStyle(.secondary)
            Text(headerTitle)
                .font(.system(size: OverlayTypography.size(for: .body), weight: .semibold))
                .lineLimit(1)
            Text("\(model.visibleItems.count)")
                .font(.system(size: OverlayTypography.size(for: .secondary), design: .monospaced))
                .foregroundStyle(.tertiary)
            Spacer()
            if model.isSearching || model.inputFocused {
                HStack(spacing: 4) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: OverlayTypography.size(for: .secondary)))
                    if model.isSearching {
                        Text(model.activeQuery)
                            .font(.system(size: OverlayTypography.size(for: .secondary),
                                          design: .monospaced))
                            .lineLimit(1)
                        Button {
                            model.clearQuery()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: OverlayTypography.size(for: .secondary)))
                        }
                        .buttonStyle(.borderless)
                        .background(reportRect(OverlayClearQueryRectKey.self))
                    } else {
                        TimelineView(.periodic(from: .now, by: BarSearchFeedback.caretPeriod)) { context in
                            let elapsed = context.date.timeIntervalSince1970
                            RoundedRectangle(cornerRadius: 0.8)
                                .fill(Color.primary.opacity(0.75))
                                .frame(width: BarInputCaretModel.caretWidth, height: 11)
                                .opacity(BarSearchFeedback.caretVisible(at: elapsed) ? 1 : 0.3)
                        }
                        Text(t(.overlayBarPlaceholder))
                            .font(.system(size: OverlayTypography.size(for: .caption)))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.primary.opacity(model.inputFocused ? 0.10 : 0.07), in: Capsule())
                .overlay(
                    Capsule().strokeBorder(Color.primary.opacity(model.inputFocused ? 0.14 : 0), lineWidth: 0.5)
                )
                .foregroundStyle(.secondary)
            }
            if let kind = model.panel?.kind {
                Text(kind.displayName)
                    .font(.system(size: OverlayTypography.size(for: .secondary), weight: .semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.14), in: Capsule())
                    .foregroundStyle(Color.accentColor)
            }
            gearButton
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        // 侧栏布局没有横栏输入区：整个标题栏就是“点一下进输入态”的命中区，
        // 否则非 key 浮层在侧栏模式下没有任何办法把键盘交给自己。
        .background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: OverlayBarInputRectKey.self,
                    value: proxy.frame(in: .named(OverlayRowRectsKey.coordinateSpace)))
            }
        )
    }

    private var headerTitle: String {
        if let name = model.panel?.appName { return name }
        if model.sessionMode == .global { return model.globalAppName ?? "GoToFinder" }
        return "GoToFinder"
    }

    /// 右上角齿轮：打开设置窗口。点击命中由 AppKit 层优先识别，不会落到行上。
    private var gearButton: some View {
        Button {
            model.onOpenSettings?()
        } label: {
            Image(systemName: "gearshape")
                .font(.system(size: OverlayTypography.size(for: .secondary), weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: OverlayMetrics.minimumHitTarget,
                       height: OverlayMetrics.minimumHitTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(t(.menuSettings))
        .accessibilityLabel(Text(t(.menuSettings)))
        .background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: OverlayGearRectKey.self,
                    value: proxy.frame(in: .named(OverlayRowRectsKey.coordinateSpace))
                )
            }
        )
    }

    private var loadingState: some View {
        VStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text(t(.overlayLoading))
                .font(.system(size: OverlayTypography.size(for: .body), weight: .medium))
            Text(t(.overlayLoadingSubtitle))
                .font(.system(size: OverlayTypography.size(for: .secondary)))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(systemName: model.isSearching ? "magnifyingglass" : "folder.badge.questionmark")
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(.tertiary)
            Text(model.isSearching
                 ? L10n.format(.overlayEmptySearchFormat, model.activeQuery)
                 : t(.overlayEmptyNoApp))
                .font(.system(size: OverlayTypography.size(for: .body), weight: .medium))
                .multilineTextAlignment(.center)
            Text(model.isSearching ? t(.overlayEmptyHintSearch) : t(.overlayEmptyHintNoHistory))
                .font(.system(size: OverlayTypography.size(for: .secondary)))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if model.isSearching {
                Button(t(.overlayClearFilter)) { model.clearQuery() }
                    .buttonStyle(.borderless)
                    .font(.system(size: OverlayTypography.size(for: .secondary), weight: .semibold))
                    .background(reportRect(OverlayClearQueryRectKey.self))
            }
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func readOnlyBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "lock.fill")
                .font(.system(size: OverlayTypography.size(for: .secondary), weight: .semibold))
                .foregroundStyle(.orange)
            Text(message)
                .font(.system(size: OverlayTypography.size(for: .secondary)))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(Color.orange.opacity(0.12))
    }

    private func failureBanner(_ info: JumpFailureInfo) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: OverlayTypography.size(for: .secondary), weight: .semibold))
                .foregroundStyle(.red)
            VStack(alignment: .leading, spacing: 2) {
                Text(t(.overlayIneffective))
                    .font(.system(size: OverlayTypography.size(for: .body), weight: .semibold))
                    .foregroundStyle(.red)
                Text(info.message)
                    .font(.system(size: OverlayTypography.size(for: .secondary)))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                if let path = info.path {
                    Text(path)
                        .font(.system(size: OverlayTypography.size(for: .secondary),
                                      design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .lineLimit(2)
                        .truncationMode(.middle)
                }
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 4) {
                if OverlayStateMachine.retryPath(for: info) != nil {
                    Button(t(.overlayRetry)) { model.retry() }
                        .buttonStyle(.borderless)
                        .font(.system(size: OverlayTypography.size(for: .secondary),
                                      weight: .semibold))
                        .background(reportRect(OverlayRetryRectKey.self))
                }
                if let path = info.path {
                    Button(t(.overlayCopyPath)) { model.onCopyPath?(path) }
                        .buttonStyle(.borderless)
                        .font(.system(size: OverlayTypography.size(for: .secondary)))
                        .background(reportRect(OverlayCopyPathRectKey.self))
                }
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(Color.red.opacity(0.10),
                    in: RoundedRectangle(cornerRadius: OverlayControlMetrics.cornerRadius,
                                         style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: OverlayControlMetrics.cornerRadius, style: .continuous)
                .strokeBorder(Color.red.opacity(0.25), lineWidth: 0.5)
        )
        .padding(.horizontal, 9)
        .padding(.top, 7)
    }

    @ViewBuilder
    private func section(_ title: String, items: [FolderSuggestion]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: OverlayTypography.sectionTitleSize,
                                      weight: .medium))
                        .foregroundStyle(.secondary)
                    Rectangle()
                        .fill(Color.primary.opacity(chrome.dividerOpacity))
                        .frame(height: 0.5)
                    Text("\(items.count)")
                        .font(.system(size: OverlayTypography.size(for: .secondary),
                                      design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
                ForEach(items) { item in
                    row(item)
                        .id(item.id)
                        .background(
                            GeometryReader { proxy in
                                Color.clear.preference(
                                    key: OverlayRowRectsKey.self,
                                    value: [OverlayRowRect(
                                        id: item.id,
                                        rect: proxy.frame(in: .named(OverlayRowRectsKey.coordinateSpace))
                                    )]
                                )
                            }
                        )
                }
            }
        }
    }

    private func row(_ item: FolderSuggestion) -> some View {
        let selected = item.id == model.selectedID
        let hovered = item.id == hoveredID
        let pressed = item.id == pressedID
        let rowTokens = OverlaySidebarRowStyle.tokens(surface: surface,
                                                      isMissing: item.isMissing,
                                                      isSelected: selected)
        let text = ResultRowContent.folder(name: item.displayName,
                                           path: abbreviated(item.path),
                                           source: SuggestionRanking.source(for: item),
                                           isMissing: item.isMissing)
        let relativeText = item.isMissing ? "" : relative(item.lastVisited)
        let trailingWidth = relativeText.isEmpty ? 0
            : ResultRowLayout.monospacedWidth(relativeText,
                                              fontSize: OverlayTypography.size(for: .secondary))
        // 侧栏面板 320pt，列表左右各 9pt 内边距。
        let nameWidth = ResultRowLayout.nameWidth(rowWidth: 320 - 18, trailingWidth: trailingWidth)

        let content = HStack(spacing: ResultRowLayout.spacing) {
            folderIcon(item)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(text.name)
                        .font(.system(size: OverlayTypography.size(for: .body), weight: .semibold))
                        .lineLimit(1)
                        .foregroundStyle(ink.opacity(rowTokens.nameOpacity))
                        .frame(maxWidth: nameWidth, alignment: .leading)
                    if let stateBadge = text.badge {
                        badge(stateBadge, color: .red)
                    }
                }
                Text(item.isMissing ? t(.overlayMissingFolder) : text.path)
                    .font(.system(size: OverlayTypography.size(for: .secondary)))
                    .foregroundStyle(ink.opacity(rowTokens.pathOpacity))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 0)
            if !relativeText.isEmpty {
                Text(relativeText)
                    .font(.system(size: OverlayTypography.size(for: .secondary), design: .monospaced))
                    .foregroundStyle(ink.opacity(rowTokens.trailingOpacity))
                    .frame(minWidth: trailingWidth, alignment: .trailing)
            }
        }
        .padding(.horizontal, ResultRowLayout.horizontalPadding)
        .padding(.vertical, 4)
        .frame(minHeight: OverlayMetrics.minimumHitTarget)
        .background(
            RoundedRectangle(cornerRadius: OverlayControlMetrics.cornerRadius, style: .continuous)
                .fill(rowBackground(selected: selected, hovered: hovered, pressed: pressed))
        )
        .overlay(
            RoundedRectangle(cornerRadius: OverlayControlMetrics.cornerRadius, style: .continuous)
                .strokeBorder(selected ? Color.primary.opacity(chrome.selectionBorderOpacity)
                                       : Color.clear,
                              lineWidth: 1)
        )
        .overlay(alignment: .leading) {
            // 非 key 窗口的选择指示条用中性色，避免看起来像 key window 的强调色选中。
            if selected {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(Color.primary.opacity(0.55))
                    .frame(width: 2.5, height: 18)
                    .padding(.leading, 1)
            }
        }
        .opacity(rowTokens.rowOpacity)
        .scaleEffect(reduceMotion ? 1 : (pressed ? 0.988 : 1))
        .animation(.easeOut(duration: 0.08 * animationScale), value: selected)
        .contentShape(Rectangle())
        .onHover { hovering in hoveredID = hovering ? item.id : nil }
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.02, maximumDistance: 80)
                .updating($pressedID) { isPressed, state, _ in
                    if isPressed { state = item.id }
                }
        )
        .contextMenu {
            let context = model.barMenuContext
            let groups = OverlayContextMenu.groups(for: item, context: context)
            ForEach(Array(groups.enumerated()), id: \.offset) { index, group in
                if index > 0 { Divider() }
                ForEach(group, id: \.rawValue) { action in
                    Button(action.title(language: L10n.currentLanguage(),
                                        appName: context.appName)) {
                        perform(action, on: item)
                    }
                }
            }
        }
        .help(text.tooltip)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(text.accessibilityLabel()))
        .accessibilityValue(Text(text.accessibilityValue))
        .accessibilityAddTraits(rowTokens.announcesSelection ? [.isSelected] : [])
        // 点击不在这里绑定：非 key 的 NSPanel 里 SwiftUI 手势收不到点击，
        // 由 OverlayController 在 AppKit 层用行矩形命中后调用 `model.handleClick`。
        return content
    }

    /// 右键菜单的唯一入口：菜单项由 `OverlayContextMenu` 推导，动作全部落到真实存储/系统操作。
    private func perform(_ action: OverlayContextAction, on item: FolderSuggestion) {
        switch action {
        case .pin, .unpin:
            model.onToggleFavorite?(item)
        case .setAsDefault:
            model.onSetDefaultForApp?(item)
        case .removeFromRecent:
            model.onRemoveFromRecent?(item)
        case .copyPath:
            model.onCopyPath?(item.path)
        case .revealInFinder:
            model.onReveal?(item.path)
        case .settings:
            model.onOpenSettings?()
        }
    }

    /// 没有任何页脚内容（无状态、无选中项、也无可用快捷键）时整条隐藏，不留空条。
    private var showsFooter: Bool {
        model.status != nil || model.selectedItem != nil || model.footerShortcut.isVisible
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let status = model.status {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: statusIcon(status))
                        .foregroundStyle(Color.accentColor)
                        .font(.system(size: OverlayTypography.size(for: .secondary)))
                    Text(status)
                        .font(.system(size: OverlayTypography.size(for: .secondary)))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    if model.undo != nil {
                        Text(L10n.t(.overlayUndoAutoJump))
                            .font(.system(size: OverlayTypography.size(for: .secondary),
                                          weight: .medium))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .frame(minWidth: OverlayUndoLink.minimumHitWidth,
                                   minHeight: OverlayUndoLink.minimumHitHeight)
                            .background(
                                GeometryReader { proxy in
                                    Color.clear.preference(
                                        key: OverlayUndoRectKey.self,
                                        value: proxy.frame(in: .named(OverlayRowRectsKey.coordinateSpace))
                                    )
                                }
                            )
                            .contentShape(Rectangle())
                            .help(L10n.t(.overlayUndoAutoJump))
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
            } else if model.failure == nil, let item = model.selectedItem {
                if !item.isMissing {
                    Text(item.path)
                        .font(.system(size: OverlayTypography.size(for: .secondary),
                                      design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                shortcutKeys
            } else {
                shortcutKeys
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 视觉上只有快捷键符号；整句解释放进悬停 tooltip 与 VoiceOver label。
    /// 视觉省略不等于语义省略。
    private var shortcutKeys: some View {
        let hint = model.footerShortcut
        return HStack(spacing: 8) {
            ForEach(hint.keys, id: \.self) { key in
                Text(key)
                    .font(.system(size: OverlayTypography.size(for: .caption),
                                  weight: .medium, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(height: 14)
        .help(hint.accessibilityText)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(hint.accessibilityText))
    }

    private func statusIcon(_ status: String) -> String {
        model.statusProgress ? "arrow.right.circle.fill" : "checkmark.circle.fill"
    }

    private func rowBackground(selected: Bool, hovered: Bool, pressed: Bool) -> Color {
        if selected {
            return Color.primary.opacity(pressed ? chrome.selectionFillOpacity + 0.06
                                                : chrome.selectionFillOpacity)
        }
        if pressed { return Color.primary.opacity(0.10) }
        if hovered { return Color.primary.opacity(chrome.hoverFillOpacity) }
        return Color.clear
    }

    private func folderIcon(_ item: FolderSuggestion) -> some View {
        ZStack(alignment: .bottomTrailing) {
            AsyncFileIcon(path: item.path, size: 16, fallbackSystemName: "folder.fill", fallbackColor: .orange)
            if item.isFavorite {
                Image(systemName: "star.fill")
                    .font(.system(size: 6.5, weight: .bold))
                    .foregroundStyle(.orange)
                    .padding(1.5)
                    .background(.thinMaterial, in: Circle())
                    .offset(x: 3, y: 2)
            }
        }
        .frame(width: 18, height: 18, alignment: .center)
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: OverlayTypography.size(for: .caption), weight: .medium))
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 3))
            .foregroundStyle(color)
    }

    private func abbreviated(_ path: String) -> String {
        (path as NSString).abbreviatingWithTildeInPath
    }

    private func relative(_ date: Date?) -> String {
        guard let date else { return "" }
        return Self.relativeFormatter.localizedString(for: date, relativeTo: Date())
    }
}

/// 浮层背景。SwiftUI 的 `Material` 不响应 `.opacity`，只有 NSVisualEffectView 的
/// `alphaValue` 才能真正降低背景不透明度；内容绘制在它之上，文字/图标不会跟着变淡。
struct OverlayBackdrop: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .underWindowBackground
    var opacity: Double

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        view.alphaValue = opacity
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
        view.alphaValue = opacity
    }
}
