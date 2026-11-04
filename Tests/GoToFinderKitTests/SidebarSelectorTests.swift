import Foundation
import GoToFinderKit

enum SidebarSelectorTests {
    static func register(_ suite: TestSuite) {
        suite.test("every folder may try the sidebar unless the panel shows an address bar") {
            try expect(SidebarAttemptPolicy.shouldTrySidebar(jumpShowsAddressBar: false),
                       "关闭地址栏跳转时，任何目录都要先试侧边栏")
            try expect(!SidebarAttemptPolicy.shouldTrySidebar(jumpShowsAddressBar: true),
                       "面板自带地址栏时不扫侧边栏")
        }

        suite.test("display names include the localized name and last component") {
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            let names = SidebarSelector.displayNames(for: home + "/Desktop")
            try expect(names.contains("Desktop"), "原始名必须在内：\(names)")
            try expectGreaterThanOrEqual(names.count, 1, "至少一个名字")
        }
    }
}
