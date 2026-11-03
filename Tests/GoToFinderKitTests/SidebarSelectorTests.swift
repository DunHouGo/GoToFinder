import Foundation
import GoToFinderKit

enum SidebarSelectorTests {
    static func register(_ suite: TestSuite) {
        suite.test("standard locations are zero-form candidates") {
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            try expect(SidebarSelector.isCandidate(home), "home 应可走侧边栏")
            for name in ["Desktop", "Documents", "Downloads"] {
                try expect(SidebarSelector.isCandidate(home + "/" + name), "\(name) 应可走侧边栏")
            }
            try expect(SidebarSelector.isCandidate("/Applications"), "/Applications 应可走侧边栏")
        }

        suite.test("arbitrary project folders fall back to the sheet") {
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            try expect(!SidebarSelector.isCandidate(home + "/dev/GoToFinder/Sources"),
                       "普通项目目录不应白扫侧边栏")
            try expect(!SidebarSelector.isCandidate("/tmp/gtf-not-a-sidebar-row"),
                       "临时目录不应白扫侧边栏")
        }

        suite.test("display names include the localized name and last component") {
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            let names = SidebarSelector.displayNames(for: home + "/Desktop")
            try expect(names.contains("Desktop"), "原始名必须在内：\(names)")
            try expectGreaterThanOrEqual(names.count, 1, "至少一个名字")
        }
    }
}
