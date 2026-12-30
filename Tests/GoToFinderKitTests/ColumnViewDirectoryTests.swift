import Foundation
import GoToFinderKit

/// 分栏视图的当前目录判定。用例里的列状态都来自打开面板的真机 AX 树。
enum ColumnViewDirectoryTests {
    private static let folders: Set<String> = [
        "/Users", "/Users/Shared", "/Users/Shared/probe",
        "/Users/Shared/probe/Empty", "/Users/Shared/probe/Full",
    ]

    private static func column(_ items: [String], selected: [String] = []) -> PanelColumn {
        PanelColumn(itemPaths: items, selectedPaths: selected)
    }

    private static func resolve(_ columns: [PanelColumn]) -> String? {
        ColumnViewDirectory.resolve(columns: columns, isFolder: folders.contains)
    }

    private static var ancestors: [PanelColumn] {
        [
            column(["/Users", "/Library"], selected: ["/Users"]),
            column(["/Users/Shared"], selected: ["/Users/Shared"]),
            column(["/Users/Shared/probe", "/Users/Shared/other"], selected: ["/Users/Shared/probe"]),
        ]
    }

    static func register(_ suite: TestSuite) {
        suite.test("a selected empty folder is the current directory") {
            let columns = ancestors + [
                column(["/Users/Shared/probe/Empty", "/Users/Shared/probe/Full"],
                       selected: ["/Users/Shared/probe/Empty"]),
                column([]),
            ]
            try expectEqual(resolve(columns), "/Users/Shared/probe/Empty")
        }

        suite.test("an unselected trailing column belongs to the selected folder") {
            let columns = ancestors + [column(["/Users/Shared/probe/Empty"])]
            try expectEqual(resolve(columns), "/Users/Shared/probe")
        }

        suite.test("a selected file keeps its folder as the current directory") {
            let columns = ancestors + [
                column(["/Users/Shared/probe/Full"], selected: ["/Users/Shared/probe/Full"]),
                column(["/Users/Shared/probe/Full/inner.txt"],
                       selected: ["/Users/Shared/probe/Full/inner.txt"]),
            ]
            try expectEqual(resolve(columns), "/Users/Shared/probe/Full")
        }

        suite.test("several selected items resolve to their shared folder") {
            let columns = ancestors + [
                column(["/Users/Shared/probe/Empty", "/Users/Shared/probe/Full"],
                       selected: ["/Users/Shared/probe/Empty", "/Users/Shared/probe/Full"]),
            ]
            try expectEqual(resolve(columns), "/Users/Shared/probe")
        }

        suite.test("a merged Applications listing resolves to its shallowest parent") {
            // /Applications 混合显示系统应用，系统应用还占多数；Safari 位于 Cryptexes。
            let root = column([
                "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app",
                "/System/Applications/Calendar.app",
                "/System/Applications/Chess.app",
                "/System/Applications/Mail.app",
                "/Applications/Xcode.app",
            ])
            try expectEqual(resolve([root]), "/Applications")
        }

        suite.test("an empty root column gives no answer") {
            try expectNil(resolve([column([])]))
            try expectNil(resolve([]))
        }

        suite.test("file panels try the shallowest item parent first") {
            // 一个栏目里只有当前目录的内容；更深的父目录来自合并进来的应用或展开的子目录。
            let ordered = AXPathReader.orderedItemParents(
                ["/System/Applications", "/System/Applications", "/Applications",
                 "/System/Volumes/Preboot/Cryptexes/App/System/Applications"],
                shallowestFirst: true)
            try expectEqual(ordered.first, "/Applications")
        }

        suite.test("Finder windows keep trying the deepest item parent first") {
            let ordered = AXPathReader.orderedItemParents(
                ["/Users", "/Users/Shared/probe", "/Users/Shared"], shallowestFirst: false)
            try expectEqual(ordered, ["/Users/Shared/probe", "/Users/Shared", "/Users"])
        }

        suite.test("packages on disk are not treated as folders") {
            let fm = FileManager.default
            let root = fm.temporaryDirectory.appendingPathComponent("gtf-column-\(UUID().uuidString)")
            defer { try? fm.removeItem(at: root) }
            let folder = root.appendingPathComponent("Plain")
            let package = root.appendingPathComponent("Tool.app")
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            try fm.createDirectory(at: package.appendingPathComponent("Contents"),
                                   withIntermediateDirectories: true)
            try expect(ColumnViewDirectory.isBrowsableFolder(folder.path), "plain folder")
            try expect(!ColumnViewDirectory.isBrowsableFolder(package.path), "package")
        }
    }
}
