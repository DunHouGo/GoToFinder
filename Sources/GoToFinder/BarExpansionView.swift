import SwiftUI
import AppKit
import GoToFinderKit

/// 二次弹出行矩形：坐标空间“左上原点、y 向下”，与 OverlayView 的行上报一致。
struct ExpansionRowRectsKey: PreferenceKey {
    static let coordinateSpace = "expansion-rows"
    static let defaultValue: [BarExpansionRowRect] = []
    static func reduce(value: inout [BarExpansionRowRect], nextValue: () -> [BarExpansionRowRect]) {
        value.append(contentsOf: nextValue())
    }
}

@MainActor
final class ExpansionClickHostView: NSView {
    var onRowClick: ((Int) -> Void)?
    /// 非 key 窗口也要有 hover：用 AppKit 跟踪区驱动，SwiftUI 的 onHover 在非 key 窗口不触发。
    var onRowHover: ((Int?) -> Void)?
    var rowRectsProvider: (() -> [CGRect])?

    override var isFlipped: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways],
                                       owner: self, userInfo: nil))
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let rects = rowRectsProvider?() ?? []
        onRowHover?(BarExpansionHitRects.hitIndex(at: point, frames: rects))
    }

    override func mouseExited(with event: NSEvent) {
        onRowHover?(nil)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let rects = rowRectsProvider?() ?? []
        if let index = BarExpansionHitRects.hitIndex(at: point, frames: rects) {
            onRowClick?(index)
        }
    }

    override func resetCursorRects() {
        (rowRectsProvider?() ?? []).filter { !$0.isEmpty }.forEach { addCursorRect($0, cursor: .pointingHand) }
    }
}

/// 查询非空时从横栏展开的结果面板：Folders / Files 两组，数量为 0 的组不占位。
struct BarExpansionView: View {
    @ObservedObject var model: OverlayModel
    @AccessibilityFocusState private var accessibilityFocus: OverlayFocusElement?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var surface: OverlaySurfaceTokens {
        OverlaySurfaceStyle.tokens(tone: colorScheme == .dark ? .dark : .light,
                                   increaseContrast: colorSchemeContrast == .increased,
                                   surfaceOpacity: surfaceOpacity)
    }

    /// 横栏与展开面板同源取值：都从 model 的同一份不透明度、按同一套下限夹紧。
    private var surfaceOpacity: Double {
        OverlaySurfaceOpacity.clamped(model.surfaceOpacity,
                                      tone: colorScheme == .dark ? .dark : .light,
                                      increaseContrast: colorSchemeContrast == .increased)
    }

    private var chrome: OverlayChromeTokens {
        OverlayWindowChrome.tokens(isKey: false,
                                   increaseContrast: colorSchemeContrast == .increased)
    }

