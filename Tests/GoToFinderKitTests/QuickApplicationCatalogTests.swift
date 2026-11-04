import Foundation
import GoToFinderKit

enum QuickApplicationCatalogTests {
    static func register(_ suite: TestSuite) {
        suite.test("catalog finds app bundles, uses display names, and skips bundle contents") {
            let root = FileManager.default.temporaryDirectory
                .appendingPathComponent("gtf-app-catalog-\(UUID().uuidString)", isDirectory: true)
            let editor = root.appendingPathComponent("Editor.app", isDirectory: true)
            let nested = editor.appendingPathComponent("Contents/Helpers/Helper.app", isDirectory: true)
            let utility = root.appendingPathComponent("Utilities/Previewer.app", isDirectory: true)
            try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: utility, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: root) }

            let info = ["CFBundleDisplayName": "Editor Pro"]
            let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            try plist.write(to: editor.appendingPathComponent("Contents/Info.plist"))

            let results = QuickApplicationCatalog.scan(roots: [root])
            try expectEqual(results.map(\.path), [editor.path, utility.path], "stable catalog paths")
            try expectEqual(results.map(\.displayName), ["Editor Pro", "Previewer"], "display names")
            try expect(results.allSatisfy { $0.kind == .application && $0.source == .application },
                       "all catalog entries must be app launch results")
        }

        suite.test("catalog honors a total result limit across all roots") {
            let root = FileManager.default.temporaryDirectory
                .appendingPathComponent("gtf-app-limit-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: root.appendingPathComponent("A.app"),
                                                    withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: root.appendingPathComponent("B.app"),
                                                    withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: root) }

            let results = QuickApplicationCatalog.scan(roots: [root, root], limit: 1)
            try expectEqual(results.count, 1, "limit applies across duplicate roots")
        }
    }
}
