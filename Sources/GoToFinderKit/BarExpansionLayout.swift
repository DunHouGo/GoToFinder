import Foundation
import CoreGraphics

public enum BarExpansionDirection: Equatable, Sendable {
    case above
    case below
}

public struct BarExpansionLayoutResult: Equatable, Sendable {
    public let direction: BarExpansionDirection
    public let frame: CGRect
    public let visibleRows: Int

    public init(direction: BarExpansionDirection, frame: CGRect, visibleRows: Int) {
        self.direction = direction
        self.frame = frame
        self.visibleRows = visibleRows
    }
}

/// 二次弹出结果面板的几何：横栏有查询时在面板反方向展开，始终夹在屏幕与面板之间，
/// 高度按行数在 200–280pt 内取值；空间不足时收窄而不是覆盖面板。
public enum BarExpansionLayout {
    public static let minHeight: CGFloat = 200
    public static let maxHeight: CGFloat = 280
    public static let headerHeight: CGFloat = 30
    public static let rowHeight: CGFloat = 36
    public static let cornerRadius: CGFloat = 10

    /// 把 AX 全局坐标（原点在主屏左上角，y 向下）换算成指定屏幕内的局部左上坐标，
    /// 避免多显示器纵向错位时 `panelTL.y` 偏移 `screen.frame.maxY - mainScreenHeight`。
    public static func panelLocalFrame(axFrame: CGRect,
                                       screenFrame: CGRect,
                                       mainScreenHeight: CGFloat) -> CGRect {
        let cocoa = OverlayPlacement.cocoaFrame(fromAX: axFrame, mainScreenHeight: mainScreenHeight)
        return CGRect(x: cocoa.minX - screenFrame.minX,
                      y: screenFrame.maxY - cocoa.maxY,
                      width: cocoa.width,
                      height: cocoa.height)
    }

    public static func layout(barFrame: CGRect,
                              screenFrame: CGRect,
                              panelFrame: CGRect?,
                              gap: CGFloat,
                              rowCount: Int,
                              sectionCount: Int = 1) -> BarExpansionLayoutResult {
        let headers = CGFloat(max(sectionCount, 1))
        let desired = min(maxHeight, max(minHeight,
                                        headers * headerHeight + CGFloat(max(rowCount, 0)) * rowHeight))

        let panelBelow = panelFrame.map { $0.minY >= barFrame.maxY } ?? false
        let panelAbove = panelFrame.map { $0.maxY <= barFrame.minY } ?? false

        let belowLimit = panelBelow ? panelFrame!.minY : screenFrame.maxY
        let aboveLimit = panelAbove ? panelFrame!.maxY : screenFrame.minY
        let belowSpace = max(0, belowLimit - barFrame.maxY - gap)
        let aboveSpace = max(0, barFrame.minY - aboveLimit - gap)

        let direction: BarExpansionDirection
        let available: CGFloat
        if panelBelow {
            direction = aboveSpace >= desired ? .above : (belowSpace >= desired ? .below : .above)
            available = aboveSpace >= desired ? aboveSpace : max(aboveSpace, belowSpace)
        } else if panelAbove {
            direction = belowSpace >= desired ? .below : (aboveSpace >= desired ? .above : .below)
            available = belowSpace >= desired ? belowSpace : max(aboveSpace, belowSpace)
        } else if belowSpace >= desired {
            direction = .below
            available = belowSpace
        } else if aboveSpace >= desired {
            direction = .above
            available = aboveSpace
        } else {
            direction = belowSpace >= aboveSpace ? .below : .above
            available = max(belowSpace, aboveSpace)
        }

        let height = min(desired, available)
        let originY = direction == .below ? barFrame.maxY + gap : barFrame.minY - gap - height
        let frame = CGRect(x: barFrame.minX, y: originY, width: barFrame.width, height: height)
        let fitted = frame.intersection(screenFrame).isNull ? frame : frame.intersection(screenFrame)
        let rows = height > 0
            ? max(1, Int(floor((height - headers * headerHeight) / rowHeight)))
            : 0
        return BarExpansionLayoutResult(direction: direction, frame: fitted, visibleRows: rows)
    }
}

/// 二次面板单行上报的矩形（相对二次面板根容器，左上原点）。
public struct BarExpansionRowRect: Equatable, Sendable {
    public let index: Int
    public let rect: CGRect

    public init(index: Int, rect: CGRect) {
        self.index = index
        self.rect = rect
    }
}

/// 聚合所有展开行矩形并按坐标命中对应索引；必须由根容器一次收集，避免单行覆盖兄弟行。
public enum BarExpansionHitRects {
    public static func frames(from reported: [BarExpansionRowRect], rowCount: Int) -> [CGRect] {
        guard rowCount > 0 else { return [] }
        var frames = Array(repeating: CGRect.zero, count: rowCount)
        for item in reported where item.index >= 0 && item.index < rowCount {
            frames[item.index] = item.rect
        }
        return frames
    }

    public static func hitIndex(at point: CGPoint, frames: [CGRect]) -> Int? {
        frames.firstIndex { !$0.isEmpty && $0.contains(point) }
    }
}
