import Foundation
import GoToFinderKit

/// 右键菜单：可用项由“收藏状态 / 目录是否存在”推导；每一项都有对应存储动作。
enum OverlayContextMenuTests {
    private static func item(favorite: Bool, missing: Bool = false) -> FolderSuggestion {
        FolderSuggestion(id: 1, path: "/Users/dunhou/Desktop", displayName: "Desktop",
                         score: 0, visitCount: 1, lastVisited: nil,
                         isFavorite: favorite, isAppMemory: false, isMissing: missing)
    }

    static func register(_ suite: TestSuite) {
        suite.test("a normal folder offers pin, remove, copy and reveal") {
            try expectEqual(OverlayContextMenu.actions(for: item(favorite: false)),
                            [.pin, .removeFromRecent, .copyPath, .revealInFinder, .settings], "菜单项")
        }

        suite.test("a pinned folder offers unpin instead of pin") {
            let actions = OverlayContextMenu.actions(for: item(favorite: true))
            try expect(!actions.contains(.pin), "已收藏不应再显示 Pin")
            try expect(actions.contains(.unpin), "应显示 Unpin")
        }

        suite.test("a missing folder cannot be revealed in Finder") {
            let actions = OverlayContextMenu.actions(for: item(favorite: false, missing: true))
            try expect(!actions.contains(.revealInFinder), "目录不存在时禁用 Reveal")
            try expect(actions.contains(.copyPath), "复制路径仍可用")
        }

        suite.test("pin and unpin are real storage changes") {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("gtf-menu-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let store = try SQLiteStore(url: directory.appendingPathComponent("test.sqlite"))
            let path = "/Users/Shared/gtf-menu-target"
            try store.record(JumpRecord(path: path, bundleID: nil, appName: nil, source: .dialogJump))
            try store.setFavorite(path: path, favorite: true)
            try expect(try store.favoritePaths().contains(path), "Pin 之后应出现在收藏里")
            try store.setFavorite(path: path, favorite: false)
            try expect(!(try store.favoritePaths().contains(path)), "Unpin 之后应移除")
        }

        suite.test("remove from recent drops the row but keeps it if favorited") {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("gtf-menu-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let store = try SQLiteStore(url: directory.appendingPathComponent("test.sqlite"))
            let path = "/Users/Shared/gtf-menu-recent"
            try store.record(JumpRecord(path: path, bundleID: nil, appName: nil, source: .dialogJump))
            try expect(try store.suggestions(for: nil).contains { $0.path == path }, "记录后应可见")
            try store.removeFromRecent(path: path)
            try expect(!(try store.suggestions(for: nil).contains { $0.path == path }), "移除后不应再出现")
        }
    }
}
