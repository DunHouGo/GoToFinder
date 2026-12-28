import Foundation
import GoToFinderKit

/// 零表单覆盖判定：给定面板侧边栏条目（名称 + 已知路径）与目标路径，
/// 决定“直接选侧边栏行”还是“必须回退 ⌘⇧G 表单”，并给出可记录的原因。
enum ZeroFormCoverageTests {
    static func register(_ suite: TestSuite) {
        suite.test("exact path match wins even when display names differ") {
            let decision = ZeroFormCoverage.decide(
                entries: [PanelSidebarEntry(name: "甲", path: "/tmp/A")],
                target: "/tmp/A")
            try expectEqual(decision, .zeroForm(reason: .pathMatch))
        }

        suite.test("same name in a different parent is a false positive and falls back") {
            let decision = ZeroFormCoverage.decide(
                entries: [PanelSidebarEntry(name: "Foo", path: "/tmp/other/Foo")],
                target: "/tmp/a/Foo", candidateNames: ["Foo"])
            try expectEqual(decision, .formFallback(reason: .nameMismatch),
                            "同名不同父目录必须判 formFallback，不能选错行")
        }

        suite.test("duplicate names with different parents are ambiguous") {
            let decision = ZeroFormCoverage.decide(
                entries: [PanelSidebarEntry(name: "Foo", path: "/tmp/one/Foo"),
                          PanelSidebarEntry(name: "Foo", path: "/tmp/two/Foo")],
                target: "/tmp/a/Foo", candidateNames: ["Foo"])
            try expectEqual(decision, .formFallback(reason: .ambiguousName))
        }

        suite.test("case differences compare by normalized path and case-insensitive name") {
            let pathDecision = ZeroFormCoverage.decide(
                entries: [PanelSidebarEntry(name: "Desktop", path: "/Users/dunhou/Desktop")],
                target: "/users/dunhou/desktop")
            try expectEqual(pathDecision, .zeroForm(reason: .pathMatch),
                            "路径大小写不同仍是同一个目录")
            let nameDecision = ZeroFormCoverage.decide(
                entries: [PanelSidebarEntry(name: "Desktop", path: nil)],
                target: "/Users/dunhou/Desktop", candidateNames: ["desktop"])
            try expectEqual(nameDecision, .zeroForm(reason: .uniqueNameUnverified),
                            "名称大小写不敏感，唯一匹配可以先试侧边栏再复核")
        }

        suite.test("root and /Volumes never participate in zero form") {
            try expectEqual(ZeroFormCoverage.decide(
                entries: [PanelSidebarEntry(name: "Macintosh HD", path: "/")], target: "/"),
                            .formFallback(reason: .rootPath))
            try expectEqual(ZeroFormCoverage.decide(
                entries: [PanelSidebarEntry(name: "Volumes", path: "/Volumes")], target: "/Volumes"),
                            .formFallback(reason: .rootPath))
        }
        suite.test("root guard also fires on case-sensitive volumes") {
            // 大小写敏感卷上 canonical("/Volumes") 保留原大小写，
            // 根目录守卫不能只比小写形式而漏掉 "/Volumes"。
            try expectEqual(ZeroFormCoverage.decide(
                entries: [PanelSidebarEntry(name: "Volumes", path: "/Volumes")],
                target: "/Volumes", caseSensitivity: .caseSensitive),
                            .formFallback(reason: .rootPath),
                            "大小写敏感卷上 /Volumes 也必须强制回退表单")
        }

        suite.test("unlisted targets and unique name-only rows") {
            try expectEqual(ZeroFormCoverage.decide(entries: [], target: "/tmp/a/Foo",
                                                    candidateNames: ["Foo"]),
                            .formFallback(reason: .notListed))
            try expectEqual(ZeroFormCoverage.decide(
                entries: [PanelSidebarEntry(name: "Foo", path: nil)],
                target: "/tmp/a/Foo", candidateNames: ["Foo"]),
                            .zeroForm(reason: .uniqueNameUnverified),
                            "只知道名称时先尝试，结果仍由 panelDirAfter 复核")
        }

        suite.test("non-selectable rows never count as zero-form") {
            try expectEqual(ZeroFormCoverage.decide(
                entries: [PanelSidebarEntry(name: "Foo", path: "/tmp/a/Foo", selectable: false)],
                target: "/tmp/a/Foo"),
                            .formFallback(reason: .notSelectable),
                            "selectedSettable=false 的行点了也不会跳转")
            try expectEqual(ZeroFormCoverage.decide(
                entries: [PanelSidebarEntry(name: "Foo", path: nil, selectable: false)],
                target: "/tmp/a/Foo", candidateNames: ["Foo"]),
                            .formFallback(reason: .notSelectable))
        }

        suite.test("volume aliases compare as the same folder") {
            try expectEqual(ZeroFormCoverage.decide(
                entries: [PanelSidebarEntry(name: "MiniDCC", path: "/Volumes/MacApps/dev/MiniDCC")],
                target: "MacApps/dev/MiniDCC"),
                            .zeroForm(reason: .pathMatch),
                            "裸卷名 MacApps 等价于 /Volumes/MacApps")
        }

        suite.test("localized row label with a known path matches by path not by text") {
            try expectEqual(ZeroFormCoverage.decide(
                entries: [PanelSidebarEntry(name: "下载", path: "/Users/dunhou/Downloads")],
                target: "/Users/dunhou/Downloads", candidateNames: ["下载"]),
                            .zeroForm(reason: .pathMatch))
        }

        suite.test("trailing slash and tilde standardize before comparison") {
            let home = NSHomeDirectory()
            try expectEqual(ZeroFormCoverage.decide(
                entries: [PanelSidebarEntry(name: "A", path: home + "/dev/A/")],
                target: "~/dev/../dev/A"), .zeroForm(reason: .pathMatch))
        }
    }
}
