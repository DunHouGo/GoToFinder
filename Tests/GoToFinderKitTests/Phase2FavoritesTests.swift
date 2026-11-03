import Foundation
import GoToFinderKit

enum OverlayFavoriteKeyTests {
    static func register(_ suite: TestSuite) {
        suite.test("ctrl+1..9 map to favorites in order") {
            // macOS 虚拟键码：1..9 不是连续的。
            let codes: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
            for (offset, code) in codes.enumerated() {
                try expectEqual(OverlayKeyCommand.map(keyCode: code, modifiers: [.control]),
                                .favorite(offset + 1), "ctrl+\(offset + 1)")
            }
        }

        suite.test("ctrl+option+F jumps to the Finder directory") {
            try expectEqual(OverlayKeyCommand.map(keyCode: 3, modifiers: [.control, .option]),
                            .jumpFinder)
        }

        suite.test("plain digits stay text input") {
            try expectNil(OverlayKeyCommand.map(keyCode: 18), "plain 1 must not be a favorite")
            try expectNil(OverlayKeyCommand.map(keyCode: 18, modifiers: [.shift]),
                          "shift+1 must stay text")
        }

        suite.test("ctrl+arrow keeps its navigation mapping") {
            try expectEqual(OverlayKeyCommand.map(keyCode: 126, modifiers: [.control]), .moveUp)
            try expectEqual(OverlayKeyCommand.map(keyCode: 125, modifiers: [.control]), .moveDown)
        }
    }
}

enum FavoriteStoreTests {
    static func register(_ suite: TestSuite) {
        suite.test("reorder favorites persists the drag order") {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("gtf-fav-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let store = try SQLiteStore(url: directory.appendingPathComponent("test.sqlite"))
            let a = "/Users/Shared/gtf-order-a"
            let b = "/Users/Shared/gtf-order-b"
            let c = "/Users/Shared/gtf-order-c"
            for path in [a, b, c] {
                try store.setFavorite(path: path, favorite: true)
            }
            try expectEqual(try store.favoritePaths(), [a, b, c], "insert order")
            try store.reorderFavorites(paths: [c, a, b])
            try expectEqual(try store.favoritePaths(), [c, a, b], "drag order persisted")
        }

        suite.test("favorite rows flag paths that no longer exist") {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("gtf-fav-missing-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let store = try SQLiteStore(url: directory.appendingPathComponent("test.sqlite"))
            let live = directory.path
            let gone = directory.path + "-gone"
            try store.setFavorite(path: live, favorite: true)
            try store.setFavorite(path: gone, favorite: true)
            let rows = try store.favoriteRows()
            try expectEqual(rows.count, 2, "two favorites")
            let liveRow = rows.first { $0.path == live }
            let goneRow = rows.first { $0.path == gone }
            try expectEqual(liveRow?.isMissing, false, "live directory is usable")
            try expectEqual(goneRow?.isMissing, true, "missing favorite must be flagged")
        }
    }
}