    private var ink: Color { surface.ink == .light ? .white : .black }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(panelSurface)
        .overlay(
            RoundedRectangle(cornerRadius: BarOverlayVisualStyle.panelCornerRadius)
                .strokeBorder(ink.opacity(surface.borderOpacity), lineWidth: 0.5)
        )
        .clipShape(RoundedRectangle(cornerRadius: BarOverlayVisualStyle.panelCornerRadius,
                                    style: .continuous))
        .coordinateSpace(name: ExpansionRowRectsKey.coordinateSpace)
        .onPreferenceChange(ExpansionRowRectsKey.self) { rects in
            model.expansionRowFrames = BarExpansionHitRects.frames(
                from: rects, rowCount: model.expansionRows.count)
        }
        .onChange(of: model.focusedElement) { _, focus in
            accessibilityFocus = focus
        }
    }

    /// 深色外观：模糊 + 近黑底 + 轻白；浅色外观翻成浅色玻璃，比横栏略亮一级。
    private var panelSurface: some View {
        ZStack {
            OverlayBackdrop(opacity: surfaceOpacity)
            Rectangle().fill(Color.black.opacity(surface.scrimBlack * surfaceOpacity))
            Rectangle().fill(Color.white.opacity(surface.fillWhite * surfaceOpacity))
        }
    }

    @ViewBuilder
    private var content: some View {
        let sections = model.expansionSections
        if sections.isEmpty {
            emptyState
        } else {
            let sectionBases = Self.sectionBaseIndices(sections)
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(sections.enumerated()), id: \.offset) { sectionOffset, section in
                            let base = sectionBases[sectionOffset]
                            sectionHeader(section.kind)
                            ForEach(Array(section.rows.enumerated()),
                                    id: \.element.path) { rowOffset, item in
                                let index = base + rowOffset
                                row(item, index: index)
                                    .id(index)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .onChange(of: model.expansionIndex) { _, newIndex in
                    guard model.expansionRows.indices.contains(newIndex) else { return }
                    if reduceMotion {
                        proxy.scrollTo(newIndex, anchor: .center)
                    } else {
                        withAnimation(.easeOut(duration: 0.12)) {
                            proxy.scrollTo(newIndex, anchor: .center)
                        }
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        let kind = BarSearchFeedback.emptyKind(query: model.activeQuery,
                                               hasItems: false,
                                               isLoading: model.isLoading)
        return HStack(spacing: 8) {
            Image(systemName: kind == .loading ? "hourglass" : "magnifyingglass")
                .foregroundStyle(ink.opacity(surface.secondaryTextOpacity))
            Text(kind == .loading ? L10n.t(.overlayResultsLoading) : L10n.t(.overlayResultsNoMatch))
                .font(.system(size: OverlayTypography.size(for: .body)))
                .foregroundStyle(ink.opacity(surface.secondaryTextOpacity))
            Spacer()
        }
        .padding(.horizontal, BarOverlayVisualStyle.rowHorizontalPadding)
        .padding(.vertical, 18)
    }

    /// 段标题是句式大小写的小字，不再全大写、也不再强调色。
    private func sectionHeader(_ kind: BarExpansionSectionKind) -> some View {
        HStack(spacing: 0) {
            Text(BarOverlayVisualStyle.sectionTitle(kind, language: L10n.currentLanguage()))
                .font(.system(size: OverlayTypography.sectionTitleSize, weight: .medium))
                .foregroundStyle(ink.opacity(surface.secondaryTextOpacity))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, BarOverlayVisualStyle.rowHorizontalPadding)
        .padding(.top, BarOverlayVisualStyle.sectionHeaderTopPadding)
        .padding(.bottom, BarOverlayVisualStyle.sectionHeaderBottomPadding)
    }

    private static func sectionBaseIndices(_ sections: [BarExpansionSection]) -> [Int] {
        var base = 0
        var bases: [Int] = []
        bases.reserveCapacity(sections.count)
        for section in sections {
            bases.append(base)
            base += section.rows.count
        }
        return bases
    }

    private func row(_ row: BarResultRow, index: Int) -> some View {
        let emphasis = BarSearchFeedback.rowEmphasis(selected: model.expansionIndex == index,
                                                     hovered: model.hoveredExpansionIndex == index)
        return HStack(spacing: 8) {
            Image(systemName: row.icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(row.kind == .folder
                                 ? color(BarOverlayVisualStyle.folderIconColor(ink: surface.ink))
                                 : ink.opacity(surface.secondaryTextOpacity))
                .frame(width: BarOverlayVisualStyle.rowIconColumnWidth)
            highlighted(row.name)
                .font(.system(size: BarOverlayVisualStyle.rowNameFontSize,
                              weight: row.kind == .folder ? .medium : .regular))
                .foregroundStyle(ink.opacity(row.kind == .folder
                                             ? surface.primaryTextOpacity
                                             : surface.secondaryTextOpacity))
                .lineLimit(1)
            Spacer(minLength: 8)
            trailingMetadata(row)
        }
        .padding(.horizontal, BarOverlayVisualStyle.rowHorizontalPadding)
        .frame(height: BarExpansionLayout.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: OverlayControlMetrics.cornerRadius, style: .continuous)
                .fill(ink.opacity(BarOverlayVisualStyle.rowFillOpacity(emphasis)))
                .padding(.horizontal, 6)
        )
        .overlay {
            if emphasis == .selected {
                RoundedRectangle(cornerRadius: OverlayControlMetrics.cornerRadius,
                                 style: .continuous)
                    .strokeBorder(ink.opacity(BarRowSelectionStyle.selectedBorderOpacity),
                                  lineWidth: BarRowSelectionStyle.borderWidth)
                    .padding(.horizontal, 6)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .leading) {
            if emphasis == .selected {
                Capsule()
                    .fill(ink.opacity(BarRowSelectionStyle.indicatorOpacity))
                    .frame(width: BarRowSelectionStyle.indicatorWidth,
                           height: BarRowSelectionStyle.indicatorHeight)
                    .padding(.leading, 8)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(ink.opacity(chrome.dividerOpacity))
                .frame(height: 0.5)
                .padding(.leading, 40)
        }
        .contentShape(Rectangle())
        .background(
            GeometryReader { proxy in
                Color.clear.preference(key: ExpansionRowRectsKey.self,
                                       value: [BarExpansionRowRect(
                                           index: index,
                                           rect: proxy.frame(in: .named(ExpansionRowRectsKey.coordinateSpace)))])
            }
        )
        .onTapGesture {
            model.expansionIndex = index
            model.focusedElement = .expansionRow(index)
            activate(row)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(row.name))
        .accessibilityValue(Text(accessibilityValue(for: row)))
        .accessibilityAddTraits(emphasis == .selected ? [.isSelected] : [])
        .accessibilityFocused($accessibilityFocus, equals: .expansionRow(index))
        .overlay {
            if model.focusedElement == .expansionRow(index) {
                RoundedRectangle(cornerRadius: OverlayControlMetrics.cornerRadius,
                                 style: .continuous)
                    .strokeBorder(ink.opacity(OverlayFocusRing.strokeOpacity(
                        increaseContrast: colorSchemeContrast == .increased)),
                                  lineWidth: OverlayFocusRing.lineWidth)
                    .padding(.horizontal, 6)
                    .allowsHitTesting(false)
            }
        }
    }

    private func accessibilityValue(for row: BarResultRow) -> String {
        switch row {
        case .folder(let item): return pathTail(item.path)
        case .file(let item): return item.sizeText ?? ""
        }
    }

    @ViewBuilder
    private func trailingMetadata(_ row: BarResultRow) -> some View {
        switch row {
        case .folder(let item):
            Text(pathTail(item.path))
                .font(.system(size: BarOverlayVisualStyle.rowPathFontSize))
                .foregroundStyle(ink.opacity(surface.tertiaryTextOpacity))
                .lineLimit(1)
                .truncationMode(.middle)
        case .file(let item):
            HStack(spacing: 8) {
                if let size = item.sizeText {
                    Text(size).font(.system(size: BarOverlayVisualStyle.rowPathFontSize))
                        .monospacedDigit()
                }
                if let time = item.timeText(now: Date()) {
                    Text(time).font(.system(size: BarOverlayVisualStyle.rowPathFontSize))
                }
            }
            .foregroundStyle(ink.opacity(surface.tertiaryTextOpacity))
        }
    }

    private func pathTail(_ path: String) -> String {
        let parts = path.split(separator: "/").map(String.init)
        return parts.suffix(2).joined(separator: "/")
    }

    /// 只强调匹配片段，不整行高亮；深色卡片上改用暖黄，和文件夹图标同一色系。
    private func highlighted(_ name: String) -> Text {
        let highlight = BarSearchFeedback.highlight(name: name, query: model.activeQuery)
        guard let match = highlight.ranges.first,
              let range = Range(match, in: name) else { return Text(name) }
        return Text(String(name[..<range.lowerBound]))
            + Text(String(name[range])).bold()
                .foregroundColor(color(BarOverlayVisualStyle.highlightColor(ink: surface.ink)))
            + Text(String(name[range.upperBound...]))
    }

    private func color(_ rgb: OverlayRGB) -> Color {
        Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }

    private func activate(_ row: BarResultRow) {
        switch row {
        case .folder(let item):
            model.onJump?(item)
        case .file(let item):
            model.onOpenFile?(item)
        }
    }
}
