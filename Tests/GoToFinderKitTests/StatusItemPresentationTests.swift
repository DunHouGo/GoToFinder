import Foundation
import GoToFinderKit

/// 菜单栏图标呈现：SF Symbol 失效时必须回退到 AppIcon 或文字，且永远不会出现“宽度 0 的空白项”。
enum StatusItemPresentationTests {
    static func register(_ suite: TestSuite) {
        suite.test("the menu bar prefers the system symbol") {
            let presentation = StatusItemPresentationPolicy.decide(
                symbolName: "folder.badge.gearshape",
                symbolAvailable: true,
                appGlyphAvailable: true,
                appIconAvailable: true)
            try expectEqual(presentation.icon, .symbol(name: "folder.badge.gearshape"),
                            "SF Symbol 按 Apple 度量设计，优先直接使用")
            try expectEqual(presentation.isTemplate, true, "菜单栏图标仍必须是 template")
        }

        suite.test("the app glyph is the first fallback when the symbol is unavailable") {
            let presentation = StatusItemPresentationPolicy.decide(
                symbolName: "no.such.symbol",
                symbolAvailable: false,
                appGlyphAvailable: true,
                appIconAvailable: true)
            try expectEqual(presentation.icon, .appGlyph, "符号取不到时用与应用图标同款的字形")
            try expectEqual(presentation.isTemplate, true, "菜单栏图标仍必须是 template")
        }

        suite.test("invalid symbol falls back to the app icon") {
            let presentation = StatusItemPresentationPolicy.decide(
                symbolName: "no.such.symbol",
                symbolAvailable: false,
                appGlyphAvailable: false,
                appIconAvailable: true)
            try expectEqual(presentation.icon, .appIcon, "icon")
            try expectEqual(presentation.title, "", "title")
        }

        suite.test("when neither symbol nor app icon is available fall back to text") {
            let presentation = StatusItemPresentationPolicy.decide(
                symbolName: "no.such.symbol",
                symbolAvailable: false,
                appGlyphAvailable: false,
                appIconAvailable: false)
            try expectEqual(presentation.icon, .text("GF"), "icon")
            try expectEqual(presentation.title, "GF", "title")
        }

        suite.test("a resolved symbol is used and every presentation asks for template rendering") {
            let presentation = StatusItemPresentationPolicy.decide(
                symbolName: "folder",
                symbolAvailable: true,
                appGlyphAvailable: false,
                appIconAvailable: true)
            try expectEqual(presentation.icon, .symbol(name: "folder"), "icon")
            try expectEqual(presentation.isTemplate, true, "template")
        }

        suite.test("an empty title without an image is not visible") {
            try expectEqual(StatusItemPresentationPolicy.isVisible(hasImage: false, title: "", width: 30),
                            false, "empty title and no image")
        }

        suite.test("zero width is not visible even with an image") {
            try expectEqual(StatusItemPresentationPolicy.isVisible(hasImage: true, title: "", width: 0),
                            false, "zero width")
        }

        suite.test("an image or a non-empty title makes the item visible") {
            try expectEqual(StatusItemPresentationPolicy.isVisible(hasImage: true, title: "", width: 30),
                            true, "image")
            try expectEqual(StatusItemPresentationPolicy.isVisible(hasImage: false, title: "GF", width: 30),
                            true, "title")
        }

        // Hidden Bar / Bartender 这类菜单栏管理工具折叠时，会把状态项窗口移到屏幕左侧之外
        // （实测 Hidden Bar 折叠后 GoToFinder 的 Item-0 在 x=-4417），图标仍存在但看不见。
        suite.test("an item parked outside the screen by a menu bar manager is not visible") {
            try expectEqual(StatusItemPresentationPolicy.isOnScreen(
                frameX: -4417, frameWidth: 34, screenMinX: 0, screenMaxX: 1470),
                false, "parked off-screen to the left")
            try expectEqual(StatusItemPresentationPolicy.isOnScreen(
                frameX: 1200, frameWidth: 34, screenMinX: 0, screenMaxX: 1470),
                true, "inside the menu bar")
            try expectEqual(StatusItemPresentationPolicy.isOnScreen(
                frameX: 1470, frameWidth: 34, screenMinX: 0, screenMaxX: 1470),
                false, "past the right edge")
        }
    }
}
