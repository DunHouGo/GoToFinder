import SwiftUI
import AppKit
import GoToFinderKit

/// 二次弹出行矩形：坐标空间“左上原点、y 向下”，与 OverlayView 的行上报一致。
struct ExpansionRowRect: Equatable {
    let index: Int
    let rect: CGRect
}

struct ExpansionRowRectsKey: PreferenceKey {
    static let coordinateSpace = "expansion-rows"
    static let defaultValue: [ExpansionRowRect] = []
    static func reduce(value: inout [ExpansionRowRect], nextValue: () -> [ExpansionRowRect]) {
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
        onRowHover?(rects.firstIndex(where: { $0.contains(point) }))
    }

    override func mouseExited(with event: NSEvent) {
        onRowHover?(nil)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let rects = rowRectsProvider?() ?? []
        if let index = rects.firstIndex(where: { $0.contains(point) }) {
            onRowClick?(index)
        }
    }

    override func resetCursorRects() {
        (rowRectsProvider?() ?? []).forEach { addCursorRect($0, cursor: .pointingHand) }
    }
}

/// 查询非空时从横栏展开的结果面板：Folders / Files 两组，数量为 0 的组不占位。
struct BarExpansionView: View {
    @ObservedObject var model: OverlayModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(panelSurface)
        .overlay(
            RoundedRectangle(cornerRadius: BarOverlayVisualStyle.panelCornerRadius)
                .strokeBorder(Color.white.opacity(BarOverlayVisualStyle.panelBorderOpacity),
                              lineWidth: 0.5)
        )
        .clipShape(RoundedRectangle(cornerRadius: BarOverlayVisualStyle.panelCornerRadius,
                                    style: .continuous))
    }

    /// 参考图的深色卡片：模糊 + 近黑底 + 一层很轻的白，比横栏略亮一级。
    private var panelSurface: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            Rectangle().fill(Color.black.opacity(0.52))
            Rectangle().fill(Color.white.opacity(BarOverlayVisualStyle.panelFillWhite))
        }
    }

    @ViewBuilder
    private var content: some View {
        let sections = model.expansionSections
        if sections.isEmpty {
            emptyState
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(sections.enumerated()), id: \.offset) { _, section in
                        sectionHeader(section.kind)
                        ForEach(Array(rowsWithIndex(of: section).enumerated()),
                                id: \.element.row.path) { _, entry in
                            row(entry.row, index: entry.index)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private var emptyState: some View {
        let kind = BarSearchFeedback.emptyKind(query: model.query,
                                               hasItems: false,
                                               isLoading: model.isLoading)
        return HStack(spacing: 8) {
            Image(systemName: kind == .loading ? "hourglass" : "magnifyingglass")
                .foregroundStyle(Color.white.opacity(BarOverlayVisualStyle.secondaryTextOpacity))
            Text(kind == .loading ? L10n.t(.overlayResultsLoading) : L10n.t(.overlayResultsNoMatch))
                .font(.system(size: 12))
                .foregroundStyle(Color.white.opacity(BarOverlayVisualStyle.secondaryTextOpacity))
            Spacer()
        }
        .padding(.horizontal, BarOverlayVisualStyle.rowHorizontalPadding)
        .padding(.vertical, 18)
    }

    /// 段标题是句式大小写的小字，不再全大写、也不再强调色。
    private func sectionHeader(_ kind: BarExpansionSectionKind) -> some View {
        HStack(spacing: 0) {
            Text(BarOverlayVisualStyle.sectionTitle(kind, language: L10n.currentLanguage()))
                .font(.system(size: BarOverlayVisualStyle.sectionHeaderFontSize))
                .foregroundStyle(Color.white.opacity(BarOverlayVisualStyle.secondaryTextOpacity))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, BarOverlayVisualStyle.rowHorizontalPadding)
        .padding(.top, BarOverlayVisualStyle.sectionHeaderTopPadding)
        .padding(.bottom, BarOverlayVisualStyle.sectionHeaderBottomPadding)
    }

    private struct IndexedRow {
        let index: Int
        let row: BarResultRow
    }

    private func rowsWithIndex(of section: BarExpansionSection) -> [IndexedRow] {
        var base = 0
        for s in model.expansionSections {
            if s == section { break }
            base += s.rows.count
        }
        return section.rows.enumerated().map { IndexedRow(index: base + $0.offset, row: $0.element) }
    }

    private func row(_ row: BarResultRow, index: Int) -> some View {
        let emphasis = BarSearchFeedback.rowEmphasis(selected: model.expansionIndex == index,
                                                     hovered: model.hoveredExpansionIndex == index)
        return HStack(spacing: 8) {
            Image(systemName: row.icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(row.kind == .folder
                                 ? Color(red: 0.96, green: 0.74, blue: 0.30)
                                 : Color.white.opacity(BarOverlayVisualStyle.secondaryTextOpacity))
                .frame(width: BarOverlayVisualStyle.rowIconColumnWidth)
            highlighted(row.name)
                .font(.system(size: BarOverlayVisualStyle.rowNameFontSize,
                              weight: row.kind == .folder ? .medium : .regular))
                .foregroundStyle(Color.white.opacity(row.kind == .folder ? 0.92 : 0.78))
                .lineLimit(1)
            Spacer(minLength: 8)
            trailingMetadata(row)
        }
        .padding(.horizontal, BarOverlayVisualStyle.rowHorizontalPadding)
        .frame(height: BarExpansionLayout.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.white.opacity(BarOverlayVisualStyle.rowFillOpacity(emphasis)))
                .padding(.horizontal, 6)
        )
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.white.opacity(BarOverlayVisualStyle.rowDividerOpacity))
                .frame(height: 0.5)
                .padding(.leading, 40)
        }
        .contentShape(Rectangle())
        .background(
            GeometryReader { proxy in
                Color.clear.preference(key: ExpansionRowRectsKey.self,
                                       value: [ExpansionRowRect(index: index,
                                                                rect: proxy.frame(in: .named(ExpansionRowRectsKey.coordinateSpace)))])
            }
        )
        .onPreferenceChange(ExpansionRowRectsKey.self) { rects in
            var frames = Array(repeating: CGRect.zero, count: max(1, model.expansionRows.count))
            for item in rects where item.index < frames.count { frames[item.index] = item.rect }
            model.expansionRowFrames = frames
        }
        .onTapGesture {
            model.expansionIndex = index
            activate(row)
        }
    }

    @ViewBuilder
    private func trailingMetadata(_ row: BarResultRow) -> some View {
        switch row {
        case .folder(let item):
            Text(pathTail(item.path))
                .font(.system(size: BarOverlayVisualStyle.rowPathFontSize))
                .foregroundStyle(Color.white.opacity(BarOverlayVisualStyle.tertiaryTextOpacity))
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
            .foregroundStyle(Color.white.opacity(BarOverlayVisualStyle.tertiaryTextOpacity))
        }
    }

    private func pathTail(_ path: String) -> String {
        let parts = path.split(separator: "/").map(String.init)
        return parts.suffix(2).joined(separator: "/")
    }

    /// 只强调匹配片段，不整行高亮；深色卡片上改用暖黄，和文件夹图标同一色系。
    private func highlighted(_ name: String) -> Text {
        let highlight = BarSearchFeedback.highlight(name: name, query: model.query)
        guard let match = highlight.ranges.first,
              let range = Range(match, in: name) else { return Text(name) }
        return Text(String(name[..<range.lowerBound]))
            + Text(String(name[range])).bold()
                .foregroundColor(Color(red: 0.98, green: 0.79, blue: 0.38))
            + Text(String(name[range.upperBound...]))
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
