import CoreGraphics
import GoToFinderKit

/// 横栏与展开面板是同一组浮层：展开窗在前、横栏居中、面板在后；
/// 三者几何上不允许相交。先锁住这套规则，再改 z 序接线。
enum OverlayWindowStackTests {
    static func register(_ suite: TestSuite) {
        suite.test("stack requires expansion above bar above panel") {
            try expect(OverlayWindowStack.isStacked(expansion: 2, bar: 4, panel: 7,
                                                    expansionVisible: true),
                       "展开 2 < 横栏 4 < 面板 7 才是正确顺序")
            try expect(!OverlayWindowStack.isStacked(expansion: 5, bar: 4, panel: 7,
                                                     expansionVisible: true),
                       "展开窗排在横栏后面时必须重排")
            try expect(!OverlayWindowStack.isStacked(expansion: 2, bar: 8, panel: 7,
                                                     expansionVisible: true),
                       "横栏排在面板后面时必须重排")
        }

        suite.test("without expansion only bar above panel matters") {
            try expect(OverlayWindowStack.isStacked(expansion: nil, bar: 3, panel: 9,
                                                    expansionVisible: false),
                       "没展开时只要横栏在面板前")
            try expect(!OverlayWindowStack.isStacked(expansion: nil, bar: 10, panel: 9,
                                                     expansionVisible: false),
                       "横栏掉到面板后就要重排")
            try expect(!OverlayWindowStack.isStacked(expansion: nil, bar: nil, panel: 9,
                                                     expansionVisible: false),
                       "快照里找不到横栏时按未就位处理")
        }

        suite.test("visible expansion missing from snapshot counts as not stacked") {
            try expect(!OverlayWindowStack.isStacked(expansion: nil, bar: 3, panel: 9,
                                                     expansionVisible: true),
                       "展开窗可见但快照里拿不到时不能假设它已在最前")
        }

        suite.test("expanded panel never intersects the bar at any gap") {
            let bar = CGRect(x: 100, y: 800, width: 320, height: 44)
            let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
            for gap in [CGFloat(0), 8] {
                let below = BarExpansionLayout.layout(barFrame: bar, screenFrame: screen,
                                                     panelFrame: CGRect(x: 160, y: 860,
                                                                        width: 700, height: 120),
                                                     gap: gap, rowCount: 4)
                try expect(!OverlayWindowStack.framesIntersect(below.frame, bar),
                           "gap=\(gap) 展开窗与横栏不得相交")
                let above = BarExpansionLayout.layout(barFrame: bar, screenFrame: screen,
                                                      panelFrame: CGRect(x: 160, y: 300,
                                                                         width: 700, height: 200),
                                                      gap: gap, rowCount: 4)
                try expect(!OverlayWindowStack.framesIntersect(above.frame, bar),
                           "gap=\(gap) 面板在上方时展开窗也不得压住横栏")
            }
        }

        suite.test("expansion follows the panel without crossing it") {
            let bar = CGRect(x: 100, y: 400, width: 320, height: 44)
            let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
            let panelBelow = CGRect(x: 160, y: 600, width: 700, height: 120)
            let panelAbove = CGRect(x: 160, y: 100, width: 700, height: 120)
            let fromBelow = BarExpansionLayout.layout(barFrame: bar, screenFrame: screen,
                                                      panelFrame: panelBelow, gap: 8, rowCount: 4)
            let fromAbove = BarExpansionLayout.layout(barFrame: bar, screenFrame: screen,
                                                      panelFrame: panelAbove, gap: 8, rowCount: 4)
            try expect(!OverlayWindowStack.framesIntersect(fromBelow.frame, panelBelow),
                       "面板下移后展开窗仍不能压住面板")
            try expect(!OverlayWindowStack.framesIntersect(fromAbove.frame, panelAbove),
                       "面板上移后展开窗仍不能压住面板")
            try expect(abs(fromBelow.frame.maxY - (bar.minY - 8)) < 0.5,
                       "面板在下方时展开窗紧贴横栏上缘，留出 overlayBarGap")
            try expect(abs(fromAbove.frame.minY - (bar.maxY + 8)) < 0.5,
                       "面板在上方时展开窗紧贴横栏下缘，留出 overlayBarGap")
        }
    }
}
